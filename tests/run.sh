#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Runs every tests/*.test.sh; exits non-zero if any of them fails.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
failed=0
for t in "$here"/*.test.sh; do
  echo "== $(basename "$t")"
  bash "$t" || failed=$((failed + 1))
done
[ "$failed" -eq 0 ] || { echo "$failed test file(s) failed"; exit 1; }
