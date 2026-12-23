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
                    "READLOCK_FAKE_AWAY": "0", "READLOCK_FAKE_CALL": "", "READLOCK_CLAUDE": str(ROOT / "Tests/app/fake_claude.py"), "FAKE_CLAUDE_LOG": str(self.home / "claude-calls")}     # the countdown mustn't depend on whether this Mac's screen is locked right now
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

    def test_a_bad_check_never_becomes_a_real_lock(self):
        for args in (["--check-quiz", "60", "approve"], ["--check-quiz", "soon", "approve", str(self.doc)], ["--check-page", "1"], ["--check-page", "soon", str(self.doc)]):
            self.assertEqual(subprocess.run([str(APP), *args], env=self.env, capture_output=True, timeout=5).returncode, 64, args)

    def test_an_unknown_option_never_starts_the_real_app(self):
        # Release builds don't know the --check options, so there they're unknown too.
        for args in (["--chek-page", "1", str(self.doc)], ["--auto", "none", "1", "--windw"]):
            self.assertEqual(subprocess.run([str(APP), *args], env=self.env, capture_output=True, timeout=5).returncode, 64, args)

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

    def busy(self):
        return subprocess.run([str(APP), "--busy"], env=self.env, capture_output=True, text=True, timeout=10).stdout.strip()

    def test_playing_sound_isnt_a_call(self):
        del self.env["READLOCK_FAKE_CALL"]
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

    def test_a_very_long_document_locks_for_no_more_than_the_days_minutes(self):
        self.doc.write_text("# Long\n\n" + "word " * 93_000 + "\n")
        self.settings(warningSeconds=0.5, dailyMinutes=2); self.start_app(); self.note(); self.stop()
        self.assertIn("lock x-design.md for 120 s", self.log())

    def test_a_very_long_document_locks_for_no_more_than_the_longest_lock(self):
        self.doc.write_text("# Long\n\n" + "word " * 93_000 + "\n")
        self.settings(warningSeconds=0.5); self.start_app(); self.note(); self.stop()
        self.assertIn("lock x-design.md for 1200 s", self.log())
        self.settings(warningSeconds=0.5, maxLockMinutes=3, minutesBetweenLocks=0); b, = self.docs("b")
        b.write_text("# Long\n\n" + "word " * 93_000 + "\n"); self.ask_about("s2", [b])
        self.wait_for_log("lock b-design.md for 180 s")

    def test_the_days_minutes_survive_quitting_and_being_cut_off(self):
        self.settings(warningSeconds=0.5, dailyMinutes=2, minutesBetweenLocks=0); a, b, c = self.docs("a", "b", "c")
        for d in (a, b, c): d.write_text("# Long\n\n" + "word " * 9_000 + "\n")
        app = self.start_app("none", 3); self.wrote("s1", [a]); self.stop(); app.terminate(); app.wait(10)
        app = self.start_app("none", 30); self.ask_about("s2", [b]); self.wait_for_log("lock b-design.md for 117 s")
        time.sleep(7); app.kill(); app.wait()                                               # like holding the power button
        self.start_app("none", 1); self.ask_about("s3", [c]); self.wait_for_log("lock c-design.md for 11")
        self.assertRegex(self.log(), r"lock c-design.md for 11[0-2] s")

    def test_the_lock_says_when_its_shorter_than_the_reading_time(self):
        self.doc.write_text("# Long\n\n" + "word " * 23_000 + "\n")
        self.assertIn("take about 1 hour, 40 minutes at a normal reading pace. This lock is shorter: ReadLock keeps you for at most 60 minutes a day.", self.check_page(1, self.doc)["before"]["why"])
        self.doc.write_text("Three short words.\n")
        self.assertIn("That's how long 3 words take", self.check_page(1, self.doc)["before"]["why"])

    def test_the_reading_screen_in_webkit(self):
        design = ROOT / "docs/superpowers/specs/2026-12-20-readlock-design.md"
        count = len(json.loads(subprocess.run([str(HELPER), "passages", str(design)], capture_output=True, text=True).stdout))
        c = self.check_page(2, design)
        self.assertEqual(c["before"]["passages"], count)
        self.assertEqual(c["before"]["update"], "function")
        self.assertTrue(c["before"]["closeOff"])
        self.assertFalse(c["before"]["approve"])          # over 300 words
        self.assertIn("hold the power button until the Mac turns off", c["before"]["exit"])
        self.assertIn("Unsaved work", c["before"]["exit"])
        self.assertEqual(c["after"]["exit"], "")           # you can just close it now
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

    def check_quiz(self, scenario, seconds=60):
        self.doc.write_text("# Exports\n\nWhen an export fails, the job waits for the next morning and runs again.\n")
        r = subprocess.run([str(APP), "--check-quiz", str(seconds), scenario, str(self.doc)], env=self.env, capture_output=True, text=True, timeout=50)
        self.assertEqual(r.returncode, 0, r.stderr); self.steps = r.stderr
        return json.loads(r.stdout)

    def test_passing_the_quiz_ends_the_lock_early(self):
        self.env["FAKE_CLAUDE_DELAY"] = "0.5"
        q = self.check_quiz("approve")
        self.assertEqual((q["idle"]["phase"], q["idle"]["button"], q["idle"]["off"], q["idle"]["quiz"]), ("writing", "Quiz me", False, False))
        self.assertEqual((q["writing"]["phase"], q["writing"]["quiz"], q["writing"]["button"]), ("writing", True, "Back to the document"))
        self.assertEqual((q["early"], q["early2"], q["stillAsking"]), ([], [], "asking"))    # made-up messages do nothing
        self.assertEqual((q["ready"]["button"], q["ready"]["off"], q["ready"]["quiz"]), ("Quiz me", False, False))
        self.assertIn("Question 1 of 3", q["asking"]["text"])
        self.assertNotIn("Because it says so", q["asking"]["sent"])                          # no answers before you've answered
        self.assertNotIn('"right"', q["asking"]["sent"])
        self.assertEqual((q["afterCrash"]["phase"], q["afterCrash"]["button"]), ("asking", "Back to the quiz"))
        for part in ("2 of 3 right", "You chose", "Correct answer", "The right one", "Because it says so.", "When an export fails"): self.assertIn(part, q["review"]["text"])
        self.assertIn("Question 1 of 1", q["again"]["text"]); self.assertIn("second?", q["again"]["text"])
        self.assertTrue(q["again"]["closeOff"]); self.assertFalse(q["passed"]["closeOff"])
        self.assertEqual(q["verdicts"], ["approved"])

    def test_you_can_go_to_the_quiz_before_its_written_and_stay_locked(self):
        self.env["FAKE_CLAUDE_DELAY"] = "1"
        q = self.check_quiz("wait")
        self.assertEqual((q["waiting"]["phase"], q["waiting"]["quiz"], q["waiting"]["button"], q["waiting"]["closeOff"]), ("writing", True, "Back to the document", True))
        self.assertIn("Writing your questions", q["waiting"]["text"])
        self.assertEqual((q["arrived"]["quiz"], q["arrived"]["closeOff"], q["verdicts"]), (True, True, []))
        self.assertIn("Question 1 of 3", q["arrived"]["text"])

    def test_a_note_after_the_quiz_goes_to_claude(self):
        q = self.check_quiz("changes")
        self.assertEqual((q["button"], q["verdicts"], q["longest"]), ("Send to Claude", ["changes: Use UTC"], "8000"))

    def test_missing_a_point_twice_gets_fresh_questions(self):
        q = self.check_quiz("fresh")
        self.assertIn("0 of 1 right", q["review2"]["text"]); self.assertIn("third?", q["fresh"]["text"])
        self.assertEqual(q["verdicts"], ["approved"])

    def test_giving_up_takes_three_failed_rounds_and_the_end_of_the_timer(self):
        q = self.check_quiz("giveup")
        self.assertRegex(q["first"]["text"], r"Locked for 0:\d\d more"); self.assertIn("1 of 3 failed rounds. After 3, and once the time is up, you can give up.", q["first"]["text"])
        self.assertRegex(q["third"]["text"], r"I give up in 0:\d\d")                            # failed often enough, but the timer still runs
        self.assertEqual((q["third"]["giveUp"], q["thirdButtonOff"], q["tooEarly"]), (False, True, []))
        self.assertEqual((q["over"]["giveUp"], q["over"]["closeOff"], q["over"]["approveOff"]), (True, False, True))
        self.assertIn("Time is up", q["over"]["text"]); self.assertNotIn("I give up in", q["over"]["text"])
        self.assertIn("I don't know what I'm approving", q["confession"]["text"])
        self.assertEqual((q["disabledBefore"], q["unadmitted"], q["disabledAfter"]), (True, [], False))  # you have to admit it first
        self.assertIn("third?", q["backAgain"]["text"])                                        # and you can still change your mind
        self.assertEqual(q["verdicts"], ["blind"])

    def test_the_end_of_the_timer_alone_lets_you_close_but_not_approve(self):
        q = self.check_quiz("late")
        self.assertEqual((q["before"]["approveOff"], q["before"]["giveUp"]), (False, False))   # a short document, and no quiz failed yet
        self.assertEqual((q["failed"]["approveOff"], q["failed"]["giveUp"], q["failed"]["closeOff"]), (True, False, False))
        self.assertIn("2 of 3 failed rounds. After 3, you can give up.", q["failed"]["text"]); self.assertIn("To approve, pass the quiz", q["failed"]["note"])
        self.assertEqual(q["refused"], [])                                                     # made-up approvals do nothing
        self.assertEqual(q["verdicts"], ["none"])                                              # the timer always ends the lock

    def test_with_never_theres_no_giving_up_but_the_timer_still_ends_the_lock(self):
        q = self.check_quiz("never")
        self.assertIn("3 failed rounds. You can't give up: you set that to never.", q["failed"]["text"])
        self.assertEqual((q["failed"]["giveUp"], q["failed"]["approveOff"], q["failed"]["closeOff"]), (False, True, False))
        self.assertEqual((q["refused"], q["verdicts"]), ([], ["none"]))

    def test_claude_is_told_when_you_gave_up(self):
        self.start_app("blind"); self.note(); out, _ = self.stop()
        self.assertIn("don't know what they're approving", json.loads(out.stdout)["reason"])

    def check_settings(self, **env):
        r = subprocess.run([str(APP), "--check-settings"], env={**self.env, **env}, capture_output=True, text=True, timeout=50)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_the_settings_window(self):
        (self.home / "settings.json").write_text(json.dumps({"mine": 1, "dailyMinutes": 60}))
        (self.home / "history.json").write_text(json.dumps({"/r/offline-plan.md": {"text": "word " * 2350, "outcome": "closed", "at": 700000000}}))
        c = self.check_settings(); start = c["start"]
        self.assertEqual((start["marks"]["dailyMinutes"], start["marks"]["maxLockMinutes"], start["marks"]["wordsPerMinute"]), ("60 minutes", "20 minutes", "230 words"))
        self.assertEqual((start["what"], start["time"], start["popup"], start["broken"]), ("offline-plan.md would lock you for", "10:13", False, False))
        self.assertIn("docs/superpowers/specs", start["text"])
        self.assertEqual(c["afterJunk"], {"mine": 1, "dailyMinutes": 60})                    # made-up messages do nothing

        self.assertEqual((c["stricter"]["popup"], c["stricterFile"]), (False, {"mine": 1, "dailyMinutes": 90}))
        self.assertIn("Stricter", c["stricter"]["said"])

        self.assertEqual((c["shamed"]["popup"], c["shamed"]["focus"], c["shamedFile"]["dailyMinutes"]), (True, "stay", 90))      # nothing's saved yet
        self.assertIn("goes from 90 to 15 minutes", c["shamed"]["joke"])
        self.assertEqual((c["stayed"]["popup"], c["stayed"]["marks"]["dailyMinutes"], c["stayedFile"]["dailyMinutes"]), (False, "90 minutes", 90))
        self.assertEqual((c["loosened"]["popup"], c["loosened"]["marks"]["dailyMinutes"], c["loosenedFile"]), (False, "15 minutes", {"mine": 1, "dailyMinutes": 15}))
        self.assertIn("once before", c["second"]["joke"])

        self.assertEqual(start["marks"]["roundsBeforeGivingUp"], "after 3 failed rounds")
        self.assertEqual((c["never"]["popup"], c["never"]["marks"]["roundsBeforeGivingUp"], c["neverFile"]["roundsBeforeGivingUp"]), (False, "never", "never"))
        self.assertIn("until I pass", c["never"]["text"])
        self.assertIn("Until now, you never could", c["notNever"]["joke"])                    # the slider's last stop is never, and leaving it is looser
        self.assertEqual(c["stillNever"]["marks"]["roundsBeforeGivingUp"], "never")

        self.assertIn("docs/rfcs", c["added"]["text"]); self.assertFalse(c["added"]["popup"])
        self.assertIn("match every file", c["refused"]["said"]); self.assertEqual(c["leftToFix"], "/")
        self.assertFalse(c["quizOff"]["popup"])                                              # stricter or not, the quiz is up to you
        self.assertIn("docs/rfcs won't always lock", c["removing"]["joke"])
        self.assertEqual(c["removedFile"], {"mine": 1, "dailyMinutes": 15, "roundsBeforeGivingUp": "never", "extraFolders": [], "quiz": False})

        self.assertEqual((c["pause"]["desk"], c["pause"]["focus"], c["paused"]), ("none", "stay", True))
        self.assertIn("2 times before", c["pause"]["joke"])
        self.assertTrue((self.home / "paused.json").exists())
        self.assertEqual(json.loads((self.home / "loosened.json").read_text()), {"times": 3})
        for line in ("changed dailyMinutes", "loosened dailyMinutes", "loosened extraFolders", "paused for an hour"): self.assertIn(line, self.log())
        self.assertNotIn("offline", self.log())

    def test_the_settings_window_says_when_the_file_has_a_typo(self):
        (self.home / "settings.json").write_text("{oops")
        c = self.check_settings()
        self.assertTrue(c["start"]["broken"]); self.assertFalse(c["stricter"]["broken"])
        self.assertEqual(c["stricterFile"], {"dailyMinutes": 90, "quiz": False})
        self.assertEqual([f.read_text() for f in self.home.glob("settings.json.broken*")], ["{oops"])

    def test_checking_the_settings_needs_a_folder_of_its_own(self):
        env = {k: v for k, v in self.env.items() if k != "READLOCK_HOME"}
        r = subprocess.run([str(APP), "--check-settings"], env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual((r.returncode, r.stdout), (64, "")); self.assertIn("usage", r.stderr)

    def paused(self, seconds):
        """As if you had paused ReadLock, with this long still to go. Swift counts from 2001."""
        (self.home / "paused.json").write_text(json.dumps({"until": time.time() - 978307200 + seconds}))

    def test_a_pause_survives_a_restart_and_then_ends(self):
        self.paused(5); self.start_app("approved", 1); self.note()
        r, took = self.stop()
        self.assertEqual(r.stdout, ""); self.assertIn("still paused", self.log()); self.assertNotIn("lock x-design", self.log())
        self.wait_for_log("resumed"); self.assertFalse((self.home / "paused.json").exists())
        self.note(); r, _ = self.stop()
        self.assertIn("approved", r.stdout)

    def test_a_pause_that_ended_while_readlock_was_off_is_over(self):
        self.paused(-1); self.start_app("approved", 1); self.note(); r, _ = self.stop()
        self.assertIn("approved", r.stdout); self.assertNotIn("paused", self.log())

    def calls(self):
        f = self.home / "claude-calls"
        return [json.loads(l) for l in f.read_text().splitlines()] if f.exists() else []

    def test_the_questions_are_written_as_soon_as_a_lock_starts(self):
        self.start_app("none", 4); self.note(); self.stop_in_background()
        self.wait_for_log("quiz ready: 3 points")
        self.assertNotIn("finished", self.log())                                            # during the lock, without a press

    def test_nothing_is_written_before_the_lock(self):
        self.settings(warningSeconds=30)
        self.start_app("none", 1); self.note(); self.stop_in_background(); self.wait_for_log("warn")
        time.sleep(1); self.assertEqual(self.calls(), [])                                   # you can still call the lock off

    def test_a_cheap_model_writes_the_questions_and_the_log_says_what_it_cost(self):
        self.start_app("none", 4); self.note(); self.stop()
        calls = self.calls()
        self.assertEqual({k: {c["model"] for c in calls if c["kind"] == k} for k in ("write", "read", "guess")}, {"write": {"haiku"}, "read": {"sonnet"}, "guess": {"haiku"}})
        self.assertTrue(all(c["cwd_empty"] and c["own_system_prompt"] for c in calls))
        self.assertRegex(self.log(), r"quiz ready: 3 points after \d+ s, \$0\.31")
        self.assertNotIn("handful of words", self.log())                                    # never the document's text

    def wrote(self, session, docs):
        for d in docs:
            subprocess.run([str(HELPER), "hook"], input=self.event("PostToolUse", session_id=session, tool_name="Write", tool_input={"file_path": str(d)}), env=self.env, text=True, check=True)

    def ask_about(self, session, docs):
        """A session that wrote these documents and stopped."""
        self.wrote(session, docs)
        p = subprocess.Popen([str(HELPER), "hook"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=self.env)
        p.stdin.write(self.event("Stop", session_id=session)); p.stdin.close()
        self.addCleanup(lambda: (p.poll() is None and p.kill(), p.wait(), p.stdout.close()))

    def docs(self, *names):
        made = [self.work / f"{n}-design.md" for n in names]
        for d in made: d.write_text(f"# {d.stem}\n\nWhen an export fails, the job waits for the next morning and runs again.\n")
        return made

    def left_running(self, mode, wait):
        """The claudes still running `wait` seconds after the lock they were writing for ended."""
        self.env.update(FAKE_CLAUDE=mode)
        self.start_app("none", 3); self.note(); self.stop_in_background()
        end = time.monotonic() + 10
        while len(self.calls()) < 5: self.assertLess(time.monotonic(), end); time.sleep(0.05)
        self.wait_for_log("finished"); time.sleep(wait)
        alive = [c["pid"] for c in self.calls() if subprocess.run(["ps", "-p", str(c["pid"])], capture_output=True).returncode == 0]
        for pid in alive: os.kill(pid, signal.SIGKILL)
        return alive

    def test_no_claude_keeps_running_after_the_lock(self):
        self.assertEqual(self.left_running("slow", 1), [])

    def test_a_claude_that_hangs_is_stopped_too(self):
        self.assertEqual(self.left_running("stuck", 7), [])

    def test_the_quiz_works_with_verbose_on_in_claude_codes_settings(self):
        self.env["FAKE_CLAUDE"] = "verbose"
        self.assertEqual(self.check_quiz("approve")["verdicts"], ["approved"])

    def test_claude_gets_how_you_sign_in_but_not_the_session_readlock_was_started_from(self):
        for name in [k for k in self.env if k.startswith("CLAUDE_CODE_")]: del self.env[name]
        self.env.update(CLAUDE_CODE_ENTRYPOINT="cli", CLAUDE_CODE_OAUTH_TOKEN="made-up", CLAUDE_CODE_USE_BEDROCK="1")
        self.check_quiz("wait")
        self.assertEqual({tuple(c["claude_code"]) for c in self.calls()}, {("CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_USE_BEDROCK")})

    def test_no_claude_or_no_quiz_still_locks(self):
        self.env["READLOCK_CLAUDE"] = "/nonexistent/claude"
        self.start_app("approved", 1); self.note(); r, _ = self.stop()
        self.assertIn("approved", r.stdout); self.assertIn("claude wasn't found", self.log())

    def test_a_failing_claude_is_logged_and_the_lock_goes_on(self):
        self.env.update(FAKE_CLAUDE="down")
        self.start_app("approved", 3); self.note(); r, _ = self.stop()
        self.assertIn("approved", r.stdout); self.assertEqual(self.log().count("no quiz: too few usable questions"), 1)

    def test_the_quiz_can_be_turned_off(self):
        self.settings(warningSeconds=0.5, quiz=False)
        self.start_app(); self.note(); self.stop()
        self.assertEqual(self.calls(), [])

    def test_turning_the_quiz_off_counts_for_a_document_already_waiting(self):
        self.settings(warningSeconds=0.5, minutesBetweenLocks=0.1); a, b = self.docs("a", "b")
        self.start_app("none", 1.5); self.wrote("s1", [a]); self.stop(); time.sleep(1); before = len(self.calls()); self.assertGreater(before, 0)
        self.ask_about("s1", [b]); time.sleep(1); self.assertNotIn("warn b-design.md", self.log())
        self.settings(warningSeconds=0.5, minutesBetweenLocks=0.1, quiz=False)
        self.wait_for_log("lock b-design.md", 15); time.sleep(0.5)
        self.assertEqual(len(self.calls()), before)

    def test_a_verdict_is_only_about_what_was_shown(self):
        self.settings(warningSeconds=0.5, minutesBetweenLocks=0); a, b = self.docs("a", "b")
        app = self.start_app("none", 0.5); self.wrote("s1", [a]); self.stop(); app.kill(); app.wait()
        a.write_text(a.read_text() + "\nA small change, so only a notification.\n")
        self.start_app(args=["--auto", "changes", "0.5", "Use UTC"]); self.wrote("s1", [a, b]); r, _ = self.stop()
        self.assertIn("b-design.md", r.stdout); self.assertNotIn("a-design.md", r.stdout)       # you haven't said it isn't approved

    def test_changes_reach_claude(self):
        self.start_app(args=["--auto", "changes", "1", "Use UTC"]); self.note(); r, _ = self.stop()
        self.assertIn("Use UTC", r.stdout); self.assertIn("block", r.stdout)

    def test_a_test_copy_doesnt_hide_the_real_ones_menu_bar_icon(self):
        # macOS remembers a hidden icon for every copy of ReadLock, the installed one too.
        subprocess.run(["defaults", "delete", "local.readlock.ReadLock", "NSStatusItem VisibleCC Item-0"], capture_output=True)
        p = self.start_app(); time.sleep(1); p.terminate(); p.wait(10); time.sleep(0.5)
        saved = subprocess.run(["defaults", "read", "local.readlock.ReadLock", "NSStatusItem VisibleCC Item-0"], capture_output=True, text=True).stdout.strip()
        self.assertNotEqual(saved, "0")

    def test_only_one_copy_runs(self):
        self.start_app()
        second = subprocess.run([str(APP), "--auto", "none", "1"], env=self.env, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(second.returncode, 0)
        self.assertIn("already running", second.stderr)

if __name__ == "__main__":
    unittest.main()
