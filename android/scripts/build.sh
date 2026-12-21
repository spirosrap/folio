#!/usr/bin/env bash
# Builds Folio for Android, runs its checks, and installs it on the phone connected with adb.
#   scripts/build.sh               tests, lint, signed release build, install
#   scripts/build.sh --no-install
# The release key lives outside the repository: $FOLIO_ANDROID_HOME (default ~/.local/share/folio-android)
# holds folio-release.jks and a file named password. Without them the release build is left unsigned.
set -euo pipefail
cd "$(dirname "$0")/.."
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
keys="${FOLIO_ANDROID_HOME:-$HOME/.local/share/folio-android}"
if [[ -f "$keys/folio-release.jks" && -f "$keys/password" ]]; then
  export FOLIO_ANDROID_KEYSTORE="$keys/folio-release.jks" FOLIO_ANDROID_KEY_ALIAS=folio
  FOLIO_ANDROID_STORE_PASSWORD="$(cat "$keys/password")"; export FOLIO_ANDROID_STORE_PASSWORD
  export FOLIO_ANDROID_KEY_PASSWORD="$FOLIO_ANDROID_STORE_PASSWORD"
fi
scripts/privacy-check.sh
./gradlew --console=plain testDebugUnitTest lintRelease assembleRelease
apk=app/build/outputs/apk/release/app-release.apk
[[ -f "$apk" ]] || apk=app/build/outputs/apk/release/app-release-unsigned.apk
echo "built $apk"
if [[ "${1:-}" != "--no-install" ]]; then
  adb install -r "$apk"
  adb shell am broadcast -a android.appwidget.action.APPWIDGET_UPDATE -n com.spiros.folio/.GlanceWidget >/dev/null || true
fi
