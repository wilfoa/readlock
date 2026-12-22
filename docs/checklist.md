# ReadLock hands-on checklist

Debug builds only: every lock ends by itself after at most 120 seconds, and at once on Ctrl-Opt-Cmd-U. Ask Amir before each lock.

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Ctrl-Cmd-Q while locked | The Mac locks. After signing in, the ReadLock lock is still there | Worked, 2026-12-22 |
| 2 | Open the laptop lid while locked | That screen is covered within a second | Worked, 2026-12-22 |
| 3 | Cmd-H, Cmd-Q, Cmd-Space, then type a word | Nothing is hidden, closed, or typed anywhere, during or after the lock | Worked, 2026-12-22, with Cmd-Tab too |
| 4 | Freeze the app (`--hang`) | The screen comes back within 12 seconds | Worked, 2026-12-22, about 10 s after freezing |
| 5 | Stop the watchdog during a lock (`kill` its pid) | The lock ends at once | |
| 6 | Record audio in QuickTime Player while a document waits to lock | The menu says "Waiting: microphone in use", and nothing locks until the recording stops | Worked, 2026-12-22 |
| 7 | VoiceOver (Cmd-F5) while locked, after turning off its welcome window | VoiceOver starts and reads the lock | Worked, 2026-12-22; the time left is read when you move to it |
| 8 | Restart Mac, with an unsaved TextEdit window open | TextEdit asks about saving. Cancel it: the lock returns about a minute after the click, even though macOS may have quit ReadLock | |
| 8a | Restart Mac, and the confirm alert, using only the keyboard | Tab and Return answer the alert; nothing takes the keyboard from it | |
| 9 | A lock waiting for a real call to end | It locks once the call ends | |
| 9a | Music playing through AirPods or a headset, no call | The menu says "Ready", not "microphone in use" | |
| 9b | Let the display sleep for a minute during a lock, then wake it | The lock is still there, and the timer didn't run while the display slept | |
| 9c | Ctrl-Cmd-Q with the Hebrew keyboard selected | The Mac locks, as with the English keyboard | |
| 10 | Install, then have Claude write a 100-word `test-design.md` in a scratch project | A warning, a lock of about 26 seconds, Approve, and Claude continues | Lock and Approve worked, 2026-12-22. Claude didn't accept the approval until ~/.claude/CLAUDE.md vouched for ReadLock; then 3 of 3 sessions continued |
| 11 | A Claude session started before installing writes a spec | A notification that ReadLock didn't hear from that session | |
| 12 | The reading screen with `--window`, on the design and on the plan | Every word is there, the keyboard works alone, VoiceOver reads the time left | |
| 13 | Uninstall | ReadLock, its plugin and its login item are gone, and it asks before deleting the history | |
