"""Starts the debug app with a stand-in lock and a temporary data folder, then runs the real helper against it.
Build first: scripts/build.sh debug"""
import json, os, pathlib, re, shutil, signal, socket, subprocess, sys, tempfile, time, unittest, wave

ROOT = pathlib.Path(__file__).resolve().parents[2]
APP = ROOT / "build/ReadLock.app/Contents/MacOS/ReadLockApp"
HELPER = ROOT / "build/ReadLock.app/Contents/MacOS/readlock"

class App(unittest.TestCase):
    def setUp(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="rl", dir="/tmp")); self.addCleanup(shutil.rmtree, self.home, True)
        self.work = self.home / "work"; self.work.mkdir()
        self.settings(warningSeconds=0.5)
        self.doc = self.work / "x-design.md"; self.doc.write_text("A short design with a handful of words in it.\n")
        self.env = {**os.environ, "READLOCK_HOME": str(self.home), "READLOCK_NOTIFY_LOG": str(self.home / "notified"), "CLAUDE_CODE_ENTRYPOINT": "cli",
                    "READLOCK_FAKE_AWAY": "0"}     # the countdown mustn't depend on whether this Mac's screen is locked right now
        self.apps = []

    def tearDown(self):
        for p in self.apps:
            if p.poll() is None: p.kill()
            p.wait()

    def settings(self, **values):
        (self.home / "settings.json").write_text(json.dumps({"excludedFolders": [], "excludedPrefixes": [], **values}))

    def start_app(self, verdict="approved", seconds=1, args=None):
        """The app answering every lock with `verdict` after `seconds`, or with `args` instead (the real lock for [])."""
        args = ["--auto", verdict, str(seconds)] if args is None else args
        p = subprocess.Popen([str(APP), *args], env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.apps.append(p)
        end = time.monotonic() + 10
        while time.monotonic() < end:
            try:
                with socket.socket(socket.AF_UNIX) as s: s.connect(str(self.home / "readlock.sock")); return p
            except OSError: time.sleep(0.05)
        self.fail("the app never opened its socket")

    def event(self, name, **fields):
        return json.dumps({"session_id": "s1", "hook_event_name": name, "cwd": str(self.work), **fields})

    def note(self):
        subprocess.run([str(HELPER), "hook"], input=self.event("PostToolUse", tool_name="Write", tool_input={"file_path": str(self.doc)}),
                       env=self.env, text=True, check=True)

    def stop(self):
        start = time.monotonic()
        r = subprocess.run([str(HELPER), "hook"], input=self.event("Stop"), capture_output=True, text=True, env=self.env, timeout=60)
        return r, time.monotonic() - start

    def stop_in_background(self):
        p = subprocess.Popen([str(HELPER), "hook"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=self.env)
        p.stdin.write(self.event("Stop")); p.stdin.close()
        self.addCleanup(lambda: (p.poll() is None and p.kill(), p.wait(), p.stdout.close()))
        return p

    def log(self):
        f = self.home / "app.log"
        return f.read_text() if f.exists() else ""

    def wait_for_log(self, text, limit=10):
        end = time.monotonic() + limit
        while text not in self.log():
            self.assertLess(time.monotonic(), end, f"no '{text}' in the app's log:\n{self.log()}"); time.sleep(0.05)

    def history(self):
        return json.loads((self.home / "history.json").read_text())

    def test_an_unreviewed_document_is_held_until_the_lock_finishes(self):
        self.start_app("approved", 1); self.note()
        r, took = self.stop()
        self.assertEqual(json.loads(r.stdout)["decision"], "block")
        self.assertGreater(took, 1.4)
        self.assertEqual(self.history()[str(self.doc)]["outcome"], "approved")

    def test_closing_gives_no_verdict_and_counts_as_reviewed(self):
        self.start_app("none", 0.5); self.note()
        r, _ = self.stop()
        self.assertEqual((r.returncode, r.stdout), (0, ""))
        self.assertEqual(self.history()[str(self.doc)]["outcome"], "closed")

    def test_a_reviewed_document_passes_at_once(self):
        self.start_app("approved", 1); self.note(); self.stop()
        self.note()
        r, took = self.stop()
        self.assertEqual(r.stdout, ""); self.assertLess(took, 1)

    def test_a_small_change_only_notifies(self):
        self.start_app("approved", 1); self.note(); self.stop()
        self.doc.write_text(self.doc.read_text() + "\nOne more line.\n"); self.note()
        r, took = self.stop()
        self.assertEqual(r.stdout, ""); self.assertLess(took, 1)
        self.assertIn("x-design.md changed by 3 words", (self.home / "notified").read_text())

    def test_a_document_deleted_during_the_warning_is_not_locked(self):
        self.settings(warningSeconds=2); self.start_app("approved", 1); self.note()
        p = self.stop_in_background()
        self.wait_for_log("warn"); self.doc.unlink()
        self.assertEqual(p.stdout.read(), ""); p.wait(timeout=10)
        self.assertEqual(p.returncode, 0)
        self.assertNotIn("lock x-design.md", self.log())

    def test_killing_the_app_while_the_helper_waits_lets_claude_carry_on(self):
        app = self.start_app("approved", 30); self.note()
        p = self.stop_in_background()
        self.wait_for_log("lock x-design.md")
        app.kill(); start = time.monotonic()
        self.assertEqual(p.stdout.read(), ""); p.wait(timeout=5)
        self.assertEqual(p.returncode, 0); self.assertLess(time.monotonic() - start, 1)

    def test_a_lock_cut_short_by_a_restart_counts_as_skipped(self):
        app = self.start_app("approved", 30); self.note()
        p = self.stop_in_background()
        self.wait_for_log("lock x-design.md")
        app.send_signal(signal.SIGKILL); app.wait(); p.wait(timeout=5)
        self.start_app("approved", 1)
        self.wait_for_log("skipped x-design.md")
        self.assertEqual(self.history()[str(self.doc)]["outcome"], "skipped")
        self.note()
        r, took = self.stop()
        self.assertEqual(r.stdout, ""); self.assertLess(took, 1)

    def test_no_watchdog_means_no_lock(self):
        self.env["READLOCK_WATCHDOG"] = "/nonexistent/readlock-watchdog"
        self.start_app(args=[])
        time.sleep(0.3); self.note()
        r, took = self.stop()
        self.assertEqual(r.stdout, ""); self.assertLess(took, 5)
        self.assertIn("no watchdog", self.log())
        self.assertIn("didn't lock", (self.home / "notified").read_text())
        self.assertFalse((self.home / "history.json").exists())     # never shown, so not reviewed

    def test_a_bad_auto_setting_never_becomes_a_real_lock(self):
        p = subprocess.Popen([str(APP), "--auto", "closed", "1"], env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); self.apps.append(p)
        self.assertEqual(p.wait(timeout=5), 64)

    def test_sigterm_quits_cleanly(self):
        p = self.start_app("approved", 30)
        p.send_signal(signal.SIGTERM)
        self.assertEqual(p.wait(timeout=5), 0)
        self.assertFalse((self.home / "readlock.sock").exists())

    def test_the_app_outlives_its_watchdog(self):
        # A lock's watchdog must stop with the lock, not kill the app 10 seconds later.
        r = subprocess.run([str(APP), "--check-watchdog"], env=self.env, capture_output=True, text=True, timeout=40)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("alive", r.stdout)
        self.assertIn("watchdog gone", r.stdout)

    def boot(self):
        return int(re.search(r"sec = (\d+)", subprocess.run(["sysctl", "-n", "kern.boottime"], capture_output=True, text=True).stdout).group(1))

    def restart_marker(self, boot, seconds_ago=0):
        # Swift's Date counts from 2001, 978307200 seconds after 1970.
        (self.home / "restarting.json").write_text(json.dumps({"boot": boot, "at": time.time() - 978307200 - seconds_ago}))

    def leftover_lock(self, boot, seconds_ago):
        (self.home / "locked.json").write_text(json.dumps([{"path": str(self.doc), "text": self.doc.read_text()}]))
        self.restart_marker(boot, seconds_ago)

    def test_a_cancelled_restart_locks_again(self):
        self.leftover_lock(self.boot(), 59)
        self.start_app("approved", 1)
        self.wait_for_log("finished approved", 15)
        self.assertIn("locking again", self.log())
        self.assertNotIn("skipped", self.log())

    def test_a_restart_that_happened_counts_as_skipped(self):
        self.leftover_lock(self.boot() - 1000, 90)
        self.start_app()
        self.wait_for_log("skipped x-design.md", 5)
        self.assertNotIn("locking again", self.log())

    def test_quitting_for_a_restart_asks_launchd_to_start_it_again(self):
        p = self.start_app("approved", 30)
        self.restart_marker(self.boot())
        p.send_signal(signal.SIGTERM)
        self.assertEqual(p.wait(timeout=5), 75)

    def busy(self):
        return subprocess.run([str(APP), "--busy"], env=self.env, capture_output=True, text=True, timeout=10).stdout.strip()

    def test_playing_sound_isnt_a_call(self):
        if self.busy() != "none": self.skipTest("a microphone or camera is already in use")
        silence = self.home / "silence.wav"
        with wave.open(str(silence), "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(b"\0\0" * 8000 * 6)
        player = subprocess.Popen(["afplay", str(silence)])
        try:
            time.sleep(1.5)
            self.assertEqual(self.busy(), "none")
        finally:
            player.kill(); player.wait()

    def session_log(self, folder, session, doc):
        def line(kind, message): return json.dumps({"type": kind, "sessionId": session, "entrypoint": "cli", "isSidechain": False, "message": message})
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{session}.jsonl").write_text("\n".join([
            line("user", {"role": "user", "content": "write the design"}),
            line("assistant", {"role": "assistant", "stop_reason": "tool_use", "content": [{"type": "tool_use", "id": "t1", "name": "Write", "input": {"file_path": str(doc), "content": "x"}}]}),
            line("user", {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t1", "content": "ok"}]}),
            line("assistant", {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "Done."}]}),
        ]) + "\n")

    def test_warns_once_about_a_session_whose_hooks_never_arrived(self):
        projects = self.home / "projects"
        self.session_log(projects / "-work", "lost", self.doc)
        self.session_log(projects / "-work", "fine", self.doc)
        (self.home / "sessions").mkdir(); (self.home / "sessions" / "fine").touch()
        self.env.update(READLOCK_CLAUDE_PROJECTS=str(projects), READLOCK_MISSED_SECONDS="0.3")
        self.start_app()
        time.sleep(2)
        told = (self.home / "notified").read_text() if (self.home / "notified").exists() else ""
        self.assertEqual(told.count("x-design.md"), 1, told)
        self.assertIn("didn't hear from Claude Code", told)

    def check_page(self, seconds, *docs):
        r = subprocess.run([str(APP), "--check-page", str(seconds), *map(str, docs)], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_the_reading_screen_in_webkit(self):
        design = ROOT / "docs/superpowers/specs/2026-12-20-readlock-design.md"
        count = len(json.loads(subprocess.run([str(HELPER), "passages", str(design)], capture_output=True, text=True).stdout))
        c = self.check_page(2, design)
        self.assertEqual(c["before"]["passages"], count)
        self.assertEqual(c["before"]["update"], "function")
        self.assertTrue(c["before"]["closeOff"])
        self.assertFalse(c["before"]["approve"])          # over 300 words
        self.assertEqual(c["early"], [])                   # the page can't end the lock before time is up
        self.assertEqual(c["urlAfterNavigating"], "about:blank")
        self.assertFalse(c["after"]["closeOff"])
        self.assertEqual(c["after"]["heading"], "You can go")
        self.assertEqual(c["verdicts"], ["none"])
        # WebKit's page process crashed and came back: the page is whole again
        self.assertEqual(c["afterCrash"]["passages"], count)
        self.assertEqual(c["afterCrash"]["update"], "function")

    def test_a_lock_that_starts_while_you_are_away_waits_for_you(self):
        self.env["READLOCK_FAKE_AWAY"] = "1"
        c = self.check_page(1, self.doc)
        self.assertEqual(c["before"]["paused"], "Paused while the screen is locked.")
        self.assertTrue(c["after"]["closeOff"])
        self.assertEqual(c["verdicts"], [])

    def test_short_documents_can_be_approved(self):
        short = self.home / "short-plan.md"
        short.write_text("# Short\n\nOnly a few words here.\n")
        c = self.check_page(1, short)
        self.assertTrue(c["before"]["approve"])
        self.assertEqual(c["verdicts"], ["approved"])

    def test_only_one_copy_runs(self):
        self.start_app()
        second = subprocess.run([str(APP), "--auto", "none", "1"], env=self.env, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(second.returncode, 0)
        self.assertIn("already running", second.stderr)

if __name__ == "__main__":
    unittest.main()
