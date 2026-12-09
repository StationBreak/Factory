# Cloud environment for stationbreaktv

`stationbreaktv-setup.sh` is the setup script for a Claude Code cloud environment that builds and tests the StationBreak Android TV app. It installs JDK 21, the Android SDK (`platforms;android-37`, `build-tools;36.0.0`, `platform-tools`) and gitleaks 8.30.1, then prints how many seconds it took. It is idempotent. The cmdline-tools zip, the gitleaks tarball and the fallback JDK tarball are pinned by sha256 and the script stops on a mismatch; the SDK packages are verified by `sdkmanager` itself (sha1 from Google's repository manifest, over HTTPS). The setup accepts the Android SDK licenses for those packages, as the app's CI already does.

## Create the environment

1. In claude.ai, add a cloud environment. Paste the script into **Setup script** (or choose the file; it is under the 64 KB limit).
2. Network access: **Limited** with **Allow package managers** checked, plus these allowed domains:
   - `dl.google.com` (Android command-line tools and SDK packages)
   - `release-assets.githubusercontent.com` (the host GitHub release downloads redirect to, for gitleaks and the fallback JDK)

   `github.com`, `maven.google.com`, `services.gradle.org` and `plugins.gradle.org` were on the default allowlist when this was written (checked 2026-12-03). If a download is blocked, add the host it names.
3. Attach two repos: stationbreaktv, and the private memory repo as the second repo. With more than one repo a session loads no repo `.claude/settings.json` hooks, which is why the toolchain is installed here and not in a SessionStart hook.
4. Add `JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64` and `ANDROID_HOME=/opt/android-sdk` under **Environment variables** too (the image's default JDK may already be 21, but set it so the path is certain). Put no tokens or secrets in the script or the variables; GitHub access goes through the cloud GitHub proxy.

## Pins and where they come from

| Pin | Value | Source |
| --- | --- | --- |
| JDK | 21 (`jvmToolchain(21)`) | apt `openjdk-21-jdk-headless`, else the pinned Temurin 21.0.13.1+2 tarball from github.com/adoptium/temurin21-binaries, sha256 `bb8a93f9...222e` from the asset's `.sha256.txt`; a line is logged when the fallback runs |
| compileSdk | 37 | `gradle/libs.versions.toml` in stationbreaktv. targetSdk is 34 and needs no SDK platform to build |
| build-tools | 36.0.0 | The app pins none. This is AGP 9.5.1's default, and its CI installs the same 36.0.0 |
| cmdline-tools | build 17093898 | Zip sha256 `c71a5ad0...da9d3`. Google publishes only the sha1 (`004febf4...9652`, in `repository2-3.xml`); the sha256 was computed from a download that matched that sha1 |
| gitleaks | 8.30.1 | `gitleaks_8.30.1_checksums.txt` on the GitHub release (linux_x64) |

## Assumptions

- The cloud docs say setup scripts run as root on Ubuntu 24.04 before Claude starts, and name no environment file for them (`CLAUDE_ENV_FILE` belongs to SessionStart hooks). The script writes `JAVA_HOME` and `ANDROID_HOME` to `/etc/environment` and `/etc/profile.d/stationbreaktv.sh`; step 4 above is the documented fallback. Confirm in the first session with `echo $JAVA_HOME`.
- The script runs `git config --system core.hooksPath .githooks`, so every cloud clone runs its vendored `.githooks/pre-push` gate (a repo without `.githooks/` has no hooks); repo `.claude/settings.json` hooks do not load in multi-repo sessions, so nothing else would enforce it.
- The script must finish in about five minutes for the environment to be cached. The first run's printed seconds is the check.
- The script appends `systemProp.org.gradle.internal.repository.max.retries=8` and `...initial.backoff=5000` to `~/.gradle/gradle.properties` for root and `/home/user` (Maven 429s); re-paste the setup script into the environment for it to apply.

## First-session checks

- `echo $JAVA_HOME` prints the JDK 21 path.
- `git config core.hooksPath` prints `.githooks`.
- A push without a review record is refused.
