#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Setup script for a Claude Code cloud environment (Ubuntu 24.04, runs as root, before Claude starts) that
# can build and test the StationBreak Android TV app: JDK 21, Android SDK, gitleaks.
# Idempotent: a re-run skips what is installed. The cmdline-tools zip, the gitleaks tarball and the fallback JDK
# tarball are pinned by sha256 and the script stops on a mismatch. sdkmanager packages are verified by sdkmanager
# itself (sha1 from Google's repository manifest, over HTTPS).
set -euo pipefail
start=$SECONDS

# Pins. Sources: see cloud/README.md.
CMDLINE_TOOLS_BUILD=17093898
CMDLINE_TOOLS_SHA256=c71a5ad028f8cd0ed744b0876beb0007f93d082a7ba3e215685bb2b6420da9d3
PLATFORM="platforms;android-37"      # compileSdk in the app's gradle/libs.versions.toml
BUILD_TOOLS="build-tools;36.0.0"     # AGP 9.5.1's default; the app pins none
GITLEAKS_VERSION=8.30.1
GITLEAKS_SHA256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
# Fallback JDK, used only if apt has no openjdk-21. sha256 from the asset's published .sha256.txt.
TEMURIN_URL="https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz"
TEMURIN_SHA256=bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e

ANDROID_HOME=/opt/android-sdk
ADOPTIUM_DIR=/opt/temurin-21

[ "$(id -u)" -eq 0 ] || { echo "run as root (cloud setup scripts do)" >&2; exit 1; }

fetch() { # <url> <dest> <sha256>: download and verify
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL --retry 3 -o "$2" "$1"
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

# JDK 21: Ubuntu's own package if apt has it, else the pinned Temurin tarball.
install_jdk() {
  apt-get update -qq
  if apt-get install -y -qq openjdk-21-jdk-headless >/dev/null 2>&1; then
    JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
    return
  fi
  echo "apt has no openjdk-21-jdk-headless; installing pinned Temurin 21 from GitHub" >&2
  JAVA_HOME=$ADOPTIUM_DIR
  [ -x "$JAVA_HOME/bin/java" ] && return
  fetch "$TEMURIN_URL" "$work/jdk.tgz" "$TEMURIN_SHA256"
  # Stage, then rename, so an interrupted run is not mistaken for an install.
  rm -rf "$JAVA_HOME.staging" "$JAVA_HOME" # a half-finished earlier run leaves a JDK dir that would make mv nest
  mkdir -p "$JAVA_HOME.staging"
  tar -xzf "$work/jdk.tgz" -C "$JAVA_HOME.staging" --strip-components=1
  mv "$JAVA_HOME.staging" "$JAVA_HOME"
}
install_jdk
"$JAVA_HOME/bin/java" -version 2>&1 | grep -q 'version "21\.' || { echo "JDK at $JAVA_HOME is not 21" >&2; exit 1; }

# Android command-line tools, then the packages the app needs.
sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$sdkmanager" ]; then
  fetch "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip" \
    "$work/cmdline-tools.zip" "$CMDLINE_TOOLS_SHA256"
  # Stage inside the SDK dir (same filesystem), then rename into place.
  rm -rf "$ANDROID_HOME/.staging"
  mkdir -p "$ANDROID_HOME/.staging" "$ANDROID_HOME/cmdline-tools"
  unzip -q "$work/cmdline-tools.zip" -d "$ANDROID_HOME/.staging"
  rm -rf "$ANDROID_HOME/cmdline-tools/latest" # a leftover would make mv nest
  mv "$ANDROID_HOME/.staging/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf "$ANDROID_HOME/.staging"
fi
export JAVA_HOME ANDROID_HOME
if [ ! -d "$ANDROID_HOME/platforms/android-37" ] || [ ! -d "$ANDROID_HOME/build-tools/36.0.0" ] || [ ! -d "$ANDROID_HOME/platform-tools" ]; then
  # Accepts the SDK licenses for these packages only, as the app's CI does. `yes` gets SIGPIPE when sdkmanager
  # stops reading; that is not a failure, and sdkmanager's own exit status is checked.
  yes | "$sdkmanager" "$PLATFORM" "$BUILD_TOOLS" "platform-tools" >/dev/null || [ "${PIPESTATUS[1]}" -eq 0 ]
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

# Maven Central and the Gradle plugin portal answer 429 to cloud IPs. Retry harder, for root and the default user.
# Appended once per file; an existing file is never replaced. Checksum verification stays on.
for home in /root /home/user; do
  [ -d "$home" ] || continue
  props="$home/.gradle/gradle.properties"
  mkdir -p "$home/.gradle"
  # a file that lacks a final newline would glue the first appended line onto its last line
  [ ! -s "$props" ] || [ -z "$(tail -c1 "$props")" ] || echo >>"$props"
  for kv in systemProp.org.gradle.internal.repository.max.retries=8 systemProp.org.gradle.internal.repository.initial.backoff=5000; do
    grep -qxF "$kv" "$props" 2>/dev/null || echo "$kv" >>"$props"
  done
  [ "$home" = /root ] || chown "$(stat -c %u:%g "$home")" "$home/.gradle" "$props"
done

# Cloud clones are fresh, so core.hooksPath is unset and the vendored .githooks/pre-push gate would never run.
# System-wide and relative: each repo resolves it to its own .githooks; a repo without one has no hooks. `git config`
# on the same key and value is idempotent.
git config --system core.hooksPath .githooks

echo "stationbreaktv cloud setup finished in $((SECONDS - start)) seconds"
