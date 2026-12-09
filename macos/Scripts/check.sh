#!/bin/zsh
# Checks the built app: opens it off the screen on a made-up ledger (Tests/demo-ledger.json), opens every page,
# presses the keys, switches the theme and saves an export, and fails if anything goes wrong in the page.
# It needs the network (prices come from Yahoo) and a logged-in desktop. Nothing of yours is read or changed.
#
#   zsh Scripts/check.sh                 pictures of each page go to a temporary folder
#   OUT=pictures zsh Scripts/check.sh    … or are kept in ./pictures
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/dist/Folio.app"
[[ -d "$APP" ]] || zsh "$ROOT/Scripts/build_app.sh" >/dev/null

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$ROOT/Tests/demo-ledger.json" "$WORK/portfolio.json"

FOLIO_DATA="$WORK/portfolio.json" FOLIO_PORT="${FOLIO_PORT:-8799}" \
  "$APP/Contents/MacOS/Folio" --drive "$ROOT/Tests/pages.json" --out "${OUT:-$WORK/pictures}" 2> >(grep -v sandbox_extension_issue_file >&2)
test -s "${OUT:-$WORK/pictures}"/folio-*.csv   # the export was saved
print "Folio for Mac: every page opens and the keys, the theme and saving work."
