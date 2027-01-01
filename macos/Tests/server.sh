#!/bin/sh
# Starts Folio's server the way the app does (through mac/launch.py) on an empty ledger, checks that it answers,
# then takes its parent away without stopping it and checks that it stops by itself. Needs no network and no screen.
#   sh Tests/server.sh dist/Folio.app
set -eu
res="${1:?path to Folio.app}/Contents/Resources"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
port=${FOLIO_PORT:-8798}

# A parent of its own, so that the parent can be taken away.
cat > "$work/parent.sh" <<SH
FOLIO_DATA="$work/portfolio.json" FOLIO_PORT=$port FOLIO_HOST=127.0.0.1 PYTHONDONTWRITEBYTECODE=1 \\
  python3 "$res/mac/launch.py" "$res/folio/server.py" > "$work/server.log" 2>&1 &
echo \$! > "$work/server.pid"
exec sleep 600
SH
sh "$work/parent.sh" &
parent=$!

n=0
until curl -fs -o "$work/icon.svg" "http://127.0.0.1:$port/icon.svg"; do
    n=$((n + 1))
    [ "$n" -lt 100 ] || { echo "The server did not answer:"; cat "$work/server.log"; exit 1; }
    sleep 0.2
done
cmp -s "$work/icon.svg" "$res/folio/icon.svg" || { echo "The server answered with something else"; exit 1; }
curl -fs "http://127.0.0.1:$port/" | grep -q "<title>Folio" || { echo "The page is not Folio's"; exit 1; }

server=$(cat "$work/server.pid")
kill -9 "$parent"
wait "$parent" 2>/dev/null || true
n=0
while kill -0 "$server" 2>/dev/null; do
    n=$((n + 1))
    [ "$n" -lt 50 ] || { echo "The server outlived its parent"; kill "$server"; exit 1; }
    sleep 0.2
done
echo "The server answers, and stops when its parent is gone."
