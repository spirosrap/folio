"""Exercise the actual bell and Clear button on a pair of disposable Folio folders.

    python3 Tests/inbox.py dist/Folio.app
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


app = Path(sys.argv[1]).resolve() / "Contents/MacOS/Folio"
ready = {"until": "typeof S !== 'undefined' && S && S.inbox", "for": 60}
refresh = {"js": "setState(await api('/api/state')); return true"}
check = {"js": "return {ids: S.inbox.events.map(e => e.id), badge: $('bellN').textContent}"}


def run(*steps):
    plan = root / "steps.json"
    plan.write_text(json.dumps([ready, *steps]))
    env = dict(os.environ, FOLIO_DATA=str(here / "portfolio.json"), FOLIO_FOLLOW=str(there),
               FOLIO_FOLLOW_EVERY="5", FOLIO_PORT="8797", FOLIO_HOST="127.0.0.1")
    out = subprocess.check_output([app, "--drive", plan, "--out", root], text=True, env=env, timeout=100)
    return [s["value"] for s in map(json.loads, out.splitlines()) if "value" in s and isinstance(s["value"], dict)]


def add(event_id, timestamp):
    box["events"].append({"id": event_id, "t": timestamp, "kind": "summary", "title": event_id, "body": ""})
    box["marks"]["summary:" + event_id] = timestamp
    (there / "inbox.json").write_text(json.dumps(box))


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    here, there = root / "here", root / "there"
    here.mkdir()
    there.mkdir()
    (there / "portfolio.json").write_text('{"transactions":[]}')
    box = {"events": [], "seen": 0, "marks": {}, "settings": {"summary": False, "rhythm": False}}
    add("old", int(time.time()) - 60)
    states = run(check, {"js": "await toggleInbox(true); return true"}, {"fetch": True}, refresh, check,
                 {"js": "await $('inClear').onclick(); return true"}, check, {"fetch": True}, refresh, check,
                 {"wait": 9}, refresh, check)
    empty = {"ids": [], "badge": ""}
    assert states == [{"ids": ["old"], "badge": "1"}, {"ids": ["old"], "badge": ""}, empty, empty, empty], states
    assert (here / ".following/.from").stat().st_mtime > (here / "inbox.json").stat().st_mtime

    # A new item should arrive exactly once, even though the source still has the cleared one.
    add("new", int(time.time()))
    new = {"ids": ["new"], "badge": "1"}
    states = run(check, {"fetch": True}, refresh, check)
    assert states == [new, new], states

    # Both servers can notice the same thing with different ids. A remote clear removes its own
    # notices, but a locally generated notice should survive without acquiring a duplicate.
    local = json.loads((here / "inbox.json").read_text())
    local["settings"]["movePct"] = 7
    local["settings"]["desktop"] = True
    now = int(time.time())
    local["events"].append(dict(box["events"][-1], id="local", title="both", t=now))
    local["marks"]["summary:both"] = now
    (here / "inbox.json").write_text(json.dumps(local))
    box["events"].clear()
    add("both", now)
    states = run(check)
    assert states == [{"ids": ["local"], "badge": "1"}], states
    settings = json.loads((here / "inbox.json").read_text())["settings"]
    assert settings["movePct"] == 7 and settings["desktop"] is True
    assert json.loads((there / "inbox.json").read_text()) == box
    print("Read and cleared notices stay that way across fetches and relaunch. New notices still arrive.")
