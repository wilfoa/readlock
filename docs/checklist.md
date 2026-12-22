# ReadLock hands-on checklist

Debug builds only: every lock ends by itself after at most 120 seconds, and at once on Ctrl-Opt-Cmd-U. Ask Amir before each lock.

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Ctrl-Cmd-Q while locked | The Mac locks. After signing in, the ReadLock lock is still there | |
| 2 | Open the laptop lid while locked | That screen is covered within a second | |
| 3 | Cmd-H, Cmd-Q, Cmd-Space, then type a word | Nothing is hidden, closed, or typed anywhere, during or after the lock | |
| 4 | Freeze the app (`--hang`) | The screen comes back within 12 seconds | |
| 5 | Stop the watchdog during a lock (`kill` its pid) | The lock ends at once | |
| 6 | Record audio in QuickTime Player for a few seconds | The menu says "Waiting: microphone in use", then "Ready" | |
| 7 | VoiceOver (Cmd-F5) while locked, after turning off its welcome window | VoiceOver starts and reads the lock | |
| 8 | Restart Mac, with an unsaved TextEdit window open | TextEdit asks about saving. Cancel it: the lock returns within a minute | |
| 9 | A lock waiting for a real call to end | It locks once the call ends | |
| 10 | Uninstall | ReadLock, its plugin and its login item are gone | |
