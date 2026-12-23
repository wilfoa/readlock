"""Runs `readlock hook` as Claude Code would, against fake_app.py. Needs `swift build` first."""
import json, os, pathlib, shutil, socket, statistics, subprocess, sys, tempfile, time, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELPER = os.environ.get("READLOCK_HELPER", str(ROOT / ".build/debug/readlock"))
FAKE = pathlib.Path(__file__).parent / "fake_app.py"

class Hook(unittest.TestCase):
    def setUp(self):
        # Short, because a Unix socket path must stay under 104 bytes.
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="rl", dir="/tmp")); self.addCleanup(shutil.rmtree, self.home, True)
        self.work = self.home / "work"; self.work.mkdir()
        (self.home / "settings.json").write_text(json.dumps({"excludedFolders": [], "excludedPrefixes": []}))
        self.doc = self.work / "x-design.md"; self.doc.write_text("draft")
        self.env = {**os.environ, "READLOCK_HOME": str(self.home), "READLOCK_NOTIFY_LOG": str(self.home / "notified"), "CLAUDE_CODE_ENTRYPOINT": "cli"}
        self.apps = []

    def tearDown(self):
        for app in self.apps:
            app.kill(); app.wait(); app.stdout.close()

    def hook(self, event, **fields):
        body = {"session_id": "s1", "hook_event_name": event, "cwd": str(self.work), **fields}
        start = time.monotonic()
        r = subprocess.run([HELPER, "hook"], input=json.dumps(body), capture_output=True, text=True, env=self.env, timeout=60)
        return r, time.monotonic() - start

    def note(self, path=None):
        return self.hook("PostToolUse", tool_name="Write", tool_input={"file_path": str(path or self.doc), "content": "x"})

    def app(self, verdict, delay=0):
        p = subprocess.Popen([sys.executable, str(FAKE), str(self.home / "readlock.sock"), verdict, str(delay), str(self.home / "requests")],
                             stdout=subprocess.PIPE, text=True)
        self.apps.append(p); self.assertEqual(p.stdout.readline().strip(), "ready")
        return p

    def requests(self):
        f = self.home / "requests"
        return [json.loads(l) for l in f.read_text().splitlines()] if f.exists() else []

    def notified(self):
        f = self.home / "notified"
        return f.read_text().splitlines() if f.exists() else []

    def test_every_hook_marks_its_session_as_seen(self):
        self.hook("PostToolUse", tool_name="Write", tool_input={"file_path": str(self.work / "notes.txt"), "content": "x"})
        self.assertTrue((self.home / "sessions" / "s1").exists())

    def test_notes_a_written_spec(self):
        self.note()
        other = self.work / "notes.md"; other.write_text("x"); self.note(other)
        self.app("none"); self.hook("Stop")
        self.assertEqual(self.requests()[0]["documents"], [str(self.doc)])

    def test_notes_any_markdown_in_a_folder_you_added(self):
        (self.home / "settings.json").write_text(json.dumps({"extraFolders": ["work/decisions"]}))
        doc = self.work / "decisions" / "login.md"; doc.parent.mkdir(); doc.write_text("x")
        self.note(doc)
        self.app("none"); self.hook("Stop")
        self.assertEqual([r["documents"] for r in self.requests()], [[str(doc)]])

    def test_notes_a_spec_a_shell_command_just_wrote(self):
        old = self.work / "old-plan.md"; old.write_text("x"); os.utime(old, (time.time() - 60, time.time() - 60))
        self.hook("PostToolUse", tool_name="Bash", tool_input={"command": "echo x > x-design.md; cat old-plan.md"}, duration_ms=300)
        self.app("none"); self.hook("Stop")
        self.assertEqual(self.requests()[0]["documents"], [str(self.doc)])

    def test_approved_makes_claude_continue(self):
        self.note(); self.app("approved")
        r, _ = self.hook("Stop")
        out = json.loads(r.stdout)
        self.assertEqual(out["decision"], "block")
        self.assertIn(f"reviewed {self.doc} in ReadLock and approved", out["reason"])
        self.assertEqual(self.requests()[0]["event"], "Stop")

    def test_an_answered_document_is_not_asked_again(self):
        self.note(); self.app("approved"); self.hook("Stop")
        r, _ = self.hook("Stop")
        self.assertEqual((r.stdout, len(self.requests())), ("", 1))

    def test_no_verdict_prints_nothing(self):
        self.note(); self.app("none")
        r, _ = self.hook("Stop")
        self.assertEqual((r.returncode, r.stdout), (0, ""))

    def test_a_question_gets_context(self):
        self.note(); self.app("approved")
        r, _ = self.hook("PreToolUse", tool_name="AskUserQuestion", tool_input={"questions": []})
        self.assertIn("additionalContext", json.loads(r.stdout)["hookSpecificOutput"])

    def test_claude_dash_p_never_asks(self):
        self.note(); self.app("approved"); self.env["CLAUDE_CODE_ENTRYPOINT"] = "sdk-cli"
        r, _ = self.hook("Stop")
        self.assertEqual((r.stdout, self.requests()), ("", []))

    def test_no_app_carries_on_quickly_and_warns_once_an_hour(self):
        self.note()
        r, took = self.hook("Stop")
        self.assertEqual((r.returncode, r.stdout), (0, ""))
        self.assertLess(took, 1)
        self.hook("Stop")
        self.assertEqual(len(self.notified()), 1)
        self.assertIn("x-design.md", self.notified()[0])

    def test_a_socket_nobody_answers_carries_on(self):
        s = socket.socket(socket.AF_UNIX); s.bind(str(self.home / "readlock.sock")); s.close()
        self.note()
        r, took = self.hook("Stop")
        self.assertEqual((r.returncode, r.stdout), (0, "")); self.assertLess(took, 1)

    def test_the_app_going_away_mid_wait_carries_on(self):
        self.note(); app = self.app("none", delay=30)
        start = time.monotonic()
        p = subprocess.Popen([HELPER, "hook"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=self.env)
        p.stdin.write(json.dumps({"session_id": "s1", "hook_event_name": "Stop", "cwd": str(self.work)})); p.stdin.close()
        while not self.requests():
            self.assertLess(time.monotonic() - start, 5, "the helper never asked the app"); time.sleep(0.05)
        app.kill(); out = p.stdout.read(); p.wait(timeout=5); p.stdout.close()
        self.assertEqual((p.returncode, out), (0, ""))
        self.assertLess(time.monotonic() - start, 10)

    def test_a_deleted_document_isnt_asked(self):
        self.note(); self.doc.unlink(); self.app("approved")
        r, _ = self.hook("Stop")
        self.assertEqual((r.stdout, self.requests()), ("", []))

    def test_noting_is_fast(self):
        times = [self.note()[1] for _ in range(20)]
        self.assertLess(statistics.median(times), 0.05, times)

    def test_bad_input_carries_on(self):
        r = subprocess.run([HELPER, "hook"], input="{not json", capture_output=True, text=True, env=self.env)
        self.assertEqual((r.returncode, r.stdout), (0, ""))

if __name__ == "__main__":
    unittest.main()
