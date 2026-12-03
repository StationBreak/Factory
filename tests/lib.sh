#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Shared test helpers. Source it from a tests/*.test.sh; it sets $work (a temp dir removed on exit).
set -euo pipefail

# A hook exports GIT_DIR and friends; without this every git call below would hit the real repo, not its temp dir.
unset $(git rev-parse --local-env-vars)

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0
total=0

check() { # <description> <condition exit status>
  total=$((total + 1))
  if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}

make_repo() { # <dir>: a git repo on main with one commit and a local identity
  git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.name "Factory Test"
  git -C "$1" config user.email "test@example.invalid"
  git -C "$1" config commit.gpgsign false
  git -C "$1" commit -q --allow-empty -m "initial"
}

finish() {
  echo "$((total - failures))/$total checks passed"
  [ "$failures" -eq 0 ] || exit 1
}
