#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Setup script for a Claude Code cloud environment (Ubuntu 24.04, runs as root, before Claude starts) that
# can build and test the StationBreak Android TV app: JDK 17, Android SDK, gitleaks.
# Idempotent: a re-run skips what is installed. Every download is checked against a pinned or
# API-published sha256 and the script stops on a mismatch.
set -euo pipefail
start=$SECONDS

# Pins. Sources: see cloud/README.md.
CMDLINE_TOOLS_BUILD=17093898
CMDLINE_TOOLS_SHA256=c71a5ad028f8cd0ed744b0876beb0007f93d082a7ba3e215685bb2b6420da9d3
PLATFORM="platforms;android-37"      # compileSdk in the app's gradle/libs.versions.toml
BUILD_TOOLS="build-tools;36.0.0"     # AGP 9.5.1's default; the app pins none
GITLEAKS_VERSION=8.30.1
GITLEAKS_SHA256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb

ANDROID_HOME=/opt/android-sdk
ADOPTIUM_DIR=/opt/temurin-17

[ "$(id -u)" -eq 0 ] || { echo "run as root (cloud setup scripts do)" >&2; exit 1; }

fetch() { # <url> <dest> <sha256>: download and verify
  curl -fsSL --retry 3 -o "$2" "$1"
  echo "$3  $2" | sha256sum -c --status || { echo "sha256 mismatch for $1" >&2; exit 1; }
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# gitleaks has no dependency on the JDK or SDK, so fetch it while they install.
install_gitleaks() {
  if command -v gitleaks >/dev/null && gitleaks version 2>/dev/null | grep -q "$GITLEAKS_VERSION"; then return; fi
  fetch "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz" \
    "$work/gitleaks.tgz" "$GITLEAKS_SHA256"
  tar -xzf "$work/gitleaks.tgz" -C /usr/local/bin gitleaks
}
install_gitleaks &
gitleaks_pid=$!

# JDK 17: Ubuntu's own package if apt has it, else the Adoptium Temurin tarball (checksum from the API).
install_jdk() {
  apt-get update -qq
  if apt-get install -y -qq openjdk-17-jdk-headless >/dev/null 2>&1; then
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
    return
  fi
  JAVA_HOME=$ADOPTIUM_DIR
  [ -x "$JAVA_HOME/bin/java" ] && return
  local meta link sum
  meta="$(curl -fsSL --retry 3 "https://api.adoptium.net/v3/assets/latest/17/hotspot?architecture=x64&image_type=jdk&os=linux&vendor=eclipse")"
  link="$(python3 -I -c 'import json,sys; print(json.load(sys.stdin)[0]["binary"]["package"]["link"])' <<<"$meta")"
  sum="$(python3 -I -c 'import json,sys; print(json.load(sys.stdin)[0]["binary"]["package"]["checksum"])' <<<"$meta")"
  fetch "$link" "$work/jdk.tgz" "$sum"
  mkdir -p "$JAVA_HOME"
  tar -xzf "$work/jdk.tgz" -C "$JAVA_HOME" --strip-components=1
}
install_jdk
"$JAVA_HOME/bin/java" -version 2>&1 | grep -q 'version "17\.' || { echo "JDK at $JAVA_HOME is not 17" >&2; exit 1; }

# Android command-line tools, then the packages the app needs.
sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$sdkmanager" ]; then
  fetch "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip" \
    "$work/cmdline-tools.zip" "$CMDLINE_TOOLS_SHA256"
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  unzip -q "$work/cmdline-tools.zip" -d "$work/unzipped"
  mv "$work/unzipped/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
fi
export JAVA_HOME ANDROID_HOME
if [ ! -d "$ANDROID_HOME/platforms/android-37" ] || [ ! -d "$ANDROID_HOME/build-tools/36.0.0" ] || [ ! -d "$ANDROID_HOME/platform-tools" ]; then
  # `yes` gets SIGPIPE when sdkmanager stops reading; that is not a failure.
  (set +o pipefail; yes | "$sdkmanager" --licenses >/dev/null)
  "$sdkmanager" "$PLATFORM" "$BUILD_TOOLS" "platform-tools" >/dev/null
fi

wait "$gitleaks_pid"

# Persist the variables. shortcut: the cloud docs name no environment file for setup scripts (CLAUDE_ENV_FILE is
# for SessionStart hooks), so write /etc/environment and /etc/profile.d; also set them in the environment's variables.
sed -i '/^JAVA_HOME=/d;/^ANDROID_HOME=/d' /etc/environment
printf 'JAVA_HOME=%s\nANDROID_HOME=%s\n' "$JAVA_HOME" "$ANDROID_HOME" >>/etc/environment
cat >/etc/profile.d/stationbreaktv.sh <<PROFILE
export JAVA_HOME=$JAVA_HOME
export ANDROID_HOME=$ANDROID_HOME
export PATH="\$JAVA_HOME/bin:\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$PATH"
PROFILE

echo "stationbreaktv cloud setup finished in $((SECONDS - start)) seconds"
