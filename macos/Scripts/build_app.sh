#!/bin/zsh
# Builds dist/Folio.app.
#
#   zsh Scripts/build_app.sh
#   UNIVERSAL=1 zsh Scripts/build_app.sh           for Apple silicon and Intel in one app
#   APP_IDENTITY="…" zsh Scripts/build_app.sh      signed with that identity (default: signed for this Mac only)
set -euo pipefail

ROOT="${0:A:h:h}"
FOLIO="${ROOT:h}"   # Folio itself: server.py, index.html and icon.svg at the top of this repository
APP="$ROOT/dist/Folio.app"
CONTENTS="$APP/Contents"
RES="$CONTENTS/Resources"
ICONSET="$ROOT/.build/Folio.iconset"
IDENTITY="${APP_IDENTITY:--}"

cd "$ROOT"
for f in server.py index.html icon.svg; do [[ -f "$FOLIO/$f" ]] || { print -u2 "No $FOLIO/$f: build from a checkout of the whole repository"; exit 1; }; done

if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN="$ROOT/.build/apple/Products/Release/Folio"
else
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/Folio"
fi

rm -rf "$APP" "$ICONSET"
mkdir -p "$CONTENTS/MacOS" "$RES/folio" "$RES/mac/bin" "$ICONSET"
cp "$BIN" "$CONTENTS/MacOS/Folio"
cp "$FOLIO/server.py" "$FOLIO/index.html" "$FOLIO/icon.svg" "$RES/folio/"
# which commit of Folio the app carries, and whether its files had changes not yet committed
{ print "commit $(git -C "$FOLIO" rev-parse HEAD 2>/dev/null || print unknown)"
  git -C "$FOLIO" diff --quiet HEAD -- server.py index.html icon.svg 2>/dev/null || print "with changes not yet committed"; } > "$RES/folio/SOURCE"
cp Support/launch.py Support/bridge.js "$RES/mac/"
cp Support/notify-send "$RES/mac/bin/notify-send"
chmod 755 "$RES/mac/bin/notify-send"

# The app's version is Folio's own.
VERSION="$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$FOLIO/server.py" | head -n 1)"
cp Info.plist "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS/Info.plist"

swift Scripts/make_icon.swift "$ROOT/.build/Folio-1024.png"
for spec in \
  "16 icon_16x16.png" \
  "32 icon_16x16@2x.png" \
  "32 icon_32x32.png" \
  "64 icon_32x32@2x.png" \
  "128 icon_128x128.png" \
  "256 icon_128x128@2x.png" \
  "256 icon_256x256.png" \
  "512 icon_256x256@2x.png" \
  "512 icon_512x512.png" \
  "1024 icon_512x512@2x.png"; do
  size="${spec%% *}"
  name="${spec#* }"
  sips -z "$size" "$size" "$ROOT/.build/Folio-1024.png" --out "$ICONSET/$name" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$RES/Folio.icns"

if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

echo "$APP"
