#!/usr/bin/env bash
# Builds the Play Store app bundle (.aab).
#
# - Never a personal build: Pro stays locked and is sold through Google Play.
# - Your personal data (assets/seed/my_data.json) is moved out of the project
#   for the build and put back afterwards, even if the build fails.
# - The finished bundle is checked to make sure the file isn't inside.
set -euo pipefail
cd "$(dirname "$0")/.."

seed="assets/seed/my_data.json"
hold="$(mktemp -d)"
if [[ -f "$seed" ]]; then
  mv "$seed" "$hold/my_data.json"
  trap 'mv "$hold/my_data.json" "'"$PWD/$seed"'" && rmdir "$hold"' EXIT
else
  rmdir "$hold"
fi

flutter build appbundle --release

aab="build/app/outputs/bundle/release/app-release.aab"
if unzip -l "$aab" | grep -q "my_data.json"; then
  echo "STOP: $aab contains my_data.json. Do not upload it." >&2
  rm -f "$aab"
  exit 1
fi
echo
echo "Store bundle ready: $aab (no personal data inside)."
