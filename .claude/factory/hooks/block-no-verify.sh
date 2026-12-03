#!/usr/bin/env bash
# generated from StationBreak/Factory@d197daf7c5e8cabbe101ad675dd6620beb8a0fce; edit it in Factory, not here
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Claude PreToolUse hook (matcher: Bash). Denies git push/commit with --no-verify, git commit with -n, and git -c core.hooksPath=....
# Reads the tool JSON on stdin (no jq); deny = exit 2 with the reason on stderr.
# shortcut: a quoted "-n" inside a commit message also trips it; reword the message.
set -euo pipefail

cmd="$(sed -n 's/.*"command"[[:space:]]*:[[:space:]]*"\(.*\)/\1/p' | head -n 1)"
# One command per line: split on ; & | and the JSON newline escape.
segments="$(printf '%s\n' "$cmd" | sed 's/\\n/\n/g; s/[;&|]/\n/g')"
git_re='(^|[[:space:]])git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+'

deny() { echo "blocked: $1. Never skip the pre-push gate; see .claude/factory/workflow.md." >&2; exit 2; }

while IFS= read -r seg; do
  if printf '%s\n' "$seg" | grep -Eq "${git_re}(push|commit)([[:space:]]|\$)" && printf '%s\n' "$seg" | grep -Eq -- '--no-verify'; then
    deny "--no-verify on git push or git commit"
  fi
  if printf '%s\n' "$seg" | grep -Eiq -- '(^|[[:space:]])git[[:space:]].*-c[[:space:]]+core\.hookspath'; then
    deny "-c core.hooksPath on a git command"
  fi
  if printf '%s\n' "$seg" | grep -Eq "${git_re}commit([[:space:]]|\$)" && printf '%s\n' "$seg" | grep -Eq -- '(^|[[:space:]])-[a-zA-Z]*n'; then
    deny "-n (no-verify) on git commit"
  fi
done <<<"$segments"
exit 0
