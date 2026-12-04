#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests factory-gitleaks: fail-closed checks, docker mounts (fake docker), and a real scan in a linked worktree.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
gl="$here/../bin/factory-gitleaks"
bashbin="$(command -v bash)"

main="$work/main"
make_repo "$main"
echo clean >"$main/a.txt"; git -C "$main" add -A; git -C "$main" commit -q -m clean
wt="$work/wt"
git -C "$main" worktree add -q -b feat "$wt"
base="$(git -C "$main" rev-parse HEAD)"

# An unresolvable tip fails closed; an empty range has nothing to scan. Neither needs a scanner.
mkdir "$work/tools"
for t in git mktemp rm cat dirname sh; do ln -s "$(command -v "$t")" "$work/tools/$t"; done
if (cd "$wt" && PATH="$work/tools" "$bashbin" "$gl" "$base" nosuchref) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
check "unresolvable_tip_fails_closed" "$([ "$rc" -eq 1 ] && grep -q "cannot resolve" "$work/out"; echo $?)"
if (cd "$wt" && PATH="$work/tools" "$bashbin" "$gl" HEAD HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
check "empty_range_scans_nothing" "$([ "$rc" -eq 0 ] && grep -q "nothing new" "$work/out"; echo $?)"

# Fake docker (no gitleaks on PATH): records its args.
mkdir "$work/fake"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"$FAKE_OUT"\n' >"$work/fake/docker"
chmod +x "$work/fake/docker"
export FAKE_OUT="$work/docker.args"
echo x >"$wt/b.txt"; git -C "$wt" add -A; git -C "$wt" commit -q -m b
# A PATH with the fake docker and git/coreutils but no gitleaks.
fakepath="$work/fake:$work/tools"
common="$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir)"
(cd "$wt" && PATH="$fakepath" "$bashbin" "$gl" "$base" HEAD) >/dev/null 2>&1 || true
check "worktree_mounts_common_dir_offline" "$(grep -qx -- "$common:$common:ro" "$FAKE_OUT" && grep -qx -- "--network" "$FAKE_OUT" && grep -qx -- none "$FAKE_OUT"; echo $?)"

check "docker_image_pinned_by_digest" "$(grep -Eq '^gitleaks/gitleaks:v8\.30\.1@sha256:[0-9a-f]{64}$|ghcr.io/gitleaks/gitleaks:v8\.30\.1@sha256:[0-9a-f]{64}$' "$FAKE_OUT"; echo $?)"
check "safe_directory_scoped_to_mount" "$(grep -qF "safe.directory \"\$GITDIR\"" "$FAKE_OUT" && ! grep -qF 'safe.directory "*"' "$FAKE_OUT"; echo $?)"

# An unresolvable base fails closed with a message, not git's raw error.
if (cd "$wt" && PATH="$work/tools" "$bashbin" "$gl" nosuchbase HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
check "unresolvable_base_fails_closed" "$([ "$rc" -eq 1 ] && grep -q "cannot resolve base" "$work/out" && ! grep -q "^fatal" "$work/out"; echo $?)"

# A clone that borrows objects gets its alternates mounted read-only; an unreadable one fails closed.
alt="$work/altsrc"; make_repo "$alt"
git clone -q --shared "$alt" "$work/altclone"
git -C "$work/altclone" config user.name t; git -C "$work/altclone" config user.email t@example.invalid
echo y >"$work/altclone/y.txt"; git -C "$work/altclone" add -A; git -C "$work/altclone" commit -q -m y
altreal="$(cd "$alt/.git/objects" && pwd -P)"
(cd "$work/altclone" && PATH="$fakepath" "$bashbin" "$gl" HEAD~1 HEAD) >/dev/null 2>&1 || true
check "alternates_are_mounted" "$(grep -qx -- "type=bind,src=$altreal,dst=/alt/0,readonly" "$FAKE_OUT" && grep -qx -- "GIT_ALTERNATE_OBJECT_DIRECTORIES=/alt/0" "$FAKE_OUT" && ! grep -qx -- "$altreal:$altreal:ro" "$FAKE_OUT"; echo $?)"
echo "$work/does-not-exist" >>"$work/altclone/.git/objects/info/alternates"
if (cd "$work/altclone" && PATH="$fakepath" "$bashbin" "$gl" HEAD~1 HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
check "unreadable_alternates_fail_closed" "$([ "$rc" -eq 1 ] && grep -q "alternates entry" "$work/out"; echo $?)"

# An alternates path with a comma cannot go in a --mount spec: refuse.
mkdir -p "$work/comma,dir"
cp "$work/altclone/.git/objects/info/alternates" "$work/alt.bak"
head -n 1 "$work/alt.bak" >"$work/altclone/.git/objects/info/alternates"; echo "$work/comma,dir" >>"$work/altclone/.git/objects/info/alternates"
if (cd "$work/altclone" && PATH="$fakepath" "$bashbin" "$gl" HEAD~1 HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
check "alternates_with_comma_refused" "$([ "$rc" -eq 1 ] && grep -q "comma or quote" "$work/out"; echo $?)"

# Real scan in a linked worktree, skipped without gitleaks or docker.
if command -v gitleaks >/dev/null 2>&1 || command -v docker >/dev/null 2>&1; then
  echo "AWS_KEY=AKIA$(printf 'ABCDEFGHIJKLMNOP')" >"$wt/secret.txt"
  git -C "$wt" add -A; git -C "$wt" commit -q -m secret
  if (cd "$wt" && "$gl" "$base" HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
  check "real_worktree_secret_is_found" "$([ "$rc" -eq 1 ]; echo $?)"
  # The branch's own .gitleaksignore (in the tree) must not suppress its findings.
  echo "$(git -C "$wt" rev-parse HEAD):secret.txt:aws-access-token:1" >"$wt/.gitleaksignore"
  if (cd "$wt" && "$gl" "$base" HEAD) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
  check "real_tree_gitleaksignore_cannot_suppress" "$([ "$rc" -eq 1 ]; echo $?)"
  rm "$wt/.gitleaksignore"
  git -C "$wt" reset -q --hard HEAD~1
  echo fine >"$wt/c.txt"; git -C "$wt" add -A; git -C "$wt" commit -q -m fine
  check "real_worktree_clean_passes" "$( (cd "$wt" && "$gl" "$base" HEAD) >"$work/out" 2>&1; echo $?)"
  # A secret that exists only in a merge resolution.
  git -C "$main" checkout -q -b side "$base"; echo s >"$main/side.txt"; git -C "$main" add -A; git -C "$main" commit -q -m side
  git -C "$main" checkout -q -b mrg "$base"; echo m >"$main/m.txt"; git -C "$main" add -A; git -C "$main" commit -q -m m
  git -C "$main" merge -q --no-ff --no-commit side
  echo "AWS_KEY=AKIA$(printf 'QRSTUVWXYZABCDEF')" >"$main/merged.txt"; git -C "$main" add -A; git -C "$main" commit -q -m merge
  if (cd "$main" && "$gl" "$base" mrg) >"$work/out" 2>&1; then rc=0; else rc=$?; fi
  check "real_merge_only_secret_is_found" "$([ "$rc" -eq 1 ]; echo $?)"
else
  echo "skip real_worktree scan: neither gitleaks nor docker"
fi
finish
