# ReadLock Proof Tests Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Find out whether the three things ReadLock depends on actually work, before building it.

**Architecture:** Three independent throwaway tests: a Mac app that locks the screen, a Claude Code plugin whose hooks wait for an answer, and a script that has Claude write the questions. Results go into one file, and the build plan is written from that file.

**Tech Stack:** Swift and AppKit, bash, `expect`, Python 3 standard library, Claude Code 2.1.353.

**Spec:** `docs/superpowers/specs/2026-12-20-readlock-design.md`, section "Prove these first".

## Global Constraints

- All code lives in `spikes/` and is thrown away afterwards. The product doesn't import it.
- Never edit `~/.claude/settings.json` or install a plugin. Load the test plugin with `claude --plugin-dir`.
- Every lock must end by itself. Default 60 seconds, never more than 120.
- Tell Amir before anything covers his screen, and wait for his OK.
- `spikes/questions/out/` contains work documents. Git-ignore it and never commit it.
- A failed test is a valid result. Record it. Don't work around it.

## Review Focus

1. The lock app hangs with the screen covered: a separate process kills it at 120 seconds (Task 1).
2. A display is connected while locked: it's covered within a second (Task 1).
3. The Mac sleeps while a hook waits: the hook still delivers its answer after waking (Task 2).
4. You press Esc while a hook waits: we know what happens to the hook and the session (Task 2).
5. A document full of tables and code blocks: quoted lines still match it exactly (Task 3).

---

### Task 1: Does the lock hold?

**Files:**
- Create: `.gitignore`, `spikes/lock/main.swift`, `spikes/lock/run.sh`, `spikes/lock/repeat.sh`, `spikes/RESULTS.md`

**Interfaces:**
- Produces: `run.sh [seconds] [delay]`, defaults 60 and 10. Writes `spikes/lock/lock.log`, one JSON line every 0.5 seconds: `{"t", "locked", "active", "options", "screens"}`.

- [ ] **Step 1: Create the repo.** `git init` in `~/Development/readlock`, ignore `spikes/questions/out/`, `*.log` and build output, then commit the docs.

- [ ] **Step 2: Write `main.swift`.** It runs as a background app (`.accessory`) like the real one, waits `delay` seconds while another app has focus, then locks:
  - One borderless window per `NSScreen`, level `.screenSaver`, joining all Spaces. Rebuild on `didChangeScreenParametersNotification`.
  - Options: `hideDock`, `hideMenuBar`, `disableAppleMenu`, `disableProcessSwitching`, `disableForceQuit`, `disableSessionTermination`, `disableHideApplication`, `disableScreenCornerInteractions`.
  - Take focus with `NSApp.activate()`. If not active after 0.5 seconds, try `activate(ignoringOtherApps: true)`. Log which one worked. Do the same whenever focus is lost.
  - Show the seconds left, and ignore Cmd-Q and Cmd-W.

- [ ] **Step 3: Write `run.sh`.** It compiles and starts the app, and starts a separate watchdog that runs `kill -9` on it at 120 seconds. Reject `seconds` over 120.

- [ ] **Step 4: Prove the watchdog first.** Add a `--hang` flag that blocks the main thread while locked. With Amir's OK, run it.
  Expected: the screen comes back by 120 seconds with the Dock and menu bar working.

- [ ] **Step 5: Measure taking focus.** `repeat.sh` runs ten 5-second locks while a terminal has focus.
  Pass: `active` is true within 1 second of locking in 10 of 10 runs.

- [ ] **Step 6: Amir tries to escape,** about 5 minutes. During 60-second locks he tries each of these, and the result goes in `RESULTS.md`:

  | Must not get out | Must still work |
  |---|---|
  | Cmd-Tab, Cmd-Opt-Esc, Cmd-H, Cmd-Q | macOS screen lock (Ctrl-Cmd-Q) |
  | Mission Control, switching Spaces, hot corners | VoiceOver (Cmd-F5) |
  | Spotlight, clicking a notification | Unlocking again by itself |
  | Connecting a second display, or opening the laptop lid | |

  Pass: nothing on the left gives him another app for more than 1 second, and everything on the right works.

- [ ] **Step 7: Record and commit.** Add pass or fail, the numbers, and which focus call worked.

---

### Task 2: Will Claude Code wait, then act on the answer?

**Files:**
- Create: `spikes/hooks/.claude-plugin/plugin.json`, `spikes/hooks/hooks/hooks.json`, `spikes/hooks/wait.sh`, `spikes/hooks/drive.exp`

**Interfaces:**
- Produces: `wait.sh <event>`. Saves the hook input to `$SPIKE_DIR/in-<event>.json`, waits for `$SPIKE_DIR/answer-<event>.json` to exist, prints it and exits. If `stop_hook_active` is true it exits at once with no output. Logs start, end and any signal to `$SPIKE_DIR/wait.log`.

- [ ] **Step 1: Write the plugin.** Two hooks, both with `"timeout": 86400`: `Stop`, and `PreToolUse` matching `AskUserQuestion`.

- [ ] **Step 2: Write `drive.exp`.** It starts a real interactive session in an empty folder, sends a prompt, and records the screen:
  `claude --plugin-dir spikes/hooks --permission-mode bypassPermissions --tools "Write,AskUserQuestion"`
  Bypass is the mode Amir uses. The tool list keeps the test session from doing anything else. Amir's other plugins stay on, so this also shows whether they block our hooks.

- [ ] **Step 3: Short `Stop` test.** Prompt: "Write plan.md containing the single word draft, then stop." After 20 seconds, answer:
  ```json
  {"decision":"block","reason":"The user reviewed plan.md and wants one fix: it should say final instead of draft."}
  ```
  Pass: `plan.md` says `final`, and the session then stops normally.

- [ ] **Step 4: Question test.** Prompt: "Use AskUserQuestion to ask me whether I prefer red or blue." Run it twice, with the fix "offer green as well":
  - as `additionalContext` with no decision
  - as `permissionDecision: "deny"` with the fix as the reason

  Pass: in at least one, green is offered and the question still gets asked. Record which to use.

- [ ] **Step 5: Esc test.** Press Esc during a wait. Record whether `wait.sh` gets a signal and whether the session accepts a new prompt. There's no pass or fail: this tells us if someone can skip a lock that's waiting for a call to end.

- [ ] **Step 6: Long test.** Repeat Step 3 with a 3-hour wait, longer than Amir's longest plan at 2 hours 39 minutes. Run it in the background. Ask Amir to put the Mac to sleep for 5 minutes at some point.
  Pass: same as Step 3, with both the wait and the sleep visible in the logs.

- [ ] **Step 7: Record and commit.**

---

### Task 3: Are the questions any good?

**Files:**
- Create: `spikes/questions/schema.json`, `spikes/questions/prompt.md`, `spikes/questions/write.sh`, `spikes/questions/check.py`, `spikes/questions/blind.sh`

**Interfaces:**
- Produces: `write.sh <doc> <request.txt> <model>`, which saves JSON and the seconds taken to `spikes/questions/out/`:
  ```
  reading_minutes: number
  decisions: [{question, options: [string], document_choice, reason, quote}]
  claims: [{topic: what|why|change|risk, first: {text, answer}, second: {text, answer}, quote}]
  ```

- [ ] **Step 1: Pick five real documents:** three recent specs Amir remembers, one plan, and one over 5,000 words. At least one must be heavy on tables and code blocks. Save the request that led to each from its session transcript. Amir confirms the list.

- [ ] **Step 2: Write `check.py <doc> <json>`.** It exits 1 and lists every problem:
  - a `quote` that isn't in the document, ignoring differences in whitespace
  - not 3 to 5 decisions, or a `document_choice` missing from its `options`
  - the wrong number of claims: 6, plus 1 per full 1,000 words past 2,000, at most 10
  - a topic with no claim (`why` may be missing if the document gives no reason)

  Check it on a small hand-made pair: one good file, and one with an invented quote that must fail.

- [ ] **Step 3: Write the prompt and `write.sh`.** The prompt must ask for:
  - decisions where a reasonable person could have chosen differently, without hinting at the document's choice
  - claims about consequences, not wording or trivia
  - a second wording whose answer is the same as the first about half the time

  Run Claude with no tools, hooks, MCP servers or saved session:
  `claude -p --model <model> --tools "" --strict-mcp-config --settings '{"disableAllHooks": true}' --no-session-persistence --output-format json --json-schema "$(cat schema.json)"`

- [ ] **Step 4: Prove it can't trigger itself.** Run it once with `--plugin-dir spikes/hooks` added.
  Expected: it finishes, and no `in-Stop.json` appears.

- [ ] **Step 5: Run all five documents** on `sonnet` and on `haiku`, one at a time so the timings are fair.
  Pass: on one of the models, every document passes `check.py` with at most one retry, and takes under 60 seconds.

- [ ] **Step 6: Measure guessing.** `blind.sh` gives a fresh Claude only the request and the claims, not the document, and asks for true or false.
  Pass: it gets at most 65% right across all documents. Higher means you could pass without reading.

- [ ] **Step 7: Amir judges three documents he knows,** about 10 minutes. He marks each claim and decision fair, unfair or trivial.
  Pass: at least 80% fair.

- [ ] **Step 8: Record and commit** the numbers and Amir's marks, without any document text.

---

### Task 4: Decide

**Files:**
- Modify: `spikes/RESULTS.md`, `docs/superpowers/specs/2026-12-20-readlock-design.md`

- [ ] **Step 1: Summarise.** Put a table at the top of `RESULTS.md`: each test, pass or fail, the key number, and what it changes in the design.

- [ ] **Step 2: Update the design** wherever a result contradicts it. If a test failed, write down two or three ways forward instead of picking one.

- [ ] **Step 3: Stop and show Amir.** Don't start the product. The build plan is written after he has seen the results. Restarting from the lock screen, including another app cancelling it, isn't tested here because it would close his open apps. The build plan has to cover it.
