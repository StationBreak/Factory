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

if [ "${HARNESS_SELFTEST_FAIL:-}" = 1 ]; then check "deliberate failure" 1; fi
finish
