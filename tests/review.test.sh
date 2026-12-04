#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests factory-review: record, verify, patch-id stability across rebase, held paths, review off.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
review="$here/../bin/factory-review"

git init -q --bare "$work/origin.git"
p="$work/p"
make_repo "$p"
git -C "$p" remote add origin "$work/origin.git"
git -C "$p" push -q origin main
git -C "$p" remote set-head origin main >/dev/null
git -C "$p" checkout -q -b feat
echo one >"$p/a.txt"
git -C "$p" add a.txt
git -C "$p" commit -q -m "add a"

# Each helper runs inside the repo $p.
rec() { (cd "$p" && "$review" record --reviewer fresh "$@"); }
ver() { (cd "$p" && "$review" verify "$(git merge-base HEAD main)" HEAD) 2>"$work/err"; }
reset_notes() { git -C "$p" update-ref -d refs/notes/factory-review 2>/dev/null || true; }

if ver; then check "verify_refuses_without_record" 1; else check "verify_refuses_without_record" 0; fi
grep -q "no review record for patch-id" "$work/err" || check "verify_names_missing_record" 1

rec --verdict OK
if ver; then check "verify_accepts_ok" 0; else check "verify_accepts_ok" 1; fi

reset_notes; rec --verdict CONCERN
if ver; then check "verify_accepts_concern" 0; else check "verify_accepts_concern" 1; fi

reset_notes; rec --verdict BLOCK
if ver; then check "verify_refuses_block" 1; else check "verify_refuses_block" 0; fi
grep -q "BLOCK without override" "$work/err" || check "verify_names_block" 1

reset_notes; rec --verdict BLOCK --override "owner accepted"
if ver; then check "verify_accepts_block_with_override" 0; else check "verify_accepts_block_with_override" 1; fi

if rec --verdict OK --override $'a\nb' 2>/dev/null; then check "record_rejects_newline" 1; else check "record_rejects_newline" 0; fi

# Newer BLOCK wins over an older OK for the same patch-id.
reset_notes
GIT_COMMITTER_DATE="@2000000000 +0000" git -C "$p" commit -q --amend --no-edit; rec --verdict OK
GIT_COMMITTER_DATE="@2000000100 +0000" git -C "$p" commit -q --amend --no-edit; rec --verdict BLOCK
if ver; then check "verify_newest_record_wins" 1; else check "verify_newest_record_wins" 0; fi

# Rebase onto an unrelated new main commit keeps the review.
reset_notes; rec --verdict OK
git -C "$p" checkout -q main
echo other >"$p/other.txt"; git -C "$p" add other.txt; git -C "$p" commit -q -m "other"; git -C "$p" push -q origin main
git -C "$p" checkout -q feat
git -C "$p" rebase -q main
if ver; then check "verify_accepts_after_rebase" 0; else check "verify_accepts_after_rebase" 1; fi

# Content change needs a new review.
echo two >"$p/a.txt"; git -C "$p" commit -q -a --amend --no-edit
if ver; then check "verify_refuses_after_content_change" 1; else check "verify_refuses_after_content_change" 0; fi

# Held paths: the rule lives in main (the base), the branch changes a held file.
git -C "$p" checkout -q main
mkdir -p "$p/.claude" "$p/.github"
printf '# c\nheld .github/**\n' >"$p/.claude/factory.config"
git -C "$p" add -A; git -C "$p" commit -q -m "config"; git -C "$p" push -q origin main
git -C "$p" checkout -q feat; git -C "$p" rebase -q main
echo x >"$p/.github/x.yml"
git -C "$p" add -A; git -C "$p" commit -q -m "held"
reset_notes; rec --verdict OK
if ver; then check "verify_refuses_held_path_without_approval" 1; else check "verify_refuses_held_path_without_approval" 0; fi
grep -q "held paths changed without phil-approved: .github/x.yml" "$work/err" || check "verify_names_held_paths" 1
reset_notes; rec --verdict OK --phil-approved "ok by phil"
if ver; then check "verify_accepts_held_path_with_approval" 0; else check "verify_accepts_held_path_with_approval" 1; fi

# Empty diff uses the id "empty"; record defaults base from origin/HEAD.
git -C "$p" checkout -q main
if [ "$(cd "$p" && "$review" patch-id HEAD HEAD)" = "empty" ]; then check "patch_id_empty" 0; else check "patch_id_empty" 1; fi
reset_notes; rec --verdict OK
if (cd "$p" && "$review" verify HEAD HEAD) 2>/dev/null; then check "verify_empty_diff_record" 0; else check "verify_empty_diff_record" 1; fi

# Tie on the committer second: a BLOCK without override wins, whichever commit sorts first.
for order in "OK BLOCK" "BLOCK OK"; do
  reset_notes; git -C "$p" checkout -q -f feat
  n=0
  for v in $order; do
    n=$((n + 1))
    GIT_COMMITTER_DATE="@2100000000 +0000" git -C "$p" commit -q --amend --allow-empty -m "tie $order $n"
    rec --verdict "$v"
  done
  if ver; then check "verify_tie_block_wins ($order)" 1; else check "verify_tie_block_wins ($order)" 0; fi
done

# A note whose annotated commit is gone is skipped, not fatal.
reset_notes
git -C "$p" commit -q --amend --allow-empty -m "doomed"
rec --verdict OK
doomed="$(git -C "$p" rev-parse HEAD)"
git -C "$p" commit -q --amend --allow-empty -m "survivor"
rm -f "$p/.git/objects/${doomed:0:2}/${doomed:2}"
if ver; then check "verify_skips_missing_commit" 1; else check "verify_skips_missing_commit" 0; fi
grep -q "no review record" "$work/err" || check "verify_missing_commit_reason" 1

# Config comes from the base commit, not the pushed branch.
q="$work/q"
make_repo "$q"
git -C "$q" remote add origin "$work/origin.git"
mkdir -p "$q/.claude" "$q/.github" "$q/sub"
printf 'held .github/**\r\n' >"$q/.claude/factory.config"
echo y >"$q/.github/x.yml"
git -C "$q" add -A; git -C "$q" commit -q -m "base"
git -C "$q" checkout -q -b b1
qver() { (cd "${2:-$q}" && "$review" verify "$1" HEAD) 2>"$work/err"; }
qrec() { (cd "$q" && "$review" record --reviewer fresh --base "$qbase" "$@"); }
qbase="$(git -C "$q" rev-parse main)"

printf 'review off\n' >"$q/.claude/factory.config"
echo z >"$q/new.txt"; git -C "$q" add -A; git -C "$q" commit -q -m "branch adds review off"
if qver "$qbase"; then check "verify_ignores_review_off_added_by_branch" 1; else check "verify_ignores_review_off_added_by_branch" 0; fi

git -C "$q" reset -q --hard main
: >"$q/.claude/factory.config"
echo changed >"$q/.github/x.yml"; git -C "$q" add -A; git -C "$q" commit -q -m "branch drops held"
qrec --verdict OK
if qver "$qbase"; then check "verify_ignores_held_dropped_by_branch" 1; else check "verify_ignores_held_dropped_by_branch" 0; fi
grep -q "\.claude/factory.config" "$work/err" || check "verify_config_change_names_config" 1

git -C "$q" reset -q --hard main
echo changed >"$q/.github/x.yml"; git -C "$q" commit -q -a -m "held change"
qrec --verdict OK
if (cd "$q/sub" && "$review" verify "$qbase" HEAD) 2>"$work/err"; then check "verify_held_from_subdirectory" 1; else check "verify_held_from_subdirectory" 0; fi
grep -q "\.github/x.yml" "$work/err" || check "verify_subdirectory_names_held" 1

# Base config with review off passes with no record.
git -C "$q" checkout -q main
printf 'review off\r\n' >"$q/.claude/factory.config"; git -C "$q" commit -q -a -m "off"
off="$(git -C "$q" rev-parse HEAD)"
git -C "$q" checkout -q -b b2
echo w >"$q/w.txt"; git -C "$q" add -A; git -C "$q" commit -q -m "w"
if qver "$off"; then check "verify_review_off" 0; else check "verify_review_off" 1; fi

# base: merge-base with origin's default branch; origin/main without origin/HEAD; empty tree without either.
b="$work/b"
make_repo "$b"
git -C "$b" remote add origin "$work/origin.git"
git -C "$b" fetch -q origin
git -C "$b" update-ref -d refs/remotes/origin/HEAD 2>/dev/null || true
git -C "$b" checkout -q -b feat origin/main
echo b >"$b/b.txt"; git -C "$b" add b.txt; git -C "$b" commit -q -m "b"
if [ "$(cd "$b" && "$review" base)" = "$(git -C "$b" rev-parse origin/main)" ]; then check "base_falls_back_to_origin_main" 0; else check "base_falls_back_to_origin_main" 1; fi
git -C "$b" remote remove origin
if [ "$(cd "$b" && "$review" base)" = "4b825dc642cb6eb9a060e54bf8d69288fbee4904" ]; then check "base_empty_tree_without_origin" 0; else check "base_empty_tree_without_origin" 1; fi

# origin/HEAD's target wins over origin/main.
git -C "$b" remote add origin "$work/origin.git"
git -C "$b" fetch -q origin
git -C "$b" branch -q -f dev "$(git -C "$b" rev-parse origin/main)"
git -C "$b" checkout -q dev; echo d >"$b/d.txt"; git -C "$b" add d.txt; git -C "$b" commit -q -m d
git -C "$b" update-ref refs/remotes/origin/dev dev
git -C "$b" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/dev
echo e >"$b/e.txt"; git -C "$b" add e.txt; git -C "$b" commit -q -m e
if [ "$(cd "$b" && "$review" base)" = "$(git -C "$b" rev-parse origin/dev)" ]; then check "base_origin_head_wins_over_origin_main" 0; else check "base_origin_head_wins_over_origin_main" 1; fi

# Clear messages instead of git's raw errors: bad rev, and no shared history with origin's default branch.
rc=0; (cd "$b" && "$review" patch-id nosuchrev HEAD) >"$work/out" 2>&1 || rc=$?
check "patch_id_bad_rev_clear_error" "$([ "$rc" -eq 1 ] && grep -q "cannot resolve nosuchrev" "$work/out" && ! grep -q '^fatal' "$work/out"; echo $?)"
git -C "$b" checkout -q --orphan unrelated; git -C "$b" commit -q --allow-empty -m orphan
rc=0; (cd "$b" && "$review" base) >"$work/out" 2>&1 || rc=$?
check "base_no_common_ancestor_clear_error" "$([ "$rc" -ne 0 ] && grep -q "share no history" "$work/out"; echo $?)"

# A rename out of a held path still counts as a change to it (no rename detection on the held diff).
r="$work/r"
make_repo "$r"
mkdir -p "$r/.claude" "$r/.github"
printf 'held .github/**\n' >"$r/.claude/factory.config"
printf 'name: x\nrun: one two three four five six seven\n' >"$r/.github/x.yml"
git -C "$r" add -A; git -C "$r" commit -q -m base
rbase="$(git -C "$r" rev-parse HEAD)"
git -C "$r" mv .github/x.yml moved.yml; git -C "$r" commit -q -m move
(cd "$r" && "$review" record --reviewer fresh --verdict OK --base "$rbase")
rc=0; (cd "$r" && "$review" verify "$rbase" HEAD) 2>"$work/err" || rc=$?
check "verify_held_rename_out_is_held" "$([ "$rc" -eq 1 ] && grep -q "held paths changed without phil-approved: .github/x.yml" "$work/err"; echo $?)"

# Plumbing diff: colour config must not blank the id; whitespace-only edits change it; binary changes get an id.
c="$work/c"
make_repo "$c"
printf 'def f():\n    return 1\n' >"$c/f.py"
git -C "$c" add -A; git -C "$c" commit -q -m "base"
cbase="$(git -C "$c" rev-parse HEAD)"
printf 'def f():\n    x = 1\n    return x\n' >"$c/f.py"
git -C "$c" commit -q -a -m "change"
cver() { (cd "$c" && "$review" verify "$cbase" HEAD) 2>"$work/err"; }
colored() { (cd "$c" && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=color.ui GIT_CONFIG_VALUE_0=always "$review" "$@"); }
cid="$(colored patch-id "$cbase" HEAD)"
if [ -n "$cid" ] && [ "$cid" != "empty" ]; then check "patch_id_ignores_color_config" 0; else check "patch_id_ignores_color_config" 1; fi
(cd "$c" && "$review" record --reviewer fresh --verdict OK --base HEAD)
if cver; then check "empty_record_does_not_pass_nonempty_push" 1; else check "empty_record_does_not_pass_nonempty_push" 0; fi
git -C "$c" update-ref -d refs/notes/factory-review
(cd "$c" && "$review" record --reviewer fresh --verdict OK --base "$cbase")
if cver; then check "verify_accepts_matching_record" 0; else check "verify_accepts_matching_record" 1; fi
sed -i 's/^    x = 1$/\tx = 1/' "$c/f.py"
git -C "$c" commit -q -a -m "reindent"
if cver; then check "verify_refuses_whitespace_only_change" 1; else check "verify_refuses_whitespace_only_change" 0; fi
git -C "$c" reset -q --hard HEAD~1
head -c 64 /dev/urandom >"$c/bin.dat"; git -C "$c" add -A; git -C "$c" commit -q -m "binary"
bid="$(cd "$c" && "$review" patch-id "$cbase" HEAD)"
if [ "$bid" != "empty" ]; then check "patch_id_binary_change_not_empty" 0; else check "patch_id_binary_change_not_empty" 1; fi

# git without patch-id --verbatim: record and verify exit 1.
mkdir "$work/oldgit"
real_git="$(command -v git)"
printf '#!/bin/sh\ncase "$*" in *patch-id*--verbatim*) exit 129 ;; esac\nexec "%s" "$@"\n' "$real_git" >"$work/oldgit/git"
chmod +x "$work/oldgit/git"
rc=0; (cd "$c" && PATH="$work/oldgit:$PATH" "$review" verify "$cbase" HEAD) 2>"$work/err" || rc=$?
if [ "$rc" -eq 1 ] && grep -q "git >= 2.39 required" "$work/err"; then check "verify_old_git_refused" 0; else check "verify_old_git_refused" 1; fi
rc=0; (cd "$c" && PATH="$work/oldgit:$PATH" "$review" record --reviewer fresh --verdict OK --base "$cbase") 2>"$work/err" || rc=$?
if [ "$rc" -eq 1 ] && grep -q "git >= 2.39 required" "$work/err"; then check "record_old_git_refused" 0; else check "record_old_git_refused" 1; fi

finish
