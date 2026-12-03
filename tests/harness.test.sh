#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests the harness itself: make_repo builds a usable repo, and a failing check makes the run fail.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"

make_repo "$work/r"
check "make_repo creates a commit" $(git -C "$work/r" rev-parse HEAD >/dev/null; echo $?)
check "make_repo uses branch main" $([ "$(git -C "$work/r" branch --show-current)" = main ]; echo $?)
check "make_repo sets a local identity" $([ "$(git -C "$work/r" config --local user.email)" = test@example.invalid ]; echo $?)

# With GIT_DIR/GIT_WORK_TREE exported (as a hook does), the harness must leave that repo untouched.
make_repo "$work/victim"
v="$work/victim/.git"
before="$(cat "$v/config"; git -C "$work/victim" branch; git -C "$work/victim" rev-parse HEAD)"
inner="$work/inner"
(export GIT_DIR="$v" GIT_WORK_TREE="$work/victim"; cd "$work"
 source "$here/lib.sh"; make_repo "$inner"; git -C "$inner" branch leak) >/dev/null 2>&1
after="$(cat "$v/config"; git -C "$work/victim" branch; git -C "$work/victim" rev-parse HEAD)"
check "harness_ignores_exported_git_dir" $([ "$before" = "$after" ] && [ -d "$inner/.git" ]; echo $?)

if [ "${HARNESS_SELFTEST_FAIL:-}" = 1 ]; then check "deliberate failure" 1; fi
finish
