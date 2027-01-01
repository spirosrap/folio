"""Pairing other devices: who counts as this computer, the one-time code, the device's secret, look only, removal.
Runs a real server on a free port with a temporary data folder; no network needed."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen

import server as f


class HereTests(unittest.TestCase):
    def test_this_computer(self):
        here = f.on_this_computer
        self.assertTrue(here("127.0.0.1", "127.0.0.1", {"Host": "localhost:8791"}))
        self.assertTrue(here("127.0.0.1", "127.0.0.1", {"Host": "127.0.0.1:8791"}))
        self.assertTrue(here("::ffff:127.0.0.1", "::ffff:127.0.0.1", {"Host": "[::1]:8791"}))
        with patch.object(f, "_tailnet_name", lambda: "box.example.ts.net"):
            self.assertTrue(here("100.64.1.2", "100.64.1.2", {"Host": "box.example.ts.net:8791"}))  # its own address, by its own name
        self.assertTrue(here("10.0.0.5", "10.0.0.5", {"Host": "10.0.0.5:8791"}))

    def test_other_devices(self):
        here = f.on_this_computer
        self.assertFalse(here("10.0.0.9", "10.0.0.5", {"Host": "10.0.0.5:8791"}))
        self.assertFalse(here("100.64.1.3", "100.64.1.2", {"Host": "box.example.ts.net:8791"}))
        self.assertFalse(here("127.0.0.1", "127.0.0.1", {"Host": "localhost", "X-Forwarded-For": "8.8.8.8"}))  # a proxy on this computer
        self.assertFalse(here("127.0.0.1", "127.0.0.1", {"Host": "localhost", "Tailscale-User-Login": "someone"}))
        self.assertFalse(here("127.0.0.1", "127.0.0.1", {"Host": "attacker.example:8791"}))  # a name pointed here by a web page
        self.assertFalse(here("not an address", "127.0.0.1", {"Host": "localhost"}))
        self.assertFalse(here("127.0.0.1", "127.0.0.1", {"Host": "printer.local"}))  # another machine's name on the network
        with patch.object(f, "_tailnet_name", lambda: "box.example.ts.net"), patch.object(f.socket, "gethostname", lambda: "box"):
            self.assertTrue(here("127.0.0.1", "127.0.0.1", {"Host": "box.local:8791"}))
            self.assertTrue(here("127.0.0.1", "127.0.0.1", {"Host": "box.other.ts.net"}))
            self.assertFalse(here("127.0.0.1", "127.0.0.1", {"Host": "evil.example.ts.net"}))


class PairingTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.remote = False
        for p in (patch.object(f, "DATA", root / "portfolio.json"), patch.object(f, "DEVICES", root / "devices.json"), patch.object(f, "INBOX", root / "inbox.json"),
                  patch.object(f, "HOST", "0.0.0.0"), patch.object(f, "addresses", lambda: {"list": [{"where": "network", "host": "192.0.2.7"}], "blocked": False}),
                  patch.object(f, "on_this_computer", lambda *a: not self.remote), patch.dict(f._code, code=None, until=0, tries=0)):
            p.start()
            self.addCleanup(p.stop)
        srv = f.ThreadingHTTPServer(("127.0.0.1", 0), f.Handler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        self.base = "http://127.0.0.1:%d" % srv.server_port

    def call(self, method, path, body=None, remote=None, headers=None):
        """(status, parsed answer or text, response headers)"""
        self.remote = self.remote if remote is None else remote
        data = json.dumps(body).encode() if body is not None else None
        req = Request(self.base + path, data=data, method=method, headers={"Content-Type": "application/json", **(headers or {})})
        try:
            with urlopen(req, timeout=10) as r:
                status, raw, hdrs = r.status, r.read(), r.headers
        except HTTPError as e:
            status, raw, hdrs = e.code, e.read(), e.headers
            e.close()
        try:
            return status, json.loads(raw), hdrs
        except ValueError:
            return status, raw.decode(), hdrs

    def pair(self, name="Test phone"):
        code = self.call("POST", "/api/devices/code", {}, remote=False)[1]["code"]["code"]
        status, out, hdrs = self.call("POST", "/api/pair", {"code": code, "name": name}, remote=True)
        self.assertEqual(status, 200, out)
        cookie = hdrs["Set-Cookie"]
        self.assertIn("HttpOnly", cookie)
        self.assertTrue(cookie.startswith(out["cookie"] + "="))
        return {"Cookie": cookie.split(";")[0]}, out["token"]

    def test_unpaired_devices_get_the_pairing_page_and_nothing_else(self):
        status, page, _ = self.call("GET", "/", remote=True)
        self.assertEqual(status, 200)
        self.assertIn("Pair this device", page)
        status, out, _ = self.call("GET", "/api/devices", remote=True)
        self.assertEqual((status, out.get("pair")), (401, True))
        self.assertEqual(self.call("GET", "/api/export.json", remote=True)[0], 401)
        self.assertEqual(self.call("GET", "/icon.svg", remote=True)[0], 200)
        self.assertEqual(self.call("POST", "/api/pair", {"code": "000000"}, remote=True)[0], 400)  # no code is out

    def test_this_computer_needs_nothing(self):
        status, out, _ = self.call("GET", "/api/devices", remote=False)
        self.assertEqual(status, 200)
        self.assertEqual(out["me"], {"here": True})
        self.assertTrue(out["open"])
        self.assertEqual(out["devices"], [])

    def test_pairing_with_the_code(self):
        auth, token = self.pair("Pixel")
        status, out, _ = self.call("GET", "/api/devices", remote=True, headers=auth)
        self.assertEqual(status, 200)
        self.assertEqual(out["me"]["name"], "Pixel")
        self.assertNotIn("devices", out)  # another device sees itself only
        status, page, _ = self.call("GET", "/", remote=True, headers=auth)
        self.assertNotIn("Pair this device", page)
        self.assertEqual(self.call("GET", "/api/devices", remote=True, headers={"Authorization": "Bearer " + token})[0], 200)
        # only a hash of the secret is kept, readable by the owner only
        saved = f.DEVICES.read_text()
        self.assertNotIn(token, saved)
        self.assertEqual(json.loads(saved)["devices"][0]["hash"], f._hash(token))
        self.assertEqual(os.stat(f.DEVICES).st_mode & 0o777, 0o600)
        # the code worked once
        self.assertIsNone(self.call("GET", "/api/devices", remote=False)[1]["code"])

    def test_wrong_codes_use_the_code_up(self):
        code = self.call("POST", "/api/devices/code", {}, remote=False)[1]["code"]["code"]
        wrong = "%06d" % ((int(code) + 1) % 10 ** 6)
        for _ in range(f.PAIR_TRIES):
            self.assertEqual(self.call("POST", "/api/pair", {"code": wrong, "name": "x"}, remote=True)[0], 400)
        status, out, _ = self.call("POST", "/api/pair", {"code": code, "name": "x"}, remote=True)
        self.assertEqual(status, 400)
        self.assertIn("no pairing code", out["error"])

    def test_a_device_cannot_pair_others_or_see_them(self):
        auth, _ = self.pair()
        self.assertEqual(self.call("POST", "/api/devices/code", {}, remote=True, headers=auth)[0], 403)
        did = self.call("GET", "/api/devices", remote=False)[1]["devices"][0]["id"]
        self.assertEqual(self.call("DELETE", "/api/devices/" + did, remote=True, headers=auth)[0], 403)

    def test_look_only(self):
        auth, _ = self.pair()
        did = self.call("GET", "/api/devices", remote=False)[1]["devices"][0]["id"]
        self.assertEqual(self.call("PUT", "/api/tx/nope", {}, remote=True, headers=auth)[0], 400)  # let through, then refused as unknown
        self.assertTrue(self.call("PUT", "/api/devices/" + did, {"look": True}, remote=False)[1]["devices"][0]["look"])
        status, out, _ = self.call("PUT", "/api/tx/nope", {}, remote=True, headers=auth)
        self.assertEqual(status, 403)
        self.assertIn("only look", out["error"])
        self.assertEqual(self.call("GET", "/api/devices", remote=True, headers=auth)[0], 200)
        self.assertEqual(self.call("DELETE", "/api/devices/me", remote=True, headers=auth)[0], 200)  # it may still unpair itself
        self.assertEqual(self.call("GET", "/api/devices", remote=True, headers=auth)[0], 401)

    def test_removed_devices_are_out(self):
        auth, _ = self.pair()
        did = self.call("GET", "/api/devices", remote=False)[1]["devices"][0]["id"]
        self.assertEqual(self.call("DELETE", "/api/devices/" + did, remote=False)[1]["devices"], [])
        self.assertEqual(self.call("GET", "/api/devices", remote=True, headers=auth)[0], 401)
        self.assertEqual(self.call("GET", "/api/devices", remote=True, headers={"Cookie": f.COOKIE + "=made-up"})[0], 401)

    def test_changes_from_other_pages_are_refused(self):
        status, out, _ = self.call("POST", "/api/devices/code", {}, remote=False, headers={"Origin": "http://attacker.example"})
        self.assertEqual(status, 403)
        host = self.base.split("//")[1]
        self.assertEqual(self.call("POST", "/api/devices/code", {}, remote=False, headers={"Origin": "http://" + host})[0], 200)

    def test_a_body_nobody_reads_does_not_spoil_the_next_request(self):
        import http.client
        c = http.client.HTTPConnection(self.base.split("//")[1], timeout=10)
        self.addCleanup(c.close)
        c.request("POST", "/api/devices/code", body=b"{}", headers={"Content-Type": "application/json"})
        self.assertEqual(c.getresponse().read() and 200, 200)
        c.request("GET", "/api/devices")  # the same connection
        r = c.getresponse()
        self.assertEqual(r.status, 200)
        self.assertTrue(json.loads(r.read())["code"])

    def test_the_qr_link_opens_folio_where_it_already_opens(self):
        auth, _ = self.pair()
        for remote, headers in ((False, None), (True, auth)):
            with self.assertRaises(HTTPError) as e:  # the redirect itself, not followed
                self.redirect("/pair?c=123456", remote, headers)
            self.assertEqual(e.exception.code, 302)
            self.assertEqual(e.exception.headers["Location"], "/")
            e.exception.close()

    def redirect(self, path, remote, headers):
        self.remote = remote
        class Stop(HTTPRedirectHandler):
            def redirect_request(self, *a, **k):
                return None
        build_opener(Stop).open(Request(self.base + path, headers=headers or {}), timeout=10)

    def test_a_folio_that_follows_another_pairs_through_it(self):
        sent = []
        def ssh(cmd, data):
            sent.append((cmd, data))
            if "box" not in cmd:
                raise AssertionError(cmd)
            return subprocess.CompletedProcess(cmd, 0, b'{"me": {"here": true}, "open": true, "devices": [], "code": {"code": "123456", "until": 1}}\n200', b"")
        with patch.object(f, "PAIR_VIA", "box:8800"), patch.object(f, "_ssh", ssh):
            status, out, _ = self.call("POST", "/api/devices/code", {"x": 1}, remote=False)
            self.assertEqual((status, out["via"], out["code"]["code"]), (200, "box", "123456"))
            cmd, data = sent[-1]
            self.assertEqual(cmd[:5], ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5"])
            self.assertEqual(cmd[5], "box")
            self.assertIn("-X POST", cmd[6])
            self.assertTrue(cmd[6].endswith("http://127.0.0.1:8800/api/devices/code"))
            self.assertEqual(json.loads(data), {"x": 1})
            self.assertEqual(self.call("GET", "/api/devices/not-an-id", remote=False)[0], 404)  # never sent on
            self.assertEqual(len(sent), 1)
        # a device paired here is still served here
        auth, _ = self.pair()
        with patch.object(f, "PAIR_VIA", "box"), patch.object(f, "_ssh", ssh):
            status, out, _ = self.call("GET", "/api/devices", remote=True, headers=auth)
            self.assertEqual((status, "via" in out), (200, False))
        def down(cmd, data):
            return subprocess.CompletedProcess(cmd, 255, b"", b"ssh: connect to host box: Connection refused")
        with patch.object(f, "PAIR_VIA", "box"), patch.object(f, "_ssh", down):
            status, out, _ = self.call("GET", "/api/devices", remote=False)
            self.assertEqual(status, 400)
            self.assertIn("Could not reach the Folio on box", out["error"])
        with patch.object(f, "PAIR_VIA", "-oProxyCommand=x"):
            self.assertIsNone(f.via())

    def test_the_glance_a_widget_reads(self):
        fake = {"positions": [{"symbol": "AAA", "value": 10.0, "dayPct": 1.0}, {"symbol": "BBB", "value": 30.0, "dayPct": -2.0}],
                "total": 45.0, "dayChange": 1.5, "dayPct": 3.4, "cash": 5.0, "invested": 40.0, "deposited": 50.0, "market": "open", "asOf": 1700000000}
        with patch.object(f, "state", lambda: fake):
            status, out, _ = self.call("GET", "/api/glance", remote=False)
            self.assertEqual(status, 200)
            self.assertEqual([h["symbol"] for h in out["holdings"]], ["BBB", "AAA"])
            self.assertEqual((out["total"], out["pl"], out["version"]), (45.0, -5.0, f.VERSION))
            self.assertIsNone(out["off"])  # an ordinary trading day
        off = {"line": "Closed for New Year's Day", "brief": "Closed", "next": [{"say": "opens", "t": 1700100000}]}
        with patch.object(f, "state", lambda: {**fake, "days": {"markets": [], "off": off}}):
            self.assertEqual(self.call("GET", "/api/glance", remote=False)[1]["off"], off)
            self.assertEqual(self.call("GET", "/api/glance", remote=True)[0], 401)
            auth, token = self.pair()
            self.assertEqual(self.call("GET", "/api/glance", remote=True, headers={"Authorization": "Bearer " + token})[0], 200)

    def test_what_each_device_is_told(self):
        fake = {"positions": [], "total": 0.0, "dayChange": 0.0, "dayPct": 0.0, "cash": 0.0, "invested": 0.0, "deposited": 0.0, "market": "open", "asOf": 1700000000}
        with patch.object(f, "state", lambda: fake):
            pixel, _ = self.pair("Pixel")
            iphone, _ = self.pair("iPhone")
            ids = {d["name"]: d["id"] for d in self.call("GET", "/api/devices", remote=False)[1]["devices"]}
            self.assertTrue(f.emit("alert", "alert:a1:1", "AAA is above $10.00", "Now $10.20.", "AAA", None, quiet=True))
            self.assertTrue(f.emit("learn", "lesson:day1", "Today’s lesson is ready", "On costs.", None, None, go="learn:costs"))
            glance = lambda who, q="": self.call("GET", "/api/glance" + q, remote=True, headers=who)[1]

            first = glance(pixel)  # a first look gets no notes, and the time to ask from next
            self.assertEqual((first["notes"], first["notify"]), ([], "alerts"))
            self.assertGreater(first["now"], 0)
            self.assertEqual([n["kind"] for n in glance(pixel, "?since=0")["notes"]], ["alert"])  # a device paired before 19.0 hears the alerts only
            note = glance(pixel, "?since=0")["notes"][0]
            self.assertEqual((note["title"], note["symbol"], note["key"]), ("AAA is above $10.00", "AAA", "alert:a1:1"))
            self.assertEqual(note["link"], "#/inbox/" + note["id"])

            out = self.call("PUT", "/api/devices/" + ids["iPhone"], {"notify": "all"}, remote=False)[1]  # chosen on the computer
            self.assertEqual({d["name"]: d["notify"] for d in out["devices"]}, {"Pixel": "alerts", "iPhone": "all"})
            self.assertEqual([n["kind"] for n in glance(iphone, "?since=0")["notes"]], ["alert", "learn"])
            later = glance(iphone, "?since=%d" % (note["t"] + 1))["notes"]
            self.assertEqual(later, [])

            status, out, _ = self.call("PUT", "/api/devices/me", {"notify": "off"}, remote=True, headers=pixel)  # chosen on the device itself
            self.assertEqual((status, out["me"]["notify"]), (200, "off"))
            self.assertEqual(glance(pixel, "?since=0")["notes"], [])
            self.assertEqual(self.call("PUT", "/api/devices/me", {"notify": "loud"}, remote=True, headers=pixel)[0], 400)

            self.call("PUT", "/api/devices/" + ids["Pixel"], {"look": True}, remote=False)
            self.assertEqual(self.call("PUT", "/api/devices/me", {"notify": "all"}, remote=True, headers=pixel)[0], 200)  # look only can still choose
            self.assertEqual(self.call("PUT", "/api/devices/me", {"look": False}, remote=True, headers=pixel)[0], 400)  # but not lift look only
            self.assertTrue(next(d for d in self.call("GET", "/api/devices", remote=False)[1]["devices"] if d["name"] == "Pixel")["look"])
            self.assertEqual(self.call("PUT", "/api/devices/" + ids["iPhone"], {"notify": "all"}, remote=True, headers=iphone)[0], 403)  # nor another's

            self.assertEqual(self.call("POST", "/api/inbox", {"seen": True}, remote=False)[0], 200)  # read on the computer
            self.assertGreaterEqual(glance(iphone)["seen"], note["t"])  # so the phones take theirs back
            self.assertEqual(glance(iphone)["now"] >= glance(iphone)["seen"], True)

    def test_a_desktop_notification_carries_its_notes_link(self):
        box = f.inbox_load()
        box["settings"]["desktop"] = True
        f.inbox_save(box)
        with patch.object(f.subprocess, "run") as run:
            nid = f.emit("summary", "s1", "The day closed up 1%", "Best: AAA.")
            self.assertIsNone(f.emit("summary", "s1", "The day closed up 1%"))  # noted once
            self.assertEqual(run.call_count, 1)
            cmd = run.call_args[0][0]
            self.assertEqual(cmd[0], "notify-send")
            self.assertIn("string:x-folio-link:#/inbox/" + nid, cmd)  # the Mac app opens the note from it
            self.assertEqual(cmd[-2:], ["The day closed up 1%", "Best: AAA."])
            f.emit("summary", "s2", "Quiet", quiet=True)
            self.assertEqual(run.call_count, 1)

    def test_closed_to_others(self):
        with patch.object(f, "HOST", "127.0.0.1"):
            out = self.call("GET", "/api/devices", remote=False)[1]
        self.assertFalse(out["open"])
        self.assertEqual(out["addresses"], [])


if __name__ == "__main__":
    unittest.main()
