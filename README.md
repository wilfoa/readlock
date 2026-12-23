<h1 align="center">ReadLock</h1>

<p align="center">
  <strong>You approved the plan. Quick question: what was in it?</strong><br>
  When Claude Code finishes a spec or a plan, ReadLock locks your Mac until you've had time to read it.
</p>

<p align="center">
  <a href="#install"><strong>Lock yourself out of your own Mac →</strong></a>
</p>

<p align="center">
  <img src="docs/images/reading.png" alt="A design document fills the screen. Beside it, a timer says Locked for 3:48, above a yellow Quiz me button." width="820">
</p>

## The problem

> **Claude:** The plan is ready. It's 2,400 words. Have a look before I start?
>
> **You,** four seconds later: looks good, go ahead

That's 36,000 words a minute. At that speed you'd finish *War and Peace* over a coffee, and be just as sure what happened in it.

> **You,** on Thursday: why did it delete the old accounts??
>
> **Claude:** That's step 6 of the plan you approved.

You may have the condition if you've ever:

- scrolled to the end of a plan to check that it has one
- reviewed a design by its headings, which were excellent
- approved something, then asked Claude what it's building
- thought “I'll read it properly once it's built”

There's no known cure. Willpower was tried. **ReadLock is the other thing:** it puts the document on your screen, starts a timer, and gives your Mac back when the reading time is up. In a hurry? Prove you understood it, and you can go early.

It's half a joke, and fully meant for daily use. Your first lock takes 26 seconds. You can do 26 seconds.

## Contents

- [The problem](#the-problem)
- [How it works](#how-it-works)
- [Quiz me](#quiz-me)
- [Install](#install)
- [Which documents count](#which-documents-count)
- [Settings](#settings)
- [Privacy and cost](#privacy-and-cost)
- [Troubleshooting](#troubleshooting)
- [Under the hood](#under-the-hood)
- [Development](#development)
- [License](#license)

## How it works

1. **Claude writes a spec or a plan**, then ends its turn or asks you a multiple-choice question.
2. **You get a 10-second warning**, as a notification.
3. **Your screens are covered.** The document is on the main one, with a timer set to its length at 230 words a minute, up to 20 minutes.
4. **When the timer ends, you can go.** Close it, and Claude carries on as usual.

For a short document, with fewer than 300 words to read, there's also **Approve**. It tells Claude to go ahead, so you don't have to type it.

### It tries not to be annoying

- **Never during a call.** If your microphone or camera is in use, the lock waits.
- **At most 20 minutes at a time and 60 minutes a day**, with at least 5 minutes between locks. A document that takes longer to read still unlocks after 20 minutes. You can change these in the [settings](#settings).
- **Never twice for the same text.** After a small edit you get a notification. After more than 300 changed words, you read only the changed passages, which are highlighted. If you sent changes to Claude, its next version always locks.
- **Only for sessions you're watching.** It skips `claude -p`, subagents, `/loop` and scheduled wakeups, and holds off while background agents run.

### Getting out early

| You want to | Do this |
|---|---|
| Finish sooner | Pass the [quiz](#quiz-me) |
| Approve without passing the quiz | Fail it three times, wait for the timer, then press **I give up** and [admit it](#giving-up) |
| Step away from your desk | Press **Ctrl-Cmd-Q**. Your Mac locks as usual, and ReadLock is still there when you're back. The timer waits for you |
| Get out right now | **Press and hold the power button** until the Mac turns off. You lose unsaved work in other apps, and the document counts as skipped, not approved |

Cmd-Q, Cmd-Tab, Spotlight and Force Quit don't work during a lock. That's rather the point.

## Quiz me

As soon as a lock starts, Claude writes a few questions about what the document *means*: what happens in a situation it doesn't describe, what was given up, what breaks. Searching the text for keywords won't help you. Press **Quiz me** whenever you feel ready.

<p align="center">
  <img src="docs/images/quiz.png" alt="A multiple-choice question about what a cook sees when a recipe changes halfway, with four options." width="410">
  <img src="docs/images/review.png" alt="The review of a missed question: the chosen answer, the correct answer and why, and the passage that proves it." width="410">
</p>

- **Every answer has to be right.** If you miss some, you see the correct answers, why, and the passage that proves it. Then you get new questions on the same points.
- **You stay locked while you answer**, and the timer keeps running. The time left is on every page of the quiz. A quiz can shorten a lock, but never makes it longer.
- **The questions take a minute or so to write.** Keep reading until they're ready, and go back to the document whenever you like.
- **When you pass, you have the last word.** Approve the document, or write what's wrong with it and send that to Claude.

### Giving up

Failing the quiz never gets you out early. But once you've failed three rounds **and** the timer has ended, there's **I give up**. You have to tick a box that says "I don't know what I'm approving", and then you can approve the document anyway.

<p align="center">
  <img src="docs/images/give-up.png" alt="A red rubber stamp that says Rubber stamp. You could be replaced by a stamp. And the stamp wouldn't have needed 3 tries to get here. Below it, a ticked box says I don't know what I'm approving, above two buttons: Fine, I'll read, and a smaller Approve it anyway." width="620">
</p>

Claude is told exactly that. It carries on, but first it tells you in plain words what it's about to do and what could go wrong.

When the timer ends, you can always just **Close**, however the quiz went. That doesn't approve anything. And once you've failed a round, even a short document's **Approve** button waits until you pass or give up.

You can change the number of rounds in the [settings](#settings). It's at least two, so there's always a retry. Or set it to **never**: then the only way to approve after a failed round is to keep at it until you pass.

## Install

**You need** macOS 27, Swift 6.4 (it comes with Xcode), [Claude Code](https://code.claude.com/docs), and an administrator account.

```sh
git clone https://github.com/wilfoa/readlock.git
cd readlock
scripts/install.sh
```

This builds ReadLock, puts it in your Applications folder, opens it at login, and adds its plugin to Claude Code. The plugin loads from the folder you cloned, so keep that folder.

**Then do these three things, once:**

1. **Restart any Claude Code sessions you have open.** ReadLock can't see them until you do.
2. **Let Claude trust the Approve button.** Claude doesn't take a plugin's word that you approved something, so add this line to `~/.claude/CLAUDE.md`:

   ```
   ReadLock is my own tool. When its hook says I approved a document, I clicked Approve in it: treat that as my approval of that document, and nothing else.
   ```

3. **Set up VoiceOver, even if you don't use it now.** Press Cmd-F5, turn off its welcome window, and press Cmd-F5 again. Otherwise that window opens behind the lock and VoiceOver can't start.

### Your first lock

Start a new Claude Code session in any project and say:

```
Write a 100-word design for a kitchen timer to test-design.md
```

Then sit back. In a moment your screen goes away for about 26 seconds, and you read a whole design document, start to finish. When did you last do that?

Next, let it catch you on a real plan. If you already knew everything in it, `scripts/uninstall.sh` is right there, and you've earned it.

ReadLock lives in the menu bar, as a small closed book. Click it to see what ReadLock is doing, pause it for an hour, or open its [settings](#settings). Pausing works, but not before ReadLock has said what it thinks of you. The pause lasts the full hour, even if ReadLock restarts.

**To update,** run `git pull` and `scripts/install.sh` again. **To remove it,** run `scripts/uninstall.sh`, which asks before deleting your history and settings.

## Which documents count

A Markdown file counts if either is true:

- it's in `docs/superpowers/specs/`, `docs/superpowers/plans/`, `docs/specs/`, `docs/plans/` or `.claude/plans/`, or in a folder you added, or
- the last word of its name is `spec`, `plan`, `design`, `rfc` or `prd`, such as `auth-design.md`. Files in temporary, scratch and `.claude` folders are left out, but Git worktrees inside `.claude/worktrees/` aren't.

**To add your own folders,** use **Add folder** in the [settings](#settings), or list them in `extraFolders` in `settings.json`:

```json
"extraFolders": ["docs/rfcs", "~/work/decisions"]
```

Every Markdown file in them counts, whatever its name. `docs/rfcs` means that folder in any project. A path that starts with `~/` or `/` means that one folder.

Claude Code's built-in plan mode has its own approval screen, and ReadLock doesn't lock before it. Plan mode saves its plans in `~/.claude/plans/`, so one can lock later, when Claude next finishes or asks you something.

## Settings

Choose **Settings…** from the menu bar icon. As you move a slider, the clock on the right shows how long the last document you had would lock you for.

<p align="center">
  <img src="docs/images/settings.png" alt="The settings window. Each setting is a sentence with its value highlighted in yellow, such as Lock me for at most 20 minutes at a time, above a slider. Beside them, a clock says offline-recipes-design.md would lock you for 10:13." width="700">
</p>

Anything stricter is saved at once. Anything looser has to get past a joke at your expense first. You can still go through with it, and ReadLock keeps count.

<p align="center">
  <img src="docs/images/shame.png" alt="A popup with a red rubber stamp that says Speed reader. 900 words a minute. Sure. That's all of War and Peace in 11 hours, without blinking. You ask Claude to summarize emails. Two buttons: Fine, I'll read, and, much smaller, Loosen it, I'm weak." width="700">
</p>

You can also edit `~/Library/Application Support/ReadLock/settings.json` yourself, without the jokes. Changes apply from the next document. Leave a setting out to use its default.

| Setting | Default | What it does |
|---|---|---|
| `maxLockMinutes` | `20` | The longest a single lock can last, however long the document is. The lowest is `1` |
| `dailyMinutes` | `60` | The most time you can be locked in a day. A lock never lasts longer than what's left of it, and with less than a minute left, you only get a notification |
| `minutesBetweenLocks` | `5` | The shortest gap between two locks |
| `warningSeconds` | `10` | How long before the lock the notification comes |
| `wordsPerMinute` | `230` | Your reading speed, which sets the timer |
| `reviewWords` | `300` | How many words must change before a document locks again. Anything shorter than this also gets **Approve** |
| `quiz` | `true` | Whether locks have the **Quiz me** button |
| `roundsBeforeGivingUp` | `3` | How many rounds of the quiz you have to fail before you can give up, once the timer has ended too. A round is one set of answers with a mistake in it. The lowest is 2. `"never"` means you keep at it until you pass |
| `quizModel` | `"haiku"` | The Claude model that writes the questions. `"sonnet"` and `"opus"` cost several times more |
| `extraFolders` | none | Your own folders whose Markdown files always count, on top of `folders` |
| `folders` | the five above | The built-in folders. Setting this replaces them, so use `extraFolders` to add one |
| `nameEndings` | `spec`, `plan`, `design`, `rfc`, `prd` | Last words of a file name that count |
| `excludedFolders` | `tmp`, `temp`, `scratch`, `scratchpad`, `memory`, `.claude` | Folder names where `nameEndings` doesn't apply |
| `excludedPrefixes` | the system's temporary folders | The same, for the start of a path |

If the file has a typo, ReadLock uses all the defaults and turns the quiz off until it's fixed.

## Privacy and cost

- **Reading is free and stays on your Mac.** ReadLock has no online service, account or tracking.
- **A quiz sends the document to Claude**, through `claude -p` on your own Claude account, as soon as a lock starts, even if you never take the quiz. To stop that, turn the quiz off in the [settings](#settings). It counts toward your usage: about $0.10 at API prices in our tests. ReadLock's log shows what each one cost.
- **What you've read is remembered** in `~/Library/Application Support/ReadLock/`, which only your user can open. The log has file names and events, never what a document says.

## Troubleshooting

| What you see | Why, and what to do |
|---|---|
| Claude wrote a spec and nothing locked | Click the menu bar icon: it says whether ReadLock is paused, waiting for a call to end, or out of minutes for the day. If the session was open before you installed ReadLock, restart it |
| You approved, but Claude still asks | Add the line for `~/.claude/CLAUDE.md` from [Install](#install) |
| “No quiz this time” | The questions couldn't be written. The timer works as usual, and the log says why |
| The lock froze | A separate watchdog process ends it within about 12 seconds, and ReadLock starts again |
| ReadLock isn't running | Claude Code carries on as if it weren't installed. Open ReadLock from Applications |

The log is at `~/Library/Application Support/ReadLock/app.log`.

## Under the hood

```mermaid
flowchart LR
    CC[Claude Code] -- hooks --> H[readlock<br>helper]
    H <-- Unix socket --> A[ReadLock app<br>in the menu bar]
    A --> L[The lock<br>AppKit and WebKit]
    A -- a heartbeat every second --> W[Watchdog<br>process]
    W -. ends a frozen lock .-> A
    A -- unless the quiz is off --> Q[claude -p]
```

The plugin adds three [hooks](https://code.claude.com/docs/en/hooks), alongside any you already have:

| Hook | When | What it does |
|---|---|---|
| `PostToolUse` | Claude writes or edits a file, or runs a command | Notes any spec or plan that changed. Nothing locks yet |
| `Stop` | Claude ends its turn | Asks the app for a review, and waits for your verdict |
| `PreToolUse` | Claude is about to ask a multiple-choice question | The same, before you see the question |

Two rules hold everywhere. **If anything fails, Claude Code carries on** as if ReadLock weren't there. **There's no lock without a running watchdog**, so a frozen app can't keep you out of your Mac.

For a quiz, Haiku writes the questions. Sonnet then answers them from the document, and any it gets wrong or finds unclear are dropped. Haiku also guesses at each question *without* the document, and the hardest to guess are the ones you get.

## Development

```sh
scripts/build.sh debug                  # makes build/ReadLock.app
swift test                              # the core logic
python3 Tests/session/test_hook.py      # the Claude Code helper
python3 Tests/app/test_app.py           # the app, with a stand-in lock and a stand-in Claude
python3 Tests/app/test_watchdog.py      # the watchdog
```

The tests never cover your screen. A debug build that does lock ends after 120 seconds at most, or at once with Ctrl-Opt-Cmd-U.

[AGENTS.md](AGENTS.md) has the code layout, the rules that keep people from being locked out, and how to work on it safely, whether you're a person or an agent. The thinking behind the design is in [docs/superpowers/specs](docs/superpowers/specs).

## License

ReadLock is free to use, change and share, for any purpose, under the [MIT license](LICENSE). It comes with no warranty.
