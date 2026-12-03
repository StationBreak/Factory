#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests cloud/stationbreaktv-setup.sh without running it: it parses, and its pins match the README.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "$here/lib.sh"
s="$here/../cloud/stationbreaktv-setup.sh"
r="$here/../cloud/README.md"

check "setup_script_parses" "$(bash -n "$s"; echo $?)"
for pin in android-37 36.0.0 8.30.1 17093898; do
  check "pin_${pin}_in_script_and_readme" "$(grep -q "$pin" "$s" && grep -q "$pin" "$r"; echo $?)"
done
check "script_fails_closed_on_checksum" "$(grep -q 'sha256 mismatch' "$s"; echo $?)"
finish
