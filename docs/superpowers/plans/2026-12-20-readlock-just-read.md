# ReadLock, Part 1: Just Read — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A ReadLock you can use every day: Claude finishes a spec or plan, the Mac locks with it on screen, and it opens when the reading time is up. It also settles whether "find the line" works.

**Not in this plan:** the Play game and the Claude that writes its questions. They get their own plan after Task 1, because its result decides what that plan says. Until then the lock offers only Just read. That plan also has to settle round 1 decisions where the document gives no reason.

**Architecture:** A Claude Code plugin calls a small helper, `readlock`. The helper notes documents as they're written, and at the end of a turn it asks the Mac app over a local socket and waits. The app decides, locks and answers. All rules live in `ReadLockCore`, which has no screen code, so they can be tested without locking anything.

**Tech Stack:** Swift 6.4 with SwiftPM and Swift Testing, AppKit, WebKit, swift-markdown 0.9.0, Claude Code 2.1.353.

**Spec:** `docs/superpowers/specs/2026-12-20-readlock-design.md`. Proof test results: `spikes/RESULTS.md`.

## Changes to the design

Approving this plan approves these. Task 1 writes them into the design.

1. **Dev servers don't hold off the lock.** The design waits for all background work. Background shell commands are too common for that: a session with a dev server running would never lock. Only background agents, workflows and the like hold it off.
2. **Sessions with a scheduled wakeup are skipped,** like ralph-loop ones. That includes `/loop`.
3. **Ctrl-Cmd-Q uses macOS's own lock function,** `SACLockScreenImmediate`, instead of putting the display to sleep. It exists on this Mac but is undocumented and hasn't been tried yet. If it's missing, ReadLock falls back to display sleep.
4. **VoiceOver's welcome window is handled during setup.** You open VoiceOver once, unlocked, and turn that window off.

## Global Constraints

- macOS 27 or later. swift-markdown is the only dependency. Nothing is imported from `spikes/`.
- **If anything fails, Claude Code carries on:** the helper prints nothing and exits 0, and you get a notification.
- **Never lock without the watchdog.** If the watchdog stops, the lock ends.
- Ask Amir before anything covers his screen. Debug builds unlock after at most 120 seconds, and at once on Ctrl-Opt-Cmd-U. Release builds have neither.
- `--window` shows the lock in an ordinary window. Use it for everything that doesn't need a real lock.
- Documents stay on this Mac, in `~/Library/Application Support/ReadLock/` (mode 700). Never log or commit their text.
- Don't install the plugin or the app before Task 8. Until then, load the plugin with `claude --plugin-dir plugin`.
- Values from the design: 10-second warning, 230 words a minute, 300 changed words, 60 minutes a day, 5 minutes between locks, 24-hour hook timeout.

## Review Focus

1. The Mac sleeps while locked: the watchdog doesn't kill the app on waking, and the countdown has paused (Task 6).
2. You press Esc while a lock waits, then Claude finishes another turn with the same document: one lock, not two (Task 4).
3. The document is moved or deleted before the lock starts: no lock, and Claude carries on (Task 5).
4. The document contains HTML, scripts or links: shown as text, and nothing opens (Task 7).
5. The app quits or crashes while Claude waits: Claude carries on within a second (Task 5).

---

### Task 1: Does "find the line" work?

Needs Amir for about 15 minutes. The only product code here is the passage splitter, because the test needs the same passages the game will use.

**Files:**
- Create: `Package.swift`, `Sources/ReadLockCore/Passages.swift`, `Sources/readlock/main.swift`, `Tests/ReadLockCoreTests/PassageTests.swift`
- Create in `spikes/questions/`: `prompt-lines.md`, `schema-lines.json`, `lines.sh`, `lines.py`, `play.py`, `test_lines.py`
- Modify: `spikes/RESULTS.md`, the design

**Interfaces:**
- Produces:
  ```swift
  public struct Passage: Codable, Equatable {
      public enum Kind: String, Codable { case paragraph, listItem, tableRow, code }
      public let id: Int        // 0, 1, 2… in document order
      public let kind: Kind
      public let text: String   // Markdown as written, whitespace squashed
      public let words: Int
  }
  public func passages(in markdown: String) -> [Passage]
  ```
  `readlock passages <file>` prints them as JSON.

- [ ] **Step 1: Write the four design changes above into the design.**

- [ ] **Step 2: Write the failing tests.** Headings and table headers aren't passages. swift-markdown counts columns in UTF-8 bytes, so accents are tested.
  ```swift
  let doc = "# Title\n\nOne two.\n\n- a b\n  - café c\n- d\n\n| H | I |\n|---|---|\n| x | y |\n\n```\ncode\n```\n"
  #expect(passages(in: doc).map(\.text) == ["One two.", "a b", "café c", "d", "| x | y |", "``` code ```"])
  #expect(passages(in: doc).map(\.kind) == [.paragraph, .listItem, .listItem, .listItem, .tableRow, .code])
  #expect(passages(in: "").isEmpty)
  ```
  Run: `swift test --filter PassageTests`. Expected: FAIL, `passages` not found.

- [ ] **Step 3: Implement it** by walking the swift-markdown tree. Table rows use their whole source line. Run again. Expected: PASS.

- [ ] **Step 4: Write the question prompt, schema and `lines.sh <document> <request> <model>`.** One run writes `{topic, question, answers: [quote]}`, three more than the game needs. A second run gets the numbered passages and the questions, and picks one passage each. `lines.py` drops a question if a quote isn't in the document or the second run picked a passage that isn't listed. The prompt says: list every passage that answers it, and don't reuse the answer's telling words.

- [ ] **Step 5: Test `lines.py` with canned replies.** An invented quote is dropped, a wrong pick is dropped, and fewer questions left than the game needs plus one spare is a failure. `lines.py match` picks the passage sharing the most words with the question, rarer words counting more, and must find the planted one.

- [ ] **Step 6: Run the five documents on sonnet,** one at a time.
  Pass, for all five: enough questions left (6 to 10, plus a spare), and done within 180 seconds.
  Pass, overall: `match` is right at most 50% of the time.

- [ ] **Step 7: Amir plays it** on the same three documents as last time. `play.py` makes a page with the document open beside one question at a time. He clicks a passage, sees the right one, then marks the question fair, unfair or trivial.
  Pass: at least 80% fair. Also record how often he was right and how long each took.

- [ ] **Step 8: Record and commit.** If any limit fails, tell Amir before planning the game. Tasks 2 to 8 go ahead either way.

---

### Task 2: What needs reviewing, and for how long?

**Files:**
- Create: `Sources/ReadLockCore/Settings.swift`, `Documents.swift`, `Changes.swift`, `History.swift`; tests for each

**Interfaces:**
- Consumes: `passages(in:)`
- Produces:
  ```swift
  public struct Settings: Codable    // read from settings.json; a missing key means its default
  public func isReviewable(_ path: String, settings: Settings) -> Bool
  public func changedWords(from old: String, to new: String) -> Int      // larger of words added and words removed
  public func changedPassages(from old: String, to new: String) -> Set<Int>
  public func readingTime(words: Int, estimate: TimeInterval?) -> TimeInterval
  public enum Review: Equatable { case none, notify(changedWords: Int), full, changes(passages: Set<Int>) }
  public enum Outcome: String, Codable { case closed, approved, skipped }   // all three count as reviewed
  public final class History {
      public init(folder: URL)
      public func review(for path: String, text: String) -> Review
      public func record(path: String, text: String, outcome: Outcome)
  }
  ```

- [ ] **Step 1: Write the failing tests.**

  | Path | Reviewable |
  |---|---|
  | `/r/docs/superpowers/specs/2026-a.md` | yes |
  | `/r/docs/superpowers/plans/a.txt` | no |
  | `/r/docs/forms-help-design.md`, `/r/PLAN.md` | yes |
  | `/r/floorplan.md` | no, the ending must be its own word |
  | `/private/tmp/x/a-plan.md`, `/r/memory/a-plan.md`, `/r/.claude/a-plan.md` | no |
  | `/r/.claude/worktrees/b/docs/a-design.md` | yes, worktrees are real projects |

  ```swift
  #expect(readingTime(words: 2300, estimate: nil) == 600)
  #expect(readingTime(words: 2300, estimate: 100) == 300)    // not under half
  #expect(readingTime(words: 2300, estimate: 2000) == 900)   // not over one and a half times
  ```
  History: a new document is `.full`. Unchanged is `.none`. 299 changed words is `.notify`, 300 is `.changes`. Two edits of 150 words add up to `.changes`. After `.skipped`, the same text is `.none`. History survives being reopened. A corrupt history file is set aside and doesn't crash.

- [ ] **Step 2: Run them.** `swift test`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** Drop identical passages before comparing words, so an 11,000-word document takes under 200 ms (add that as a test).
- [ ] **Step 4: Run again.** Expected: PASS. **Commit.**

---

### Task 3: The helper and the plugin

**Files:**
- Create: `Sources/ReadLockCore/Hook.swift`, `Sources/ReadLockCore/Socket.swift`, `plugin/.claude-plugin/plugin.json`, `plugin/hooks/hooks.json`, `Tests/session/drive.exp`, `Tests/session/fake_app.py`
- Modify: `Sources/readlock/main.swift`

**Interfaces:**
- Consumes: `isReviewable`
- Produces:
  ```swift
  public struct HookInput: Decodable   // the fields Claude Code sends, all optional except session_id and hook_event_name
  public struct Request: Codable { let id: UUID; let session: String; let event: String; let documents: [String] }
  public enum Verdict: String, Codable { case none, approved }
  public enum Gate: Equatable { case pass, ask(documents: [String]) }
  public func gate(_ input: HookInput, entrypoint: String?, noted: [String], ralphSession: String?) -> Gate
  public func hookOutput(event: String, verdict: Verdict, documents: [String]) -> String?
  ```
  - `readlock hook` reads the event from stdin.
  - Notes go to `notes.jsonl` as `{session, path}`.
  - The socket is `readlock.sock`. One JSON line each way.

- [ ] **Step 1: Write the failing tests for `gate`,** each with one noted document unless stated:

  | Input | Result |
  |---|---|
  | `Stop`, entrypoint `cli` | ask |
  | Nothing noted in this session | pass |
  | Entrypoint `sdk-cli`, which is what `claude -p` reports | pass |
  | `background_tasks` has a `shell` or `monitor` | ask |
  | `background_tasks` has a `subagent`, `workflow` or any other type | pass |
  | `session_crons` isn't empty | pass |
  | `.claude/ralph-loop.local.md` names this session | pass |
  | `PreToolUse` with an `agent_id`, so a subagent | pass |
  | `stop_hook_active` is true | ask, because the app knows what was reviewed |

  And for `hookOutput`: `.none` gives nothing. `.approved` gives `decision: "block"` on `Stop` and `additionalContext` on `PreToolUse`. Both say: "The user reviewed <files> in ReadLock and approved. Take your normal next step. If it needs a decision from them, ask."

- [ ] **Step 2: Implement, then run.** Expected: PASS. `PostToolUse` notes the `file_path` of `Write` and `Edit`. For `Bash`, it notes reviewable paths in the command whose file changed during the last `duration_ms` plus 2 seconds.

- [ ] **Step 3: Write the plugin.** `Stop`, `PreToolUse` on `AskUserQuestion` (both with `"timeout": 86400`) and `PostToolUse` on `Write|Edit|Bash`. Each runs the helper from `~/Applications/ReadLock.app`, or from `$READLOCK_HELPER` if set, and exits 0 if it isn't there.

- [ ] **Step 4: Check failures and speed.** With no app running, or a socket nobody answers, `readlock hook` prints nothing and exits 0 within 1 second. It shows a notification through `osascript`, at most once an hour. The median of 20 `PostToolUse` calls is under 50 ms.

- [ ] **Step 5: Run real sessions** through `drive.exp` against `fake_app.py`, which answers after 20 seconds. Claude writes `x-design.md`.
  Pass: `approved` makes Claude continue, `none` ends the turn, and killing `fake_app.py` lets Claude carry on. **Commit.**

---

### Task 4: When to lock

**Files:**
- Create: `Sources/ReadLockCore/Coordinator.swift`, `Tests/ReadLockCoreTests/CoordinatorTests.swift`

**Interfaces:**
- Consumes: `Request`, `Verdict`
- Produces, with the time passed in so tests don't wait:
  ```swift
  public struct Job: Equatable { let id: UUID; var requests: [UUID]; let documents: [String] }
  public enum Event { case request(Request), disconnected(UUID), callStarted, callEnded, tick,
                      finished(Job, Verdict), paused, resumed }
  public enum Action: Equatable { case warn(Job), cancelWarning, lock(Job), notify(String),
                                  reply(UUID, Verdict), copy(String) }
  public struct Coordinator { public mutating func handle(_ event: Event, at now: Date) -> [Action] }
  ```

- [ ] **Step 1: Write one failing test per line.**
  - A request warns at once and locks 10 seconds later.
  - During a call nothing happens. When it ends, the warning comes.
  - A call that starts during the warning cancels it, and the lock waits.
  - A second session's job locks 5 minutes after the first one unlocks.
  - After 60 locked minutes in a day, a request gets a notification and the reply `none`. It starts again at midnight. A lock that has started always finishes.
  - A request that disconnects while waiting still locks, and one that disconnects during the lock doesn't end it. Either way the verdict is copied to the clipboard.
  - The same documents requested again join the waiting job: one lock, and the new request gets the reply.
  - While paused, every request gets `none` at once.
- [ ] **Step 2: Run them.** Expected: FAIL. **Step 3: Implement. Step 4: Run again.** Expected: PASS. **Commit.**

---

### Task 5: The app, without the lock

**Files:**
- Create in `Sources/ReadLockApp/`: `main.swift`, `Server.swift`, `CallDetector.swift`, `MenuBar.swift`, `Notifier.swift`; `scripts/build.sh`; `Tests/app/test_app.py`
- Modify: `Package.swift`

**Interfaces:**
- Consumes: `Coordinator`, `History`, the socket
- Produces: `scripts/build.sh [debug|release]`, which makes `build/ReadLock.app` with the helper inside, and `protocol Locker { func lock(_ job: Job, done: @escaping (Verdict) -> Void) }` for Task 6. `--window` uses a stand-in locker.

- [ ] **Step 1: Write the failing tests** in `test_app.py`. They start the debug app with `--window` and a temporary data folder, then run the real helper:
  - A noted, unreviewed document is held, and answered when the stand-in finishes.
  - A document already reviewed passes at once.
  - A document deleted during the warning: no lock, and the helper exits 0 with no output.
  - The app is killed while the helper waits: the helper exits 0 within 1 second.
  - The app is killed during a lock and started again: that version counts as `skipped`.
- [ ] **Step 2: Implement, then run.** Expected: PASS.
  - `CallDetector` reads "is running somewhere" for every microphone (CoreAudio) and camera (CoreMediaIO) once a second. Reading it needed no permission on this Mac.
  - The menu bar item shows the state, such as "Ready", "Waiting: microphone in use" or "23 of 60 minutes today". It has Pause for an hour, Open settings and Quit. Pause and Quit are off while locked.
- [ ] **Step 3: Check call detection by hand.** Record in QuickTime Player for a few seconds. Expected: the menu says "Waiting: microphone in use", then "Ready". **Commit.**

---

### Task 6: The lock and its watchdog

Needs Amir's OK for each real lock, and about 10 minutes of his time.

**Files:**
- Create: `Sources/ReadLockApp/Lock.swift`, `Sources/ReadLockApp/SystemLock.swift`, `Sources/readlock-watchdog/main.swift`, `Tests/app/test_watchdog.py`
- Modify: `Package.swift`, `scripts/build.sh`

**Interfaces:**
- Consumes: `Locker`
- Produces: `final class ScreenLock: Locker`, and `var content: NSView` for Task 7. The main display shows the content, and the others a plain cover.

- [ ] **Step 1: Write the failing watchdog tests** against a stand-in process, not the app. The app sends a byte down a pipe every second from its main thread. After 10 seconds without one, the watchdog kills the app.
  - A stand-in that stops sending is killed within 12 seconds.
  - One that keeps sending is left alone for 20 seconds.
  - If the app exits, the watchdog exits.
  - A long sleep isn't a freeze: the timeout uses `CLOCK_UPTIME_RAW`, which stops during sleep. Test the decision as `isFrozen(lastByte:now:)`.
- [ ] **Step 2: Implement the watchdog.** Expected: PASS.
- [ ] **Step 3: Implement the lock,** with the presentation options and focus calls from the proof test, and:
  - It starts the watchdog first and doesn't lock without it. If the watchdog exits, it unlocks.
  - If its window stops receiving keys, it takes them back at once, so nothing you type reaches Spotlight.
  - Ctrl-Cmd-Q locks the Mac. If `SACLockScreenImmediate` is missing, it sleeps the display instead, and the app warns at launch if macOS doesn't ask for a password immediately.
  - "Restart Mac" confirms, lifts the lock and restarts. If the Mac is still up after 60 seconds, the lock returns.
- [ ] **Step 4: With Amir's OK, four debug locks** of at most 120 seconds:
  1. Ctrl-Cmd-Q locks the Mac, and after signing in the lock is still there.
  2. Open the laptop lid: that screen is covered within a second.
  3. Press Cmd-H, Cmd-Q and Cmd-Space, and type. Afterwards nothing is hidden, closed or typed anywhere.
  4. Freeze the app (`--hang`). The screen comes back within 12 seconds.

  Record the results in `docs/checklist.md`. **Commit.**

---

### Task 7: The reading screen

**Files:**
- Create: `Sources/ReadLockCore/Render.swift`, `Sources/ReadLockCore/Countdown.swift`, `Sources/ReadLockApp/Reader.swift`, `Sources/ReadLockApp/Resources/reader.{html,css,js}`; tests for the two Core files

**Interfaces:**
- Consumes: `passages(in:)`, `Review`, `readingTime`, `ScreenLock.content`
- Produces:
  ```swift
  public func html(for markdown: String, changed: Set<Int>) -> String   // every passage has data-passage="<id>"
  public struct Countdown { public mutating func pause(at: Date), resume(at: Date); public func left(at: Date) -> TimeInterval }
  ```

- [ ] **Step 1: Write the failing tests.**
  - `<script>alert(1)</script>` in a document comes out escaped.
  - Links come out as text, with their address after them.
  - The `data-passage` ids match `passages(in:)` on all the shapes in Task 1.
  - Changed passages are marked.
  - A 60-second countdown paused from 10 to 40 has 50 seconds left at 40.
- [ ] **Step 2: Implement, then run.** Expected: PASS.
- [ ] **Step 3: Build the screen,** styled like the mock's reading view: document, time left, and Close, which is off until the time is up. Changed passages are highlighted. With fewer than 300 words to review there's also Approve. Several documents follow one another. The web view refuses all navigation. The countdown pauses while the display sleeps or macOS is locked.
- [ ] **Step 4: Check it with `--window`** on the design and on this plan. Every word is there, the keyboard works alone, and VoiceOver reads the time left. Show Amir a screenshot. **Commit.**

---

### Task 8: Install it and use it

**Files:**
- Create: `Sources/ReadLockCore/MissedHooks.swift` and its test, `.claude-plugin/marketplace.json`, `scripts/install.sh`, `scripts/uninstall.sh`, `README.md`
- Modify: `docs/checklist.md`

**Interfaces:**
- Produces: `public func missedHook(log: [String], seen: Set<String>) -> String?`. It gets the session log's lines and the sessions whose hooks arrived, and returns the document.

- [ ] **Step 1: Write the failing tests for `missedHook`.** A log that writes a reviewable file and ends with `end_turn`, from a session not seen, returns that file. It returns nothing for a seen session, an interrupted turn, or an `sdk-cli` session. Implement it. The app checks recently changed logs once a minute and notifies once per session.
- [ ] **Step 2: Write the install scripts.** Install builds a release, copies it to `~/Applications`, opens it at login, and adds the plugin with `claude plugin marketplace add` and `claude plugin install`. It ends with the VoiceOver step: press Cmd-F5 once and turn off the welcome window. Uninstall undoes all of it and asks before deleting the history.
- [ ] **Step 3: With Amir's OK, install it.** Then have Claude write a 100-word `test-design.md` in a scratch project.
  Pass: warning, lock for about 26 seconds, Approve, and Claude continues.
- [ ] **Step 4: Finish the checklist with Amir:** VoiceOver while locked, Restart Mac with an unsaved TextEdit window, a lock waiting for a real call to end, and uninstalling. **Commit.**
- [ ] **Step 5: Use it for a week,** then write the game's plan with what Amir learned and the result of Task 1.
