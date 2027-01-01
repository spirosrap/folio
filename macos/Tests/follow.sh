#!/bin/zsh
# Checks "following another Folio" with made-up ledgers in a temporary folder: `there` plays the other Folio's
# data folder, `here` is this Folio's. Like check.sh it needs the network and a logged-in desktop.
#   zsh Tests/follow.sh
set -uo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/dist/Folio.app/Contents/MacOS/Folio"
[[ -x "$APP" ]] || { print -u2 "Build the app first: zsh Scripts/build_app.sh"; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/there/backups" "$T/here"

fail() { print -u2 "FAILED: $1"; [[ -f "$T/out" ]] && cut -c1-300 "$T/out" >&2; exit 1; }
same() { cmp -s "$T/there/$1" "$T/here/$1"; }
add() {   # add <ledger> <id>: one more entry
  /usr/bin/python3 - "$1" "$2" <<'PY'
import json, sys
path, tid = sys.argv[1], sys.argv[2]
d = json.load(open(path))
d["transactions"].append({"id": tid, "type": "deposit", "date": "2026-12-01", "amount": 10, "note": tid})
json.dump(d, open(path, "w"), indent=1)
PY
}
open_folio() {   # open_folio <followed> <steps>: runs Folio on `here`, its report goes to $T/out
  FOLIO_DATA="$T/here/portfolio.json" FOLIO_PORT="${FOLIO_PORT:-8799}" FOLIO_FOLLOW="$1" "$APP" --drive "$2" --out "$T/pictures" > "$T/out" 2>/dev/null
}

cp "$ROOT/Tests/demo-ledger.json" "$T/there/portfolio.json"
printf '{"t": 1796800000, "v": 7000.0, "d": 6600.0}\n{"t": 1796800300, "v": 7001.0, "d": 6600.0}\n{"t": 17968006' > "$T/there/history.jsonl"   # the last line half-written
echo '{"notes": []}' > "$T/there/learn.json"
echo '{"old": true}' > "$T/there/backups/x.json"; echo "not Folio's" > "$T/there/notes.txt"
echo '{"devices": [{"id": "x", "name": "A phone", "hash": "0"}]}' > "$T/there/devices.json"   # the other computer's own

/usr/bin/python3 - "$T" <<'PY'
import json, sys
t = sys.argv[1]
listen = {"js": "window.said = []; new MutationObserver(l => l.forEach(m => m.addedNodes.forEach(n => said.push(n.textContent)))).observe(document.getElementById('toasts'), { childList: true }); return true"}
there = {"until": "typeof S !== 'undefined' && S && document.querySelectorAll('#rows tr').length > 0", "for": 60}
told = {"js": "await new Promise(r => setTimeout(r, 1200)); return { entries: S.transactions.length, said: window.said }"}
json.dump([listen, there, told], open(t + "/open.json", "w"))
json.dump([there, {"minimize": True}, {"wait": 12}, {"window": True}], open(t + "/minimized.json", "w"))
json.dump([listen, there, told, {"js": "return 'change it now'"}, {"wait": 16}, there,
           {"js": "return { left_open: S.transactions.length }"}], open(t + "/leave.json", "w"))
json.dump([listen, there, told, {"js": "window.sameVisit = true; return 'change it now'"}, {"wait": 6}, {"fetch": True}, there,
           {"js": "return { entries: S.transactions.length, loaded_afresh: !window.sameVisit, said: [...document.querySelectorAll('#toasts .toast')].map(t => t.textContent) }"},
           {"fetch": True}], open(t + "/stay.json", "w"))
json.dump([listen, there, told, {"js": "window.sameVisit = true; return 'change it now'"}, {"wait": 6}, {"fetch": True}, {"wait": 2},
           {"js": "return { same_visit: !!window.sameVisit }"}], open(t + "/own.json", "w"))
PY

# 1. The first time, everything comes from the other Folio, and only Folio's files.
open_folio "$T/there" "$T/open.json" || fail "Folio did not open"
same portfolio.json && same learn.json || fail "the first fetch did not bring the ledger"
[[ ! -e "$T/here/notes.txt" && ! -e "$T/here/backups/x.json" ]] || fail "something that is not Folio's data was fetched"
[[ ! -e "$T/here/devices.json" && ! -e "$T/here/.following/devices.json" ]] || fail "the other computer's paired devices were fetched"
grep -q '"entries":35' "$T/out" && grep -q 'Ledger updated from there' "$T/out" || fail "the page does not show the fetched ledger, or did not say so"
! grep -q '17968006$' "$T/here/history.jsonl" || fail "a half-written line of the value history was taken"

# 2. An entry recorded here is replaced by the other ledger, and the ledger as it was is kept.
add "$T/here/portfolio.json" recorded-here; add "$T/there/portfolio.json" recorded-there
open_folio "$T/there" "$T/open.json" || fail "Folio did not open the second time"
same portfolio.json || fail "the ledger here is not the other one"
grep -q recorded-here "$T"/here/backups/replaced-*.json 2>/dev/null || fail "the replaced ledger was not kept"
grep -q '"entries":36' "$T/out" || fail "the page does not show the other ledger"

# 3. A change over there while Folio is open here arrives at the next fetch, and the page shows it by itself.
rm -f "$T/out"
open_folio "$T/there" "$T/stay.json" &
folio=$!
until grep -q "change it now" "$T/out" 2>/dev/null; do sleep 0.2; kill -0 $folio 2>/dev/null || fail "Folio stopped early"; done
add "$T/there/portfolio.json" later; echo '{"notes": [1]}' > "$T/there/learn.json"
wait $folio || fail "a step failed while Folio stayed open"
same portfolio.json && same learn.json || fail "the change did not arrive"
grep -q '"entries":37' "$T/out" && grep -q '"loaded_afresh":true' "$T/out" || fail "the page did not show the change by itself"
grep -q '"arrived":\[\],"changed":\[\],' "$T/out" || fail "a second fetch right after found something to replace again"

# 4. When the other Folio cannot be reached, this one opens on what it has and says so.
cp "$T/here/portfolio.json" "$T/before.json"
open_folio "$T/nowhere" "$T/open.json" || fail "Folio did not open without the other one"
grep -q 'Could not reach nowhere' "$T/out" && grep -q '"entries":37' "$T/out" || fail "Folio did not say that it could not reach the other one"
cmp -s "$T/before.json" "$T/here/portfolio.json" || fail "the ledger changed although nothing was fetched"

# 5. What this Mac's own server wrote to a file is put back quietly: the page is not loaded afresh for it.
rm -f "$T/out"
open_folio "$T/there" "$T/own.json" &
folio=$!
until grep -q "change it now" "$T/out" 2>/dev/null; do sleep 0.2; kill -0 $folio 2>/dev/null || fail "Folio stopped early"; done
echo '{"notes": ["written here"]}' > "$T/here/learn.json"
wait $folio || fail "a step failed"
same learn.json || fail "a file written to here was not put back"
grep -q '"arrived":\[\]' "$T/out" && grep -q '"same_visit":true' "$T/out" || fail "the page was loaded afresh although nothing was new over there"

# 6. Left open, Folio looks by itself (every five minutes; every six seconds for this check).
rm -f "$T/out"
FOLIO_FOLLOW_EVERY=6 open_folio "$T/there" "$T/leave.json" &
folio=$!
until grep -q "change it now" "$T/out" 2>/dev/null; do sleep 0.2; kill -0 $folio 2>/dev/null || fail "Folio stopped early"; done
add "$T/there/portfolio.json" while-left-open
wait $folio || fail "a step failed while Folio was left open"
same portfolio.json && grep -q '"left_open":38' "$T/out" || fail "a Folio left open did not fetch by itself"

# 7. Change the source only after AppKit reports the window minimized. No manual fetch or restore.
rm -f "$T/out"
FOLIO_FOLLOW_EVERY=6 open_folio "$T/there" "$T/minimized.json" &
folio=$!
until grep -q '"minimized":true' "$T/out" 2>/dev/null; do sleep 0.2; kill -0 $folio 2>/dev/null || fail "Folio did not minimize"; done
add "$T/there/portfolio.json" while-minimized
wait $folio || fail "a step failed while Folio was minimized"
grep -q '"window":{.*"minimized":true' "$T/out" || fail "the window did not stay minimized"
same portfolio.json || fail "the minimized Folio did not fetch the new entry"

print "Following works: first fetch, an entry recorded here, a change while open, the other Folio out of reach, a file written here, and automatic updates with the window visible or minimized."
