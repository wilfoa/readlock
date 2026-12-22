"""The watchdog against a stand-in process, not the app. Build first: scripts/build.sh debug"""
import os, pathlib, subprocess, time, unittest

WATCHDOG = pathlib.Path(__file__).resolve().parents[2] / "build/ReadLock.app/Contents/MacOS/readlock-watchdog"

class Watchdog(unittest.TestCase):
    def setUp(self):
        self.victim = subprocess.Popen(["sleep", "600"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(self.end, self.victim)
        self.dog = subprocess.Popen([str(WATCHDOG), str(self.victim.pid)], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(self.end, self.dog)
        self.assertEqual(self.dog.stdout.readline(), b"armed\n")

    def end(self, p):
        if p.poll() is None: p.kill()
        p.wait()
        for f in (p.stdin, p.stdout):
            try: f and f.close()
            except OSError: pass

    def beat(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.dog.stdin.write(b"."); self.dog.stdin.flush(); time.sleep(1)

    def test_a_process_that_stops_sending_is_killed_within_12_seconds(self):
        self.beat(2); stopped = time.monotonic()
        self.victim.wait(timeout=13)
        self.assertLess(time.monotonic() - stopped, 12)
        self.assertEqual(self.victim.returncode, -9)
        self.dog.wait(timeout=2)

    def test_one_that_keeps_sending_is_left_alone(self):
        self.beat(20)
        self.assertIsNone(self.victim.poll())
        self.assertIsNone(self.dog.poll())

    def test_the_watchdog_exits_when_the_process_does(self):
        self.beat(1); self.victim.kill(); self.victim.wait()
        self.dog.wait(timeout=3)

    def test_the_watchdog_exits_when_the_pipe_closes(self):
        self.beat(1); self.dog.stdin.close()
        self.dog.wait(timeout=3)
        self.assertIsNone(self.victim.poll())

if __name__ == "__main__":
    unittest.main()
