#!/bin/zsh
# Builds Folio and puts it in /Applications (in ~/Applications when that one cannot be written to).
#
#   zsh Scripts/install.sh            build and install; a Folio that was open is opened again
#   zsh Scripts/install.sh --open     … and open it either way
#   SKIP_BUILD=1 zsh Scripts/install.sh   install the dist/Folio.app that is already built
set -euo pipefail

ROOT="${0:A:h:h}"
BUILT="$ROOT/dist/Folio.app"

[[ "${SKIP_BUILD:-0}" == 1 ]] || zsh "$ROOT/Scripts/build_app.sh" >/dev/null
[[ -d "$BUILT" ]] || { print -u2 "No app at $BUILT"; exit 1; }

DIR="/Applications"
[[ -w "$DIR" ]] || { DIR="$HOME/Applications"; mkdir -p "$DIR"; }
TARGET="$DIR/Folio.app"

# Only the Folio being replaced is closed, by its path.
running() { pgrep -f "^$TARGET/Contents/MacOS/Folio" >/dev/null 2>&1 }
WAS_OPEN=0
if running; then
  WAS_OPEN=1
  pkill -TERM -f "^$TARGET/Contents/MacOS/Folio" || true
  for (( n = 0; n < 50; n++ )); do running || break; sleep 0.1; done
  if running; then print -u2 "Folio is still running; quit it and run this again."; exit 1; fi
fi

rm -rf "$TARGET"
ditto "$BUILT" "$TARGET"
print "Installed $TARGET ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TARGET/Contents/Info.plist"))"

if [[ "${1:-}" == "--open" || "$WAS_OPEN" == 1 ]]; then open "$TARGET"; fi
