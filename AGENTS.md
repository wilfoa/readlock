# AGENTS.md

ReadLock is a macOS menu bar app and a Claude Code plugin. When Claude Code finishes a spec or plan, it locks the Mac with the document on screen until the reading time is up or the person passes a quiz. [README.md](README.md) describes what it does for the person using it. This file is for whoever changes the code.

## Safety first

This app can lock a person out of their own computer. These rules come before everything else.

- **Never start a real lock without the person's OK, each time.** Running `ReadLockApp` with no arguments, or with `--hang`, can cover every screen. The modes under [Running the app](#running-the-app) don't.
- **Never run `scripts/install.sh` or `scripts/uninstall.sh` without the person's OK.** They change the app in use, the login item and the Claude Code settings. An installed release has no debug way out.
- **Set `READLOCK_HOME` to a temporary folder** for anything you run by hand. Otherwise you use the person's real settings and history.
- **Stop only processes you started, by process ID.** Never `pkill` or `killall`: other copies may be running.
- **Never print, log or commit the text of someone's documents.** The log gets file names and events only.
- **Never commit `spikes/questions/out/` or `spikes/quiz/out/`.** They can hold private documents and are git-ignored.

## Rules the code must keep

- **No lock without a running watchdog.** If it doesn't start, don't lock. If it stops, end the lock.
- **If anything fails, Claude Code carries on.** `readlock hook` always exits 0, and prints nothing when something went wrong.
- **The page asks, the app decides.** `reader.js` only sends messages. Time, answers and verdicts are checked in Swift, and the right answers aren't sent to the page before the person has answered.
- **The timer always ends the lock.** A quiz can shorten a lock and must never lengthen it: **Close** works when the time is up, however the quiz went.
- **Failing the quiz never ends a lock early.** Giving up needs both the end of the timer and `roundsBeforeGivingUp` failed rounds, which is never less than 2, and can be `never`.
- **No lock is longer than `maxLockMinutes`, or than what's left of `dailyMinutes`.**
- **Claude is called only for a lock that's on screen, and never with `quiz` off.** The questions are written as soon as the lock starts, and stopped when it ends. Those calls cost the person money. They run with hooks off, so ReadLock can't trigger itself.
- **An unknown or mistyped option must exit with an error,** never fall through to a real lock.

## Setup

You need macOS 27, Swift 6.4 (Xcode) and Python 3. The Python tests use only the standard library. The one Swift dependency, `swift-markdown`, is pinned in `Package.swift`.

```sh
scripts/build.sh debug      # makes build/ReadLock.app and prints its path
```

## Tests

```sh
scripts/build.sh debug                  # first: the Python tests use this build
swift test                              # core logic, seconds
python3 Tests/session/test_hook.py      # the hook helper, seconds
python3 Tests/app/test_watchdog.py      # the watchdog, about 35 seconds
python3 Tests/app/test_app.py           # the app, about 2.5 minutes
```

- **Run all of them before you commit.** After the build, they can run at the same time.
- **Run one app test** with `python3 Tests/app/test_app.py App.test_only_one_copy_runs`.
- **Rebuild after every change, and after `install.sh`,** which leaves a release build in `build/`. The `--check-…` modes and some test settings exist only in debug builds.
- **One test is skipped while a microphone or camera is in use.** That's expected.
- **No test covers the screen or calls the real Claude.** `Tests/app/fake_claude.py` stands in for it.
- What only a person can check, such as real locks and VoiceOver, is in [docs/checklist.md](docs/checklist.md). Record the result and date there.

Write the test first and watch it fail. For a bug, reproduce it in a test before you fix it.

## Running the app

The program is `build/ReadLock.app/Contents/MacOS/ReadLockApp`.

| Arguments | What it does |
|---|---|
| `--page <file>...` | Prints the reading screen as HTML, to open in a browser |
| `--check-page <seconds> <file>...` | Loads the reading screen in a hidden window and prints what it did, as JSON |
| `--check-quiz <seconds> <scenario> <file>...` | Plays a quiz in a hidden window. The scenarios are `approve`, `changes`, `fresh`, `giveup`, `late`, `never`, `wait` and `write` |
| `--check-settings` | Uses the settings window and the pause popup in a hidden window, and prints what happened, as JSON. It changes settings, so it needs `READLOCK_HOME` and `READLOCK_NOTIFY_LOG` |
| `--check-watchdog` | Starts and stops a watchdog, and checks that the app survives |
| `--busy` | Says whether a microphone or camera is in use |
| `--auto <none\|approved\|blind\|changes> <seconds> [note]` | Runs the app with a stand-in lock that ends by itself |
| `--window` | Runs the app with the lock's content in an ordinary window |

`--check-quiz` calls the real Claude, and costs money, unless `READLOCK_CLAUDE` points to `Tests/app/fake_claude.py`. So does every lock under `--auto` and `--window`, unless `quiz` is off. All scenarios except `write` need the stand-in.

These environment variables help in tests:

| Variable | What it does |
|---|---|
| `READLOCK_HOME` | Where settings, history and the log go |
| `READLOCK_CLAUDE` | The `claude` program to use |
| `READLOCK_NOTIFY_LOG` | A file that collects notifications instead of showing them |
| `READLOCK_FAKE_CALL` | `microphone` to pretend a call is on, empty for none |
| `READLOCK_FAKE_AWAY` | `1` to pretend the Mac is locked, `0` that it isn't |
| `READLOCK_PICTURES` | A folder where `--check-quiz` and `--check-settings` save pictures of the page |

## Where things are

| Path | What's there |
|---|---|
| `Sources/ReadLockCore/` | All the logic that doesn't need a screen. Most changes and tests belong here |
| `Sources/ReadLockApp/` | The menu bar app: the lock windows, the reading screen, notifications and calls to Claude |
| `Sources/ReadLockApp/Resources/` | The reading screen (`reader.html`, `.css`, `.js`), the settings window and its popup (`settings.html`, `.css`, `.js`), the rubber stamp they share (`stamp.css`), and the prompt that writes questions |
| `Sources/readlock/` | The small helper that the hooks run |
| `Sources/readlock-watchdog/` | The process that ends a frozen lock |
| `plugin/`, `.claude-plugin/` | The Claude Code plugin and its marketplace file |
| `Tests/` | Swift tests for the core, Python tests for the built programs |
| `docs/superpowers/` | Designs and build plans. They record why, and can be behind the code |
| `spikes/` | Early experiments, kept as a record. The app doesn't use them |

Good places to start:

- `Coordinator.swift` decides when to warn and lock. It has no clock: every event says what time it is.
- `Hook.swift` and `HookRunner.swift` decide which sessions and documents count.
- `Quiz.swift` holds the quiz's rules, and `QuizWriter.swift` has the questions written and checked.
- `Shame.swift` decides which changes to the settings are looser, and holds the jokes. `ChangingSettings.swift` checks and saves them.
- `AppModel.swift` connects everything in the app. `Lock.swift` is the real lock.

One review, from start to finish:

1. The `PostToolUse` hook notes a changed spec or plan in the session's notes file.
2. The `Stop` or `PreToolUse` hook sends the noted documents to the app over a Unix socket, and waits.
3. The app compares them with its history, and `Coordinator` decides when to warn and lock.
4. The lock ends with a verdict: `none`, `approved`, `blind` (approved after giving up on the quiz) or `changes`.
5. The helper turns the verdict into the hook's output, and Claude Code carries on.

## Conventions

- **Keep it small.** Change what the task needs, prefer what's already there, and don't add dependencies.
- **Put logic in `ReadLockCore`** and pass in the time and the environment, so it can be tested without a screen.
- **Swift 6 strict concurrency is on.** UI code is `@MainActor`. Waiting on a process gets its own thread.
- **Comments say why,** in plain sentences, and only where the code can't.
- **Text people see is short and plain,** and says what to do next. Call the user "you".
- **Everything on the lock works with the keyboard and VoiceOver.** During a lock, there's nothing else to fall back on.
- **A new setting** needs a default in `Settings.swift`, a line in its decoder, a test, a row in the README, and a place in the settings window. If it can make ReadLock looser, it needs jokes in `Shame.swift` too.
- **Jokes are about not reading,** never about who the person is, and the popup always says plainly what will change.
- **Treat documents as untrusted.** Their HTML and links are shown as plain text on the reading screen.

## Commits

- Start the message with `feat:`, `fix:`, `docs:`, `spike:` or `chore:`, then say what changed for the person using it.
- Keep one change per commit, with its tests and any README changes.
- Don't push, merge or rewrite history unless you're asked to.
