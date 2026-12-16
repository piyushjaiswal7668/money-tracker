#!/usr/bin/env bash
# Builds your personal copy (Pro unlocked, your starting data included) and,
# when a phone is connected over USB, installs it while keeping its data.
# Never upload this APK anywhere: it is for your own phone only.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build apk --release --dart-define=PERSONAL_PRO=true

apk="build/app/outputs/flutter-apk/app-release.apk"
adb="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"
if [[ -x "$adb" ]] && "$adb" get-state >/dev/null 2>&1; then
  "$adb" install -r "$apk"
else
  echo "Personal APK ready: $apk (no phone connected, not installed)."
fi
