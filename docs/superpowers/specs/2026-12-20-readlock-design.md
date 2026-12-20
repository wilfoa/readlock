# ReadLock: design

Date: 2026-12-20. Status: approved by Amir on 2026-12-20, then updated with the proof test results. The three choices under "Open after the proof tests" need his decision before a build plan is written.

"ReadLock" is a working name. Items marked **(call)** were decided by Claude, not Amir, and are the ones to check hardest.

## Why

Developers approve specs and plans without reading them: "looks good, go ahead". Mistakes that were visible in the document then get built. ReadLock makes that impossible. When Claude finishes a spec or plan, the Mac locks with the document on screen. You get out by reading for as long as it takes, or by playing a short game that shows you understood it.

The tone is half joking. The tool is not: it's meant for daily use.

## Goals

1. You understand the document: what's planned, why, what changes, and the risks.
2. You think about whether it fits what you actually wanted.
3. It's still switched on in three months, and it has caught bad specs.

## Open after the proof tests

The numbers are in `spikes/RESULTS.md`. None of the ways forward below has been tested.

**Not tested yet:**

- Each escape route, one by one, with a record of what happened.
- A second display: only one was connected throughout.
- VoiceOver while locked.
- Restarting from the lock. The build plan has to cover this one.

**1. Round 2 doesn't work as designed.** A Claude that never saw the document guessed 77% of the claims right at best (limit 65%), which would pass a six-claim game about half the time, and a ten-claim one about a quarter of the time. Amir found 59% of the questions fair (limit 80%). Ways forward:

- **Find the line.** Replace true or false with a question, and you click the line in the document that answers it. There's no 50% chance to lean on, and the right answer is a quote the app can check. Some questions have more than one good line, and it doesn't by itself fix unclear questions, which were the other half of the failure.
- **Keep true or false, but filter it.** Write about twice as many claims, then drop the ones a Claude can guess without the document and the ones a second Claude finds unclear. Add an "Unfair" button that voids a claim. This takes longer than the 70 seconds it takes now, and may leave too few claims.
- **Drop round 2.** Keep your picks and the mismatches. This is the simplest, but it gives up most of goal 1, and the game could be clicked through again.

Also check round 1: 3 of the 4 decisions where the document gives no reason were judged unfair. That may only reflect the judging page, which showed nothing else about them. If it holds up, leave those decisions out or ask them only in round 3.

**2. Ctrl-Cmd-Q does nothing while locked,** so you can't lock the Mac when you walk away. Once the timer ends, anyone at your desk can press Close. Ways forward:

- **Find what blocks it and turn that off.** It could be one of the presentation options, or only the test app, which swallowed every Command shortcut. Turning off an option may reopen a way out, so the escape test has to be repeated.
- **ReadLock catches Ctrl-Cmd-Q and locks the Mac itself,** for example by putting the display to sleep. That only locks if macOS asks for a password immediately, as Amir's Mac does. It needs the shortcut to reach the app, which the next run logs.
- **Accept it** and drop the promise from this design.

**3. Writing the questions takes up to 70 seconds,** not under 60. Ways forward:

- **Accept it.** The lock starts straight away, Play shows "Writing your questions", and the cutoff is three minutes.
- **Write decisions and claims in two parallel runs,** so round 1 can start while the claims are still being written.
- **Start when the file is written,** before Claude finishes its turn. This wastes a run whenever the file changes again.

## Non-goals

- Security. Someone determined can get out, for example over SSH. That's fine.
- Agents other than Claude Code, and systems other than macOS.
- Claude Code's built-in plan mode, in version 1. Amir's specs and plans are files: his saved transcripts contain no plan mode approvals. It's the first thing to add if coworkers want this.
- Plans that exist only as chat text. **(call)**
- An installer for other people. Version 1 is built and run on Amir's Mac. Nothing in the design should block sharing it later. **(call)**
- Stopping Claude when you told it to plan and build without pausing. There's no approval to intercept there. **(call)**

## What would make it a failure

- It can be passed by clicking quickly. In the first mock, Amir got from Play to Go ahead in 35 seconds and missed the same claim twice.
- It locks during a meeting, or so often that it gets uninstalled.
- It stops firing and nobody notices.

## What happens, start to finish

1. Claude finishes a spec or plan. A 10-second warning appears so you can finish your sentence. **(call)**
2. The Mac locks on every display. You choose **Play** or **Just read**.
3. When you're done, the Mac unlocks. If you played, Claude gets an approval or a list of fixes. If you just read, you answer Claude yourself.

The only other way out is restarting the Mac.

The screens follow the approved clickable mock, kept next to this file as `2026-12-20-readlock-mock.html`. Where the two differ, this document wins. The mock has no penalties.

### Just read

- The document stays up with a countdown. When it ends, Close becomes available.
- Close gives Claude no answer. The turn ends and you reply yourself.
- You can't switch to Play afterwards, because you've now seen the document and round 1 depends on you not having seen it.
- The countdown pauses while the display sleeps or macOS itself is locked. **(call)**

### Play

**Round 1, your picks.** The document is hidden. You see your own request, quoted, and three to five decisions the document made for you. You choose what you'd have picked, or "Don't care".

**Round 2, true or false.** The document is open beside the claims, which cover what, why, changes and risks. You can look anything up. There are six claims, plus one for each 1,000 words past 2,000, up to ten. **(call)**

Each claim has two wordings. A miss highlights the line that answers it, and the claim returns later in its second wording. The second wording must not reliably have the opposite answer, or flipping your answer would always pass.

Penalties:

- **First miss:** the game freezes on the highlighted line for one minute. Amir approved "adds a minute"; freezing the game is how this design applies it. **(call)**
- **Second miss, on any claim:** the game ends and you go to Just read with the full timer. Time already spent doesn't count.

With six claims, random clicking passes about 1 time in 16.

**Round 3, mismatches.** You see only the decisions where your pick and the document differ. For each one, choose "The spec is right" or "Fix the spec". Then one open question: "Did you expect anything that isn't in the spec?" This round appears even with no mismatches, because that question is the only way to catch something the document forgot.

If the document never says why the work is being done, round 2 skips the "why" claim and round 3 says so. **(call)**

**End.** With fixes, the button says "Send to Claude" and sends the list. Without any, it says "Approve". Claude is told you approved this document and should take its normal next step, which for a spec is usually writing the plan. If that step needs a decision from you, Claude still asks. **(call)**

### When a reviewed document changes

You review each document once. After that, small edits only show a notification. Once about 300 changed words have piled up since your last review, it locks again.

If you sent fixes back, the revised document always gets a review, however small the change.

Both kinds of review cover only what changed: the changed passages are highlighted and the timer counts only their words. With fewer than 300 words to review there's no game: when the timer ends, you choose Approve or Close. The same goes for a new document under 300 words. **(call)**

### The timer

The Claude that writes the questions also estimates the reading time. The app keeps the estimate between half and one and a half times the word count at 230 words a minute. If there's no estimate, it uses the word count. **(call)**

There's no upper limit. Amir's median plan is about 14 minutes and the longest would be over two and a half hours. Play is the way out of those.

## When it locks

A spec or plan is a Markdown file that either:

- is in `docs/superpowers/specs/` or `docs/superpowers/plans/`, in any project, or
- has a name ending in `spec`, `plan`, `design`, `rfc` or `prd`, anywhere except scratch, temporary, memory and `.claude` folders. **(call)**

The name rule matters. In the five weeks to 2026-12-20, Claude wrote 33 new files in the superpowers folders, and 310 more matched only by name. Both rules are settings.

It locks at two moments, when there's a document waiting for review:

| Moment | Hook | What Claude gets back |
|---|---|---|
| Claude finishes its turn | `Stop` | A reason to continue: "approved" or the fixes |
| Claude asks you a question | `PreToolUse` on `AskUserQuestion` | Without fixes, the question appears after the lock ends. With fixes, the hook refuses the question and gives the fixes as the reason, and Claude asks again with them included |

**Daily limit.** Those two rules together match a median of 11 new documents on days with any, and 36 on the busiest. So once you've been locked for 60 minutes in a day, further documents only show a notification until tomorrow. The limit is a setting. **(call)**

A `PostToolUse` hook notes each matching file as Claude or a subagent writes it. This avoids locking on old files that a git pull or branch switch happened to touch. Files written by shell commands are matched on a best-effort basis, because Claude Code doesn't reliably report them.

It does not lock when: **(call)**

- Background work is still running in that session, such as a reviewer reading the spec. It waits until the session is really done.
- The microphone or camera is in use. The lock waits until the call ends.
- The session has no person in it, such as `claude -p` or a scheduled run.
- A ralph-loop is running in that session.
- You escaped this version by restarting. It counts as skipped, not approved.

If several sessions finish documents together, they queue, with five minutes between locks. If one turn produces several documents, that's one lock: you review them one after another, and Claude gets all the verdicts together. **(call)**

While a lock waits for a call to end or for its place in the queue, Claude waits too. Otherwise you could type "go ahead" before reviewing. Pressing Esc ends that wait, and Claude Code then accepts a new prompt. This was tested for the `Stop` hook only. The lock still comes when the call or queue is over, and your verdict goes to the clipboard for you to paste. **(call)** Background work is different: the hook lets go, and the lock comes when Claude next finishes a turn with nothing running. **(call)**

Claude Code doesn't run the `Stop` hook when you interrupt Claude or the API fails. The document stays unreviewed, and the lock comes at the next of the moments above.

## Approaches

**How it's triggered.** Amir picked hooks.

- **Hooks, shipped as a Claude Code plugin (picked).** They run every time, whatever Claude decides. Existing hooks in `settings.json` stay untouched and run alongside. The cost is that it only works with Claude Code.
- **An MCP tool Claude calls.** Simplest, and works in any MCP client, but Claude can forget.
- **An app that watches folders.** Works with any agent, but can't tell when a document is finished or send fixes back.

**What the game is.** Amir picked the three rounds.

- **Picks, claims, mismatches (picked).** Covers both goals.
- **Claims only.** Faster and more fun, but barely touches goal 2.
- **A sceptical Claude that questions you.** Deepest, but slow and arguable.

**What does the locking.** A Chrome extension was ruled out because it can't hold the whole machine.

## How it's built

Four parts. **(call)**

1. **The plugin.** Only hooks. Each one calls a small command-line helper, which passes the event to the app, waits for the verdict, and prints the answer Claude Code expects. The note-taking hook runs after many tool calls, so it must add no noticeable delay.
2. **The Mac app.** Native Swift, in the menu bar. It owns the lock, queue, timer, game and review history. The screens are local web pages inside a native window, so the mock can be reused.
3. **The question writer.** A separate `claude -p` run, so the author doesn't quiz you on its own work.
4. **The watchdog.** A small separate process that force-quits the app if it stops responding while locked. Without it a frozen app would trap you, because force quit is disabled and the Restart button is inside the app. ReadLock doesn't lock unless the watchdog is running. The proof test showed that killing the app frees the screen; it used a time limit, so noticing a frozen app still has to be built and tested.

### The lock

Full-screen windows on every display, using the AppKit presentation options that disable the Dock, menu bar, app switching, force quit, hiding and screen corners. They apply only while the app is active, so it must take focus back if it loses it. Plain `activate()` worked within half a second in only 1 of 10 tries. The fallback, `activate(ignoringOtherApps: true)`, worked in the other nine, but Apple plans to deprecate it. If the app crashes, macOS lifts the lock by itself.

A "Restart Mac" button asks for confirmation, then restarts normally. The lock lifts so you can answer other apps' save prompts. If the Mac hasn't restarted within a minute, for example because an app cancelled it, the lock returns where it left off. **(call)** macOS's own screen lock, VoiceOver and other accessibility features must keep working. The screen lock doesn't yet (open choice 2).

You can pause or quit ReadLock from the menu bar, except while it's locked. **(call)**

### The question writer

It gets your messages from that session and the document, and returns structured output: the reading time, the decisions (options, what the document chose, its reason) and the claims (both wordings, the right answers, the exact line that proves each).

- The app checks that every quoted line really is in the document and drops anything that isn't. It ignores differences in whitespace, and so must the highlighting. With fewer than two decisions or six claims left, it retries once.
- It must not trigger ReadLock's own hooks, or it would lock forever. Running it with `disableAllHooks` prevents that.
- The lock starts straight away. Play shows "Writing your questions" until they're ready. After three minutes, retry included, only Just read is offered.

### Knowing what's been reviewed

Claude Code marks a turn that a `Stop` hook continued (`stop_hook_active`). The proof test let every marked turn through, but ReadLock can't: a document revised after your fixes has to lock again. The app decides from its own review history instead. Claude Code also overrides a `Stop` hook after 8 blocks in a row with no tool call between them. **(call)**

### When something breaks

If ReadLock fails, Claude Code carries on as if it weren't installed, and you get a notification. The app also watches Claude Code's session logs. If a spec or plan was written and the turn ended normally but no hook arrived, it warns you. Interrupted turns don't count. This matters because another Claude Code mod can stop our hooks from firing.

Hooks time out after 10 minutes by default, and a timed-out hook gives no answer. Ours set it to 24 hours. If one still runs out, the lock stays, and your verdict goes to the clipboard for you to paste. **(call)**

## Prove these first

Each of these could change the design, so they were tested with throwaway code first. Results: `spikes/RESULTS.md`. What's left to test is listed under "Open after the proof tests".

1. **The lock** on macOS 27 with several displays. First, whether the app can reliably take focus from another app, since macOS doesn't promise it. Then Cmd-Tab, Mission Control, Spaces, Spotlight, notifications, force quit.
2. **A `Stop` hook that waits for hours,** then makes Claude continue with the fixes. Also a `PreToolUse` hook on `AskUserQuestion` that waits, then passes fixes along with the question.
3. **The question writer** on five of Amir's real specs. Are the questions fair, and is it ready within a minute?

## Testing

- Automated tests for game rules, penalties, timer limits, the queue, the rules for when not to lock, and checking quoted lines.
- The lock gets a manual checklist. Development builds need a hidden way out so a bug can't trap you.
- Before calling it done: play it on three real specs. On average, clicking randomly must not be faster than reading.

## Left to the builder

File layout, storage format, how the helper talks to the app, libraries, exact wording, and visual polish beyond the mock.
