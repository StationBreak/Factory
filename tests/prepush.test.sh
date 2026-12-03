#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests the pre-push hook (stdin lines piped to it directly) and factory-gitleaks without a scanner.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
root="$here/.."
zero="0000000000000000000000000000000000000000"

git init -q --bare "$work/origin.git"
p="$work/p"
make_repo "$p"
git -C "$p" remote add origin "$work/origin.git"
git -C "$p" push -q origin main
git -C "$p" remote set-head origin main >/dev/null
mkdir -p "$p/.githooks" "$p/.claude/factory/bin" "$p/scripts"
cp "$root/githooks/pre-push" "$p/.githooks/pre-push"
cp "$root/bin/factory-review" "$p/.claude/factory/bin/factory-review"
# Stub check: records its args, fails while $STUB_FAIL exists.
cat >"$p/scripts/factory-check" <<'STUB'
#!/usr/bin/env bash
echo "$@" >"$STUB_OUT"
echo "${GIT_DIR-unset}" >"$STUB_OUT.env"
cat >/dev/null
[ ! -e "$STUB_FAIL" ]
STUB
export STUB_OUT="$work/check.args" STUB_FAIL="$work/check.fail"
git -C "$p" checkout -q -b feat
echo one >"$p/a.txt"
git -C "$p" add -A
git -C "$p" commit -q -m "add a"

rec() { (cd "$p" && .claude/factory/bin/factory-review record --reviewer fresh --verdict OK); }
# hook <lines...>: pipes the given push lines to the hook, stderr to $work/err.
hook() { (cd "$p" && printf '%s\n' "$@" | .githooks/pre-push origin "$work/origin.git") 2>"$work/err"; }
tip() { git -C "$p" rev-parse HEAD; }
fresh() { rm -f "$STUB_OUT" "$STUB_FAIL"; }
mb() { git -C "$p" merge-base HEAD origin/main; }

fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_refuses_without_record" 1; else check "prepush_refuses_without_record" 0; fi
grep -q "factory-review verify" "$work/err" || check "prepush_names_failing_step" 1
grep -q "refs/heads/feat" "$work/err" || check "prepush_names_ref" 1
[ "$(tail -n 1 "$work/err")" = "Do not use --no-verify. See .claude/factory/workflow.md." ]; check "prepush_message_forbids_no_verify" $?

rec; fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_runs_check_then_verify" 0; else check "prepush_runs_check_then_verify" 1; fi
[ "$(cat "$STUB_OUT")" = "$(mb) $(tip)" ]; check "prepush_new_branch_uses_merge_base" $?

fresh; touch "$STUB_FAIL"
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_refuses_when_check_fails" 1; else check "prepush_refuses_when_check_fails" 0; fi
grep -q "scripts/factory-check" "$work/err" || check "prepush_names_check_step" 1

fresh
git -C "$p" update-index --assume-unchanged scripts/factory-check # keep the tree clean
mv "$p/scripts/factory-check" "$work/fc"
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_refuses_missing_check" 1; else check "prepush_refuses_missing_check" 0; fi
grep -q "scripts/factory-check not found" "$work/err" || check "prepush_names_missing_check" 1
mv "$work/fc" "$p/scripts/factory-check"
git -C "$p" update-index --no-assume-unchanged scripts/factory-check

# Existing remote branch: push once, add a commit + record, push again; base is still the merge-base with main.
first="$(tip)"
git -C "$p" push -q origin feat
echo two >"$p/b.txt"; git -C "$p" add -A; git -C "$p" commit -q -m "add b"
git -C "$p" update-ref -d refs/notes/factory-review; rec; fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $first"; then
  [ "$(cat "$STUB_OUT")" = "$(mb) $(tip)" ]; check "prepush_existing_branch_still_uses_merge_base" $?
else check "prepush_existing_branch_still_uses_merge_base" 1; fi

# Several refs: the second fails (no record for other), so the push is refused.
git -C "$p" branch other main
git -C "$p" checkout -q -b other2 main
echo x >"$p/x.txt"; git -C "$p" add -A; git -C "$p" commit -q -m "x"; xsha="$(tip)"
git -C "$p" checkout -q feat
fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero" "refs/heads/other2 $xsha refs/heads/other2 $zero"; then check "prepush_refuses_if_any_ref_fails" 1; else check "prepush_refuses_if_any_ref_fails" 0; fi
grep -q "refs/heads/other2" "$work/err" || check "prepush_names_failing_ref" 1

fresh
if hook "(delete) $zero refs/heads/gone $(tip)"; then [ ! -e "$STUB_OUT" ]; check "prepush_skips_delete" $?; else check "prepush_skips_delete" 1; fi
if hook "refs/tags/v1 $xsha refs/tags/v1 $zero"; then [ ! -e "$STUB_OUT" ]; check "prepush_skips_tags" $?; else check "prepush_skips_tags" 1; fi

# Reverse order: first ref has no record, second would pass; still refused, first ref named.
fresh
if hook "refs/heads/other2 $xsha refs/heads/other2 $zero" "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_refuses_reverse_order" 1; else check "prepush_refuses_reverse_order" 0; fi
grep -q "refs/heads/other2" "$work/err" || check "prepush_reverse_names_first_ref" 1

# Final line without a trailing newline is still checked.
fresh
if (cd "$p" && printf 'refs/heads/other2 %s refs/heads/other2 %s' "$xsha" "$zero" | .githooks/pre-push origin x) 2>"$work/err"; then check "prepush_checks_unterminated_line" 1; else check "prepush_checks_unterminated_line" 0; fi

# The pushed sha must be HEAD (the check runs on the working tree): any other sha is refused.
fresh
git -C "$p" update-ref -d refs/notes/factory-review; rec
fsha="$(tip)"
git -C "$p" checkout -q -b scratch feat
git -C "$p" commit -q --allow-empty -m "scratch"
if hook "refs/heads/feat $fsha refs/heads/feat $zero"; then check "prepush_refuses_tip_not_head" 1; else check "prepush_refuses_tip_not_head" 0; fi
grep -q "check out that branch with a clean tree" "$work/err" || check "prepush_tip_not_head_message" 1
[ ! -e "$STUB_OUT" ]; check "prepush_tip_not_head_skips_check" $?
git -C "$p" checkout -q feat

# Several refs at once must all equal HEAD.
rec; fresh
if hook "refs/heads/feat $(tip) refs/heads/a $zero" "refs/heads/feat $(tip) refs/heads/b $zero"; then check "prepush_multi_ref_all_head_passes" 0; else check "prepush_multi_ref_all_head_passes" 1; fi

# A dirty tracked file refuses; untracked files do not.
fresh
echo dirty >>"$p/a.txt"
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_refuses_dirty_tree" 1; else check "prepush_refuses_dirty_tree" 0; fi
git -C "$p" checkout -q -- a.txt
echo u >"$p/untracked.txt"
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_ignores_untracked_files" 0; else check "prepush_ignores_untracked_files" 1; fi
rm "$p/untracked.txt"

# Skips follow the REMOTE ref: a tag pushed to a branch is gated; a branch pushed to a tag is not.
fresh
if hook "refs/tags/v1 $xsha refs/heads/x $zero"; then check "prepush_tag_to_branch_is_gated" 1; else check "prepush_tag_to_branch_is_gated" 0; fi
grep -q "refs/tags/v1" "$work/err" || check "prepush_tag_to_branch_names_ref" 1
if hook "refs/heads/feat $(tip) refs/tags/v2 $zero"; then [ ! -e "$STUB_OUT" ]; check "prepush_remote_tag_skipped" $?; else check "prepush_remote_tag_skipped" 1; fi

# origin/HEAD target missing but origin/main present: base is still the merge-base with origin/main.
git -C "$p" update-ref -d refs/notes/factory-review; rec; fresh
git -C "$p" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/gone
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then
  [ "$(cat "$STUB_OUT")" = "$(mb) $(tip)" ]; check "prepush_dangling_origin_head_falls_back_to_main" $?
else check "prepush_dangling_origin_head_falls_back_to_main" 1; fi
git -C "$p" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

# First push to an empty origin: no origin/main, so the base is the empty tree.
git init -q --bare "$work/empty.git"
git -C "$p" remote set-url origin "$work/empty.git"
git -C "$p" update-ref -d refs/remotes/origin/main; git -C "$p" update-ref -d refs/remotes/origin/HEAD
fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then
  [ "$(cut -d' ' -f1 "$STUB_OUT")" = "4b825dc642cb6eb9a060e54bf8d69288fbee4904" ]; check "prepush_empty_origin_uses_empty_tree" $?
else check "prepush_empty_origin_uses_empty_tree" 1; fi

# Real (unstubbed) verify through the hook with an empty-tree base and a record made against it.
et=4b825dc642cb6eb9a060e54bf8d69288fbee4904
git -C "$p" update-ref -d refs/notes/factory-review
(cd "$p" && .claude/factory/bin/factory-review record --reviewer fresh --verdict OK --base "$et")
fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_real_verify_empty_tree_base" 0; else check "prepush_real_verify_empty_tree_base" 1; fi
git -C "$p" update-ref -d refs/notes/factory-review
fresh
if hook "refs/heads/feat $(tip) refs/heads/feat $zero"; then check "prepush_real_verify_empty_tree_needs_record" 1; else check "prepush_real_verify_empty_tree_needs_record" 0; fi

# Hook-exported repo variables (absolute GIT_DIR, as in a linked worktree) must not reach the check script.
rec; fresh; rm -f "$STUB_OUT.env"
(cd "$p" && printf '%s\n' "refs/heads/feat $(tip) refs/heads/feat $zero" | GIT_DIR="$p/.git" GIT_WORK_TREE="$p" .githooks/pre-push origin "$work/origin.git") 2>/dev/null || true
[ "$(cat "$STUB_OUT.env")" = "unset" ]; check "prepush_clears_git_dir_for_check" $?

# factory-gitleaks with neither gitleaks nor docker on PATH.
mkdir "$work/nobin"
for t in git mktemp rm; do ln -s "$(command -v "$t")" "$work/nobin/$t"; done
if (cd "$p" && PATH="$work/nobin" "$(command -v bash)" "$root/bin/factory-gitleaks" 4b825dc642cb6eb9a060e54bf8d69288fbee4904 HEAD) >"$work/out" 2>&1; then
  check "gitleaks_without_tool_hints_install" 1
else grep -q "gitleaks 8.30.1" "$work/out"; check "gitleaks_without_tool_hints_install" $?; fi

finish
