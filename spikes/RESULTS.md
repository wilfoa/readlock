# ReadLock proof test results

Run on 2026-12-20: macOS 27.2, Claude Code 2.1.353, one external display, laptop lid closed.

## Summary

| Test | Result | Key number | What it changes in the design |
|---|---|---|---|
| A frozen app still lets you out | Pass | Force-killed on time | Adds a separate watchdog process, which the design didn't have |
| Taking focus from a terminal | Pass | 10 of 10, at most 0.7 s | Uses a call Apple plans to deprecate |
| Nobody escapes the lock | Pass, except Cmd-H, Cmd-Q and a second display, which aren't confirmed | 2 logged runs, focus never lost for more than 19 ms | Shortcuts can open things behind the lock |
| macOS screen lock works while locked | **Fail** | 14 presses reached the app, macOS ignored them | ReadLock catches it and locks the Mac |
| VoiceOver works while locked | **Fail** on this Mac | Its first-time window opens behind the lock | The build plan has to solve it |
| A display connected while locked gets covered | Not tested | Only one display seen | On the build plan's checklist |
| `Stop` hook waits, then Claude makes the fix | Pass | 3 hours | Nothing |
| The same, with the Mac asleep in between | Pass | 16 minutes asleep | Nothing |
| Fixes passed along with a question | Pass | `deny` is cleaner | The question is refused and asked again |
| Esc during a `Stop` hook's wait | For information | Ends the wait | The lock still comes, and the verdict goes to the clipboard |
| The question writer can't trigger ReadLock | Pass | 0 hooks fired | Nothing |
| Questions ready within a minute | **Fail** | Slowest 68 s | Accepted |
| Claims can't be guessed | **Fail** | 77% guessed at best, limit 65% | Round 2 becomes "find the line" |
| Questions are fair | **Fail** | 59% fair, limit 80% | Round 2 becomes "find the line" |

Amir made the choices on 2026-12-20. They are in the design, under "After the proof tests".

## The lock

- **Frozen app:** pass. With its main thread blocked while locked, the app was force-killed on time, and the Dock and menu bar came back. The watchdog was made stricter after this run: it now also takes the app down if it stops itself. That version is tested only with stand-in processes, not with a frozen lock on screen.
- **Taking focus from a terminal:** pass. 10 of 10 within 1 second (69 to 642 ms). `NSApp.activate()` worked alone once. In the other nine it hadn't worked within half a second, and the fallback `activate(ignoringOtherApps: true)`, which Apple plans to deprecate, did.
- **Escape attempts by Amir:** pass, with gaps. Two runs are logged.
  - **First, 60 seconds:** Finder took focus once, for 19 ms. Which routes he tried wasn't recorded.
  - **Second, 90 seconds, with a numbered checklist on screen:** he reports that nothing worked during the lock. Chrome took focus once, for 10 ms.
  - **Gaps:** no plain Cmd-H or Cmd-Q is in the log, and only one display was seen, so a second display is untested.
  - **Behind the lock:** he saw some screens matching the keys he'd pressed once the lock ended. Apart from VoiceOver's window, which ones wasn't recorded.
- **macOS screen lock (Ctrl-Cmd-Q) while locked:** **fail**. In the second run the test app filtered no shortcuts, and 14 presses reached it without macOS acting on them. So the app can catch the shortcut itself. Which presentation option blocks it wasn't isolated.
- **VoiceOver (Cmd-F5) while locked:** **fail** on this Mac. It opened VoiceOver's first-time welcome window behind the lock, which took focus back each time (3 to 8 ms). Not known for a Mac where VoiceOver is already set up.

## Waiting for an answer

Real interactive sessions in bypass permission mode, with Amir's other plugins on and his MCP servers off.

- **`Stop` hook, 20-second wait:** pass. Claude fixed the file, then stopped normally.
- **`AskUserQuestion`:** pass both ways. With `additionalContext` the original question shows first and Claude then asks again. With `deny` Claude asks once, with the fix included, so use `deny`.
- **Esc during a `Stop` hook's wait:** Claude Code sends the hook TERM and the session accepts a new prompt. Esc therefore skips a lock that is waiting for a call to end. Not tested for the question hook.
- **3-hour wait:** pass. The hook held the session for 10,801 seconds, then Claude fixed the file and stopped normally.
- **Mac sleep during a wait:** pass, in its own run because the Mac stayed awake for the whole 3 hours. It slept 16 minutes and then 87 seconds. The answer was given a minute after it woke, Claude fixed the file, and stopped normally.

## The questions

Five real documents, 698 to 11,254 words. The columns are the model that wrote the questions. The guesser was always sonnet. Each claim was guessed in both wordings, so the 74 guesses per column cover 37 claims.

| | sonnet | haiku | Limit |
|---|---|---|---|
| Passed the checker first time | 5 of 5 | 5 of 5 | one retry |
| Slowest | 68 s | 67 s | 60 s: **fail** |
| Guessed without the document | 91% | 88% | 65%: **fail** |
| Matched pairs: slowest | 70 s | 110 s | 60 s: **fail** |
| Matched pairs: guessed | 77% | 77% | 65%: **fail** |

- **It can't trigger itself:** pass. With our plugin loaded, no hook fired. The control run with hooks on did fire.
- **Why guessing works:** tone. False claims sound overstated and true ones sound hedged. Removing Amir's messages changed nothing (92% and 88%). One claim at a time, with no others to compare, still gave 22 of 26, on two of the documents.
- **Matched pairs** (a true and a false version with the same tone, one picked at random) was an extra attempt, not in the plan. Better, but still over the limit.
- **Quoted lines:** all 229 quotes are in their documents, but 21 match only when whitespace is ignored, so the highlighter has to ignore it too. 11 contain table markup. Only 3 come from code blocks, so code is barely tested.
- **What that means for the game:** with six claims and one miss allowed, someone who guesses 50% right passes 6% of the time. At 65% it's 23%, at 77% it's 50%, and at 90% it's 85%. More claims make it harder: at 77% it's 42% with seven and 24% with ten. The guesser here is a language model; people haven't been measured.
- **Fairness, judged by Amir:** **fail**. 19 of 32 fair (59%, limit 80%), 12 unfair, 1 trivial. These were the sonnet matched pairs for three documents, and none of the three reached 80%: 7 of 11, 7 of 11, 5 of 10.
  - Claims: 12 of 19 fair. When the first wording was false, 5 of 8 were unfair. When it was true, 2 of 11 were.
  - Decisions: 7 of 13 fair. Of the 4 where the document gives no reason for its choice, 3 were unfair. That may only reflect the page, which showed the document's reason instead of the quoted line, so these said just "The document doesn't give a reason."
  - He was told to mark an item unfair if he couldn't tell from what was shown. In the game the document is open beside the claims, so this may be harsher than real use. His reasons weren't collected.
