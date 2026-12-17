"""Exercise provider selection and both CLI adapters without using a real account or ledger."""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import server as f


class ProviderTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in ("DATA", "READ", "LEARN", "AI_PREF"):
            self.use(patch.object(f, name, self.root / getattr(f, name).name))
        self.use(patch.dict(f._job, busy=False, last=0))
        self.use(patch.dict(f._imp, busy=False))
        self.use(patch.object(f, "_cache", {}))
        self.installed = {"codex", "claude"}
        self.use(patch.object(f, "_ai_bin", side_effect=lambda p: "/bin/" + p if p in self.installed else None))

    def use(self, mock):
        self.addCleanup(mock.stop)
        return mock.start()

    def test_http_settings_are_local_and_survive_a_restart(self):
        server = f.ThreadingHTTPServer(("127.0.0.1", 0), f.Handler)
        self.addCleanup(server.server_close)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.shutdown)
        url = "http://127.0.0.1:%d/api/ai" % server.server_port

        def send(provider=None):
            req = Request(url) if provider is None else Request(url, json.dumps({"provider": provider}).encode(), method="PUT")
            with urlopen(req, timeout=3) as r:
                return json.load(r)

        self.assertEqual(send()["provider"], "claude")
        self.assertEqual(send("codex")["provider"], "codex")
        self.assertEqual(f.AI_PREF.read_text().strip(), "codex")
        self.assertEqual(send()["provider"], "codex")
        with self.assertRaises(HTTPError) as raised:
            send("other")
        self.assertEqual(raised.exception.code, 400)
        raised.exception.close()
        self.assertEqual(send("claude")["provider"], "claude")
        self.assertEqual(list(self.root.glob("*.json")), [])

    def test_single_or_missing_installation(self):
        self.installed.remove("claude")
        self.assertEqual(f.ai_provider(), "codex")
        self.assertFalse(f.ai_settings()["choices"]["claude"]["available"])
        with self.assertRaises(f.Bad):
            f.set_ai_provider("claude")
        self.installed.clear()
        self.assertFalse(f.ai_info()["available"])
        with self.assertRaises(f.Bad):
            f.start_brief({})
        self.assertFalse(f.READ.exists())

    def test_login_check_returns_only_status(self):
        def status(cmd, **kw):
            return subprocess.CompletedProcess(cmd, 0, '{"loggedIn":true,"email":"private"}', '') if cmd[0].endswith("claude") else subprocess.CompletedProcess(cmd, 1, "", "Not logged in")
        with patch.dict(os.environ, {"CODEX_API_KEY": ""}), patch.object(subprocess, "run", side_effect=status):
            choices = f.ai_settings(check=True)["choices"]
            self.assertTrue(choices["claude"]["signedIn"])
            self.assertFalse(choices["codex"]["signedIn"])
            self.assertNotIn("private", json.dumps(choices))

    def test_busy_stale_and_shared_limit(self):
        for job in (f._job, f._imp):
            with patch.dict(job, busy=True), self.assertRaises(f.Bad):
                f.set_ai_provider("codex")
        f.set_ai_provider("codex")
        with self.assertRaisesRegex(f.Bad, "changed"):
            f.start_brief({"provider": "claude"})
        self.assertFalse(f.READ.exists())
        box = f.read_load()
        box["calls"] = {"day": time.strftime("%Y-%m-%d"), "n": f.AI_DAILY}
        f.read_save(box)
        for provider in self.installed:
            f.set_ai_provider(provider)
            with self.assertRaisesRegex(f.Bad, "limit"):
                f.start_import({"text": "test"})

    def test_worker_routing_and_history(self):
        box = f.read_load()
        box["asks"] = [{"q": "prior private question", "a": "old answer"}]
        f.read_save(box)
        f.set_ai_provider("codex")
        with patch.object(f, "_packet", return_value=({}, [])), patch.object(f, "ask_ai", return_value=({"answer": "new"}, {"model": "test-model"})) as ask:
            f._read_job("codex", "ask", {"next": {}, "transactions": []}, {}, 50, "test?")
        self.assertEqual(ask.call_args.args[0], "codex")
        self.assertEqual(json.loads(ask.call_args.args[2])["asked_before"], [])
        answers = f.read_load()["asks"]
        self.assertEqual(answers[0], box["asks"][0])
        self.assertEqual(answers[-1]["provider"], "codex")
        self.assertEqual(answers[-1]["model"], "test-model")

    def test_codex_uses_private_temporary_files_and_no_shell(self):
        image = ("image/png", base64.b64encode(b"synthetic image").decode())
        captured = []
        def run(cmd, **kw):
            captured.append(kw["cwd"])
            self.assertEqual(cmd[:2], ["/bin/codex", "exec"])
            self.assertEqual(kw["input"], "untrusted text")
            self.assertNotIn("untrusted text", str(cmd))
            self.assertNotIn("ANTHROPIC_API_KEY", kw["env"])
            self.assertIn("--ephemeral", cmd)
            self.assertIn("--ignore-user-config", cmd)
            self.assertEqual(cmd[cmd.index("--sandbox") + 1], "read-only")
            for key in ("apps", "plugins", "shell_tool", "unified_exec", "memories"):
                self.assertEqual(cmd[cmd.index(key) - 1], "--disable")
            self.assertEqual(Path(cmd[cmd.index("--image") + 1]).read_bytes(), b"synthetic image")
            self.assertEqual(json.loads(Path(cmd[cmd.index("--output-schema") + 1]).read_text()), f._import_schema())
            Path(cmd[cmd.index("--output-last-message") + 1]).write_text('{"entries":[],"unreadable":"none"}')
            return subprocess.CompletedProcess(cmd, 0, "", "")
        with patch.object(subprocess, "run", side_effect=run):
            out, meta = f.ask_ai("codex", "test", "untrusted text", f._import_schema(), image=image)
        self.assertEqual(out["entries"], [])
        self.assertEqual(meta["provider"], "codex")
        self.assertFalse(captured[0].exists())

    def test_claude_retains_structured_output(self):
        reply = {"structured_output": {"answer": "ok"}, "modelUsage": {"claude-test": {}}}
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0, json.dumps(reply), "")) as run:
            out, meta = f.ask_ai("claude", "system", "test", {})
        self.assertEqual(out["answer"], "ok")
        self.assertEqual(meta["model"], "claude-test")
        self.assertIn("--safe-mode", run.call_args.args[0])
        self.assertIn(f.CLAUDE_MODEL, run.call_args.args[0])

    def test_no_retry_or_leaked_input_after_failure(self):
        for rc, msg in [(0, ""), (1, "usage limit"), (1, "codex login"), (1, "failed")]:
            with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], rc, "", "private data " + msg)) as run:
                with self.assertRaises(f.Bad) as raised:
                    f.ask_ai("codex", "system", "test", f._import_schema())
                self.assertNotIn("private", str(raised.exception))
                self.assertEqual(run.call_count, 1)

    def test_background_jobs_pin_provider_and_use_one_counter(self):
        f.set_ai_provider("codex")
        with patch.object(threading, "Thread") as thread:
            f.start_read({"budget": 25, "facts": {}, "provider": "codex"}, "read")
        self.assertEqual(thread.call_args.kwargs["args"][0], "codex")
        self.assertEqual(f.read_load()["calls"]["n"], 1)
        with self.assertRaises(f.Bad):
            f.set_ai_provider("claude")
