#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests the shipped content: agent frontmatter, the no-verify hook, and that nothing private is published.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
root="$here/.."
cd "$root"

for f in agents/*.md; do
  fm="$(awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1{print}' "$f")"
  ok=0
  for k in name tools model; do printf '%s\n' "$fm" | grep -q "^$k:" || ok=1; done
  check "frontmatter $f" "$ok"
done
check "agents_has_pr_reviewer" "$([ -f agents/pr-reviewer.md ] && echo 0 || echo 1)"
if sed -n '/^tools:/p' agents/pr-reviewer.md | grep -Eq 'Bash|Write|Edit'; then check "pr_reviewer_read_only" 1; else check "pr_reviewer_read_only" 0; fi

hook="hooks/block-no-verify.sh"
run_hook() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | bash "$hook" 2>"$work/err"; }
denied() { # <name> <command>
  local rc=0; run_hook "$2" || rc=$?
  [ "$rc" -eq 2 ] && [ -s "$work/err" ]; check "$1" $?
}
allowed() { local rc=0; run_hook "$2" || rc=$?; [ "$rc" -eq 0 ]; check "$1" $?; }
denied block_no_verify_denies "git push --no-verify"
denied block_commit_n_denied "git commit -n -m x"
denied block_commit_no_verify_denied "git commit --no-verify -m x"
denied block_chained_push_denied "make && git push origin feat --no-verify"
denied block_c_hookspath_denied "git -c core.hooksPath=/dev/null push origin feat"
denied block_c_hookspath_commit_denied "git -c core.hooksPath=/dev/null commit -m x"
denied block_config_env_hookspath_denied "git --config-env=core.hooksPath=X push origin feat"
denied block_git_config_count_env_denied "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git push origin feat"
denied block_git_config_export_denied "export GIT_CONFIG_PARAMETERS=x; git push origin feat"
denied block_persistent_hookspath_denied "git config core.hooksPath /dev/null"
denied block_global_hookspath_denied "git config --global core.hookspath /dev/null"
denied block_get_comment_bypass_denied "git config core.hooksPath /dev/null #--get"
denied block_git_dir_option_denied "git --git-dir=.git push --no-verify"
denied block_no_pager_denied "git --no-pager commit --no-verify -m x"
denied block_dash_P_denied "git -P push --no-verify"
denied block_subshell_denied "echo \$(git push --no-verify)"
denied block_backtick_denied 'echo `git push --no-verify`'
denied block_quoted_git_denied '\"git\" push --no-verify'
denied block_bash_c_denied 'bash -c \"git push --no-verify\"'
denied block_env_quoted_denied 'env \"GIT_CONFIG_COUNT=1\" git push origin feat'
denied block_no_ver_prefix_denied "git push --no-ver origin feat"
denied block_no_verif_prefix_denied "git commit --no-verif -m x"
denied block_quoted_hookspath_denied 'git config \"core.hooksPath\" /dev/null'
denied block_dir_C_config_denied "git -C . config core.hooksPath /dev/null"
denied block_comment_get_bypass_denied 'git -c core.hooksPath=/dev/null push origin issue-1 # config --get core.hooksPath'
denied block_abs_path_git_denied '/usr/bin/git push --no-verify'
denied block_abs_path_git_hookspath_denied '/usr/bin/git -c core.hooksPath=/dev/null push'
run_hook_json() { printf '%s' "$1" | bash "$hook" 2>"$work/err"; }
rc=0; run_hook_json '{"tool_input":{"command":"git config --get core.hooksPath","description":"read it"}}' || rc=$?
check "block_trailing_description_get_allowed" "$([ "$rc" -eq 0 ]; echo $?)"
rc=0; run_hook_json '{"tool_input":{"command":"git push --no-verify","description":"x"}}' || rc=$?
check "block_trailing_description_still_denied" "$([ "$rc" -eq 2 ]; echo $?)"
rc=0; run_hook_json '{"tool_input":{"command":"git commit -m \"say hi\" --no-verify","description":"x"}}' || rc=$?
check "block_escaped_quote_in_command_denied" "$([ "$rc" -eq 2 ]; echo $?)"
denied block_json_tab_denied 'git\tpush\t--no-verify'
denied block_json_tab_hookspath_denied 'git\t-c\tcore.hooksPath=/dev/null\tpush'
allowed block_get_all_hookspath_allowed "git config --get-all core.hooksPath"
allowed block_get_hookspath_allowed "git config --get core.hooksPath"
allowed block_config_other_allowed "git config user.name x"
allowed block_no_verify_allows_plain_push "git push origin feat"
allowed block_push_n_allowed "git push -n origin feat"
allowed block_commit_plain_allowed "git commit -s -m x"
allowed block_other_command_allowed "ls -n"

# factory-check refuses to run on a dirty vendored tree (checked before any test runs).
d="$work/chk"
make_repo "$d"
mkdir -p "$d/scripts" "$d/.claude"
cp scripts/factory-check "$d/scripts/"
echo x >"$d/.claude/stray"
rc=0; (cd "$d" && bash scripts/factory-check HEAD HEAD) 2>"$work/err" >/dev/null || rc=$?
[ "$rc" -eq 1 ] && grep -q "uncommitted" "$work/err" && grep -q "\.claude/stray" "$work/err"; check "factory_check_refuses_dirty_tree" $?
rm "$d/.claude/stray"
echo '{}' >"$d/.claude/settings.local.json"
rc=0; (cd "$d" && bash scripts/factory-check HEAD HEAD) 2>"$work/err" >/dev/null || rc=$?
if grep -q "uncommitted" "$work/err"; then check "factory_check_ignores_settings_local" 1; else check "factory_check_ignores_settings_local" 0; fi
[ -f "$d/.claude/settings.local.json" ]; check "factory_check_keeps_settings_local" $?

# Public repo: no private terms. Generic checks are inline; the real list is a local file (FACTORY_PRIVATE_TERMS_FILE), never committed.
if grep -rIiEl 'bedroom|@gmail' --exclude-dir=.git --exclude-dir=tests --exclude-dir=.superpowers .; then
  check "public_content_clean_generic" 1
else check "public_content_clean_generic" 0; fi
if [ -z "${FACTORY_PRIVATE_TERMS_FILE:-}" ]; then
  echo "skip public_content_clean (FACTORY_PRIVATE_TERMS_FILE unset)"
  check "public_content_clean" 0
elif grep -rIiF -f <(grep -v '^[[:space:]]*$' "$FACTORY_PRIVATE_TERMS_FILE") --exclude-dir=.git --exclude-dir=.superpowers .; then
  check "public_content_clean" 1
else check "public_content_clean" 0; fi

finish
