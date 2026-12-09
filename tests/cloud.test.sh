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
for pin in android-37 36.0.0 8.30.1 17093898 bb8a93f9; do
  check "pin_${pin}_in_script_and_readme" "$(grep -q "$pin" "$s" && grep -q "$pin" "$r"; echo $?)"
done
check "script_fails_closed_on_checksum" "$(grep -q 'sha256 mismatch' "$s"; echo $?)"
check "no_latest_api_call" "$(! grep -q 'api.adoptium.net' "$s"; echo $?)"
check "curl_https_only" "$(! grep 'curl ' "$s" | grep -v -- "--proto '=https'" | grep -q .; echo $?)"
check "script_sets_hookspath_system_wide" "$(grep -q '^git config --system core.hooksPath .githooks$' "$s"; echo $?)"
check "leftover_target_dirs_removed_before_rename" "$(grep -q 'rm -rf "\$JAVA_HOME.staging" "\$JAVA_HOME"' "$s" && grep -q 'rm -rf "\$ANDROID_HOME/cmdline-tools/latest"' "$s"; echo $?)"
check "script_sets_gradle_429_retries" "$(grep -q "internal.repository.max.retries=8" "$s" && grep -q "internal.repository.initial.backoff=5000" "$s"; echo $?)"
finish
