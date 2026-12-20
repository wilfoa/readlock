# ReadLock proof test results

Run on 2026-12-20: macOS 27.2, Claude Code 2.1.353, one external display, laptop lid closed.

## The lock

- **Frozen app:** pass. With its main thread blocked while locked, the app was force-killed on time, and the Dock and menu bar came back.
- **Taking focus from a terminal:** pass. 10 of 10 within 1 second (69 to 642 ms). `NSApp.activate()` worked alone once. The other nine needed `activate(ignoringOtherApps: true)`, which Apple plans to deprecate.
- **Escape attempt by Amir:** pass so far, with one 60-second attempt logged. He never saw or used another app. Finder took focus once, for 19 ms. Opening the laptop lid hasn't been tried: only one display was seen throughout.
- **macOS screen lock (Ctrl-Cmd-Q) while locked:** **fail**. It does nothing, and the design says it must keep working. Cause not isolated. Candidates: the option that disables the Apple menu (Lock Screen is an item there), the option that disables logging out, the app having no menu bar of its own, and our own filter that swallows every Command shortcut.
- **VoiceOver (Cmd-F5) while locked:** not tried yet.

## Waiting for an answer

Real interactive sessions in bypass permission mode, with Amir's other plugins on and his MCP servers off.

- **`Stop` hook, 20-second wait:** pass. Claude fixed the file, then stopped normally.
- **`AskUserQuestion`:** pass both ways. With `additionalContext` the original question shows first and Claude then asks again. With `deny` Claude asks once, with the fix included, so use `deny`.
- **Esc during a wait:** Claude Code sends the hook TERM and the session accepts a new prompt. Esc therefore skips a lock that is waiting for a call to end.
- **3-hour wait:** pass. The hook held the session for 10,801 seconds, then Claude fixed the file and stopped normally.
- **Mac sleep during a wait:** not tested yet. The Mac stayed awake for the whole 3-hour run, so this has its own run.

## The questions

Five real documents, 698 to 11,254 words, two models.

| | sonnet | haiku | Limit |
|---|---|---|---|
| Passed the checker first time | 5 of 5 | 5 of 5 | one retry |
| Slowest | 68 s | 67 s | 60 s: **fail** |
| Guessed without the document | 91% | 88% | 65%: **fail** |
| Matched pairs: slowest | 70 s | 110 s | 60 s: **fail** |
| Matched pairs: guessed | 77% | 77% | 65%: **fail** |

- **It can't trigger itself:** pass. With our plugin loaded, no hook fired. The control run with hooks on did fire.
- **Why guessing works:** tone. False claims sound overstated and true ones sound hedged. Removing Amir's messages changed nothing (92% and 88%). One claim at a time, with no others to compare, still gave 22 of 26.
- **Matched pairs** (a true and a false version with the same tone, one picked at random) was an extra attempt, not in the plan. Better, but still over the limit.
- **What that means for the game:** with six claims and one miss allowed, someone who guesses 50% right passes 6% of the time. At 65% it's 23%, at 77% it's 50%, and at 90% it's 85%. The guesser here is a language model; people haven't been measured.
- **Fairness, judged by Amir:** not run yet.
