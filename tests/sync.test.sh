#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests factory-sync: vendored paths, headers, executable bit, lock, idempotence, spaces in paths.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
sync="$here/../bin/factory-sync"

fac="$work/factory"
make_repo "$fac"
mkdir -p "$fac/agents" "$fac/skills/review-before-push" "$fac/bin" "$fac/hooks" "$fac/githooks"
printf -- '---\nname: coder\n---\nBody\n' >"$fac/agents/coder.md"
printf '# Skill\n' >"$fac/skills/review-before-push/SKILL.md"
printf '# Rubric\n' >"$fac/rubric.md"
printf '#!/usr/bin/env bash\necho review\n' >"$fac/bin/factory-review"
printf '#!/usr/bin/env bash\nexit 0\n' >"$fac/hooks/block-no-verify.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$fac/githooks/pre-push"
chmod +x "$fac/githooks/pre-push" "$fac/bin/factory-review"
printf 'junk\n' >"$fac/untracked.md"
git -C "$fac" add agents skills rubric.md bin hooks githooks
git -C "$fac" commit -q -m "fixture"
sha="$(git -C "$fac" rev-parse HEAD)"
hdr="generated from StationBreak/Factory@$sha; edit it in Factory, not here"

make_repo "$work/p"
(cd "$work/p" && "$sync" --source "$fac") >/dev/null

all=0
for f in .claude/agents/coder.md .claude/skills/review-before-push/SKILL.md .claude/factory/rubric.md \
  .claude/factory/bin/factory-review .claude/factory/hooks/block-no-verify.sh .githooks/pre-push; do
  [ -f "$work/p/$f" ] || { echo "missing $f"; all=1; }
done
check "sync_copies_to_fixed_paths" "$all"

c="$work/p/.claude/agents/coder.md"
if [ "$(sed -n 1p "$c")" = "---" ] && [ "$(sed -n 3p "$c")" = "---" ] && [ "$(sed -n 4p "$c")" = "<!-- $hdr -->" ]; then
  check "sync_md_header_after_frontmatter" 0; else check "sync_md_header_after_frontmatter" 1; fi

if [ "$(sed -n 1p "$work/p/.claude/factory/rubric.md")" = "<!-- $hdr -->" ]; then
  check "sync_md_header_top_without_frontmatter" 0; else check "sync_md_header_top_without_frontmatter" 1; fi

g="$work/p/.githooks/pre-push"
if [ "$(sed -n 1p "$g")" = "#!/usr/bin/env bash" ] && [ "$(sed -n 2p "$g")" = "# $hdr" ] && [ -x "$g" ]; then
  check "sync_script_header_after_shebang" 0; else check "sync_script_header_after_shebang" 1; fi

if [ ! -e "$work/p/untracked.md" ] && [ ! -e "$work/p/.claude/factory/untracked.md" ]; then
  check "sync_skips_untracked_source_files" 0; else check "sync_skips_untracked_source_files" 1; fi

lock="$work/p/.claude/factory.lock"
ok=0
[ "$(sed -n 1p "$lock")" = "factory $sha" ] || ok=1
[ "$(tail -n +2 "$lock" | wc -l)" -eq 6 ] || ok=1
(cd "$work/p" && tail -n +2 .claude/factory.lock | sha256sum -c --quiet >/dev/null 2>&1) || ok=1
[ "$(tail -n +2 "$lock" | sed 's/^[0-9a-f]*  //')" = "$(tail -n +2 "$lock" | sed 's/^[0-9a-f]*  //' | LC_ALL=C sort)" ] || ok=1
check "sync_writes_lock" "$ok"

git -C "$work/p" add -A
git -C "$work/p" commit -q -m sync
(cd "$work/p" && "$sync" --source "$fac") >/dev/null
if [ -z "$(git -C "$work/p" status --porcelain)" ]; then check "sync_is_idempotent" 0; else check "sync_is_idempotent" 1; fi

make_repo "$work/my repo"
if (cd "$work/my repo" && "$sync" --source "$fac") >/dev/null && [ -f "$work/my repo/.githooks/pre-push" ]; then
  check "sync_handles_space_in_path" 0; else check "sync_handles_space_in_path" 1; fi

rc=0
mkdir -p "$work/p/sub"
(cd "$work/p/sub" && "$sync" --source "$fac") >/dev/null 2>&1 || rc=$?
check "sync_outside_toplevel_exits_2" "$([ "$rc" -eq 2 ] && echo 0 || echo 1)"

# Working-tree edits, staged changes and deletions in the source must not leak: HEAD content only.
echo "# local edit" >>"$fac/rubric.md"
rm "$fac/skills/review-before-push/SKILL.md"
make_repo "$work/q"
if (cd "$work/q" && "$sync" --source "$fac") >/dev/null \
  && [ "$(tail -n +2 "$work/q/.claude/factory/rubric.md")" = "$(git -C "$fac" show HEAD:rubric.md)" ] \
  && [ -f "$work/q/.claude/skills/review-before-push/SKILL.md" ]; then
  check "sync_uses_committed_content" 0; else check "sync_uses_committed_content" 1; fi
git -C "$fac" checkout -q -- .

# A failed sync keeps the old lock.
cp "$work/p/.claude/factory.lock" "$work/lock.before"
rm "$work/p/.githooks/pre-push"
mkdir "$work/p/.githooks/pre-push"
rc=0
(cd "$work/p" && "$sync" --source "$fac") >/dev/null 2>&1 || rc=$?
if [ "$rc" -ne 0 ] && cmp -s "$work/lock.before" "$work/p/.claude/factory.lock"; then
  check "sync_failure_keeps_old_lock" 0; else check "sync_failure_keeps_old_lock" 1; fi

# Ownership: drop a vendored file from the source, only that owned file goes.
printf -- '---\nname: db\n---\n' >"$fac/agents/db.md"
printf -- '---\nname: frontend\n---\n' >"$fac/agents/frontend.md"
git -C "$fac" add agents
git -C "$fac" commit -q -m "add agents"
make_repo "$work/r"
(cd "$work/r" && "$sync" --source "$fac") >/dev/null
printf 'mine\n' >"$work/r/.claude/agents/local.md"
git -C "$fac" rm -q agents/db.md
git -C "$fac" commit -q -m "drop db"
(cd "$work/r" && "$sync" --source "$fac") >/dev/null
if [ ! -e "$work/r/.claude/agents/db.md" ] && [ -f "$work/r/.claude/agents/local.md" ] \
  && ! grep -q 'agents/db.md' "$work/r/.claude/factory.lock"; then
  check "sync_removes_dropped_owned_file_only" 0; else check "sync_removes_dropped_owned_file_only" 1; fi

# Emptied skill directories are removed too.
git -C "$fac" rm -q -r skills/review-before-push
git -C "$fac" commit -q -m "drop skill"
(cd "$work/r" && "$sync" --source "$fac") >/dev/null
if [ ! -e "$work/r/.claude/skills/review-before-push" ]; then
  check "sync_removes_emptied_skill_dir" 0; else check "sync_removes_emptied_skill_dir" 1; fi

# exclude
make_repo "$work/e"
mkdir "$work/e/.claude"
printf '# comment\n\nunknown key\nheld foo/*\nreview off\nexclude .claude/agents/frontend.md\n' >"$work/e/.claude/factory.config"
(cd "$work/e" && "$sync" --source "$fac") >/dev/null
if [ ! -e "$work/e/.claude/agents/frontend.md" ] && ! grep -q 'frontend.md' "$work/e/.claude/factory.lock" \
  && [ -f "$work/e/.claude/agents/coder.md" ]; then
  check "sync_respects_exclude" 0; else check "sync_respects_exclude" 1; fi

# --check
if (cd "$work/e" && "$sync" --check) >/dev/null 2>&1; then check "check_passes_clean" 0; else check "check_passes_clean" 1; fi
echo "tamper" >>"$work/e/.claude/factory/rubric.md"
rc=0
out="$(cd "$work/e" && "$sync" --check 2>&1)" || rc=$?
if [ "$rc" -eq 1 ] && grep -qx 'changed: .claude/factory/rubric.md' <<<"$out"; then
  check "check_fails_on_hand_edit" 0; else check "check_fails_on_hand_edit" 1; fi
rm "$work/e/.claude/agents/coder.md"
out="$(cd "$work/e" && "$sync" --check 2>&1 || true)"
if grep -qx 'missing: .claude/agents/coder.md' <<<"$out"; then check "check_reports_missing" 0; else check "check_reports_missing" 1; fi
make_repo "$work/n"
rc=0
out="$(cd "$work/n" && "$sync" --check 2>&1)" || rc=$?
if [ "$rc" -eq 1 ] && grep -q 'no .claude/factory.lock' <<<"$out"; then
  check "check_fails_without_lock" 0; else check "check_fails_without_lock" 1; fi
if [ -z "$(git -C "$work/n" config --get core.hooksPath || true)" ]; then
  check "check_leaves_git_config_alone" 0; else check "check_leaves_git_config_alone" 1; fi

# hooksPath and FACTORY_SOURCE (no --source)
make_repo "$work/h"
if (cd "$work/h" && FACTORY_SOURCE="$fac" "$sync") >/dev/null; then check "sync_from_factory_source_env" 0; else check "sync_from_factory_source_env" 1; fi
if [ "$(git -C "$work/h" config --get core.hooksPath)" = ".githooks" ]; then check "sync_sets_hookspath" 0; else check "sync_sets_hookspath" 1; fi

# --ref resolves a rev in the source instead of HEAD.
make_repo "$work/f"
(cd "$work/f" && "$sync" --source "$fac" --ref HEAD~1) >/dev/null
if [ -f "$work/f/.claude/skills/review-before-push/SKILL.md" ] && [ "$(sed -n 1p "$work/f/.claude/factory.lock")" = "factory $(git -C "$fac" rev-parse HEAD~1)" ]; then
  check "sync_ref_resolves_rev" 0; else check "sync_ref_resolves_rev" 1; fi

# Lock paths are untrusted: nothing outside .claude/ or .githooks/ is ever deleted.
make_repo "$work/t"
(cd "$work/t" && "$sync" --source "$fac") >/dev/null
echo keep >"$work/outside.txt"
echo keep >"$work/abs.txt"
{ echo "factory deadbeef"; echo "0000  ../outside.txt"; echo "0000  $work/abs.txt"; echo "0000  .claude/../README.md"; } >"$work/t/.claude/factory.lock"
echo readme >"$work/t/README.md"
(cd "$work/t" && "$sync" --source "$fac") >/dev/null 2>&1
if [ -f "$work/outside.txt" ] && [ -f "$work/abs.txt" ] && [ -f "$work/t/README.md" ]; then
  check "sync_ignores_unsafe_lock_paths" 0; else check "sync_ignores_unsafe_lock_paths" 1; fi
{ echo "factory deadbeef"; echo "0000  ../outside.txt"; } >"$work/t/.claude/factory.lock"
rc=0
out="$(cd "$work/t" && "$sync" --check 2>&1)" || rc=$?
if [ "$rc" -eq 1 ] && grep -qx 'invalid: ../outside.txt' <<<"$out"; then
  check "check_flags_invalid_lock_path" 0; else check "check_flags_invalid_lock_path" 1; fi

# A repo-local file in a dropped skill dir survives, and so does the dir.
make_repo "$work/k"
(cd "$work/k" && "$sync" --source "$fac" --ref HEAD~1) >/dev/null
echo mine >"$work/k/.claude/skills/review-before-push/local-notes.md"
(cd "$work/k" && "$sync" --source "$fac") >/dev/null
if [ -f "$work/k/.claude/skills/review-before-push/local-notes.md" ] && [ ! -e "$work/k/.claude/skills/review-before-push/SKILL.md" ]; then
  check "sync_keeps_local_file_in_dropped_skill_dir" 0; else check "sync_keeps_local_file_in_dropped_skill_dir" 1; fi

# An excluded path is never deleted, even if an earlier sync vendored it.
make_repo "$work/x"
(cd "$work/x" && "$sync" --source "$fac") >/dev/null
mkdir -p "$work/x/.claude"
printf 'exclude .claude/agents/coder.md\n' >"$work/x/.claude/factory.config"
(cd "$work/x" && "$sync" --source "$fac") >/dev/null
if [ -f "$work/x/.claude/agents/coder.md" ]; then check "sync_keeps_excluded_vendored_file" 0; else check "sync_keeps_excluded_vendored_file" 1; fi

# A CRLF exclude line still excludes.
make_repo "$work/crlf"
mkdir "$work/crlf/.claude"
printf 'exclude .claude/agents/coder.md\r\n' >"$work/crlf/.claude/factory.config"
(cd "$work/crlf" && "$sync" --source "$fac") >/dev/null
if [ ! -e "$work/crlf/.claude/agents/coder.md" ]; then check "sync_strips_cr_in_config" 0; else check "sync_strips_cr_in_config" 1; fi

# An existing different core.hooksPath is warned about and left alone.
make_repo "$work/hp"
git -C "$work/hp" config core.hooksPath custom-hooks
(cd "$work/hp" && "$sync" --source "$fac") >/dev/null 2>"$work/err"
if [ "$(git -C "$work/hp" config --get core.hooksPath)" = "custom-hooks" ] && grep -q "core.hooksPath" "$work/err"; then
  check "sync_keeps_foreign_hookspath" 0; else check "sync_keeps_foreign_hookspath" 1; fi

# A symlink in the source is skipped with a warning, not vendored as a text file.
fs="$work/fs"; cp -r "$fac" "$fs"
ln -s ../rubric.md "$fs/agents/link.md"; git -C "$fs" add agents/link.md; git -C "$fs" commit -q -m link
make_repo "$work/s"
(cd "$work/s" && "$sync" --source "$fs") >/dev/null 2>"$work/err"
check "sync_skips_symlink_with_warning" "$([ ! -e "$work/s/.claude/agents/link.md" ] && grep -q "skipping symlink agents/link.md" "$work/err"; echo $?)"

# A first sync over a repo's own file at a vendored path warns; a later sync of a locked file does not.
make_repo "$work/o"
mkdir -p "$work/o/.claude/factory"; echo mine >"$work/o/.claude/factory/rubric.md"
(cd "$work/o" && "$sync" --source "$fac") >/dev/null 2>"$work/err"
check "sync_warns_on_overwriting_unlocked_file" "$(grep -q "overwriting .claude/factory/rubric.md" "$work/err"; echo $?)"
(cd "$work/o" && "$sync" --source "$fac") >/dev/null 2>"$work/err"
check "sync_quiet_for_locked_file" "$(! grep -q overwriting "$work/err"; echo $?)"

# No githooks/ in the source: core.hooksPath is not set.
fn="$work/fn"; cp -r "$fac" "$fn"; git -C "$fn" rm -rq githooks; git -C "$fn" commit -q -m nohooks
make_repo "$work/nh"
(cd "$work/nh" && "$sync" --source "$fn") >/dev/null 2>&1
check "sync_no_hookspath_without_githooks" "$([ -z "$(git -C "$work/nh" config --get core.hooksPath || true)" ]; echo $?)"

# A removal that fails keeps the path in the lock and exits non-zero.
fr="$work/fr"; cp -r "$fac" "$fr"; git -C "$fr" rm -rq agents; git -C "$fr" commit -q -m noagents
make_repo "$work/rm"
(cd "$work/rm" && "$sync" --source "$fac") >/dev/null 2>&1
chmod a-w "$work/rm/.claude/agents"
rc=0; (cd "$work/rm" && "$sync" --source "$fr") >/dev/null 2>"$work/err" || rc=$?
chmod u+w "$work/rm/.claude/agents"
check "sync_failed_removal_stays_in_lock" "$([ "$rc" -eq 1 ] && grep -q "  .claude/agents/coder.md" "$work/rm/.claude/factory.lock" && grep -q "could not remove" "$work/err"; echo $?)"

# A symlink planted at a vendored path, or a symlinked directory out of the repo, is refused and nothing is written through it.
make_repo "$work/ln"
mkdir -p "$work/ln/.claude/factory"; echo precious >"$work/victim"
ln -s "$work/victim" "$work/ln/.claude/factory/rubric.md"
rc=0; (cd "$work/ln" && "$sync" --source "$fac") >/dev/null 2>"$work/err" || rc=$?
check "sync_refuses_symlink_destination" "$([ "$rc" -eq 1 ] && grep -q "is a symlink" "$work/err" && [ "$(cat "$work/victim")" = precious ]; echo $?)"
make_repo "$work/ld"
mkdir -p "$work/outside"; ln -s "$work/outside" "$work/ld/.claude"
rc=0; (cd "$work/ld" && "$sync" --source "$fac") >/dev/null 2>"$work/err" || rc=$?
check "sync_refuses_dir_outside_repo" "$([ "$rc" -eq 1 ] && grep -q "outside the repository" "$work/err" && [ -z "$(ls -A "$work/outside")" ]; echo $?)"

# hooksPath is set when .githooks/pre-push exists, even if this run vendored nothing for it (here: excluded).
make_repo "$work/hk"
mkdir -p "$work/hk/.githooks" "$work/hk/.claude"; echo '#!/bin/sh' >"$work/hk/.githooks/pre-push"
echo 'exclude .githooks/pre-push' >"$work/hk/.claude/factory.config"
(cd "$work/hk" && "$sync" --source "$fac") >/dev/null 2>&1
check "sync_sets_hookspath_for_existing_pre_push" "$([ "$(git -C "$work/hk" config --get core.hooksPath)" = ".githooks" ]; echo $?)"

# Vendored files get normal modes and no temp files are left behind.
check "sync_modes_and_no_temp_leftovers" "$([ "$(stat -c %a "$work/s/.claude/factory/rubric.md")" = 644 ] && [ "$(stat -c %a "$work/s/.githooks/pre-push")" = 755 ] && [ -z "$(find "$work/s" -name ".factory-sync.*")" ]; echo $?)"

# A lock path under a symlinked directory that leaves the repo is not removed.
make_repo "$work/lk"
(cd "$work/lk" && "$sync" --source "$fac") >/dev/null 2>&1
mkdir -p "$work/lkout"; echo keep >"$work/lkout/coder.md"
mv "$work/lk/.claude/agents" "$work/lk/.claude/agents.real"
ln -s "$work/lkout" "$work/lk/.claude/agents"
rc=0; (cd "$work/lk" && "$sync" --source "$fr") >/dev/null 2>"$work/err" || rc=$?
check "sync_removal_skips_out_of_repo_dir" "$([ -f "$work/lkout/coder.md" ] && grep -q "skipping removal of .claude/agents/coder.md" "$work/err"; echo $?)"

finish
