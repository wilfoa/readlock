# ReadLock

When Claude Code finishes a spec or a plan, ReadLock locks your Mac with the document on screen. It unlocks once you've had time to read it.

It's half a joke about approving documents nobody read, and fully meant for daily use.

## What happens

1. Claude writes a spec or a plan and ends its turn, or asks you a question.
2. A notification says ReadLock locks in 10 seconds.
3. Your screens are covered, and the document is on the main one. A timer counts down the time it takes to read it, at 230 words a minute.
4. When the timer ends, Close lets you go, and Claude carries on as usual. When there are fewer than 300 words to read, there is also Approve. It tells Claude you approved, so it continues on its own.

ReadLock doesn't lock you again for a document you've already read, unless it changed by more than 300 words. After a smaller change you get a notification instead. After a bigger one, you read only the changed passages, which are highlighted.

It never locks during a call (microphone or camera in use), more than once every 5 minutes, or for more than 60 minutes a day. It also skips Claude sessions you aren't watching: `claude -p`, subagents, background agents, scheduled wakeups and `/loop`.

### Getting out early

- **Ctrl-Cmd-Q** still locks your Mac. After you sign in again, ReadLock is still there.
- **Restart Mac** (bottom right) restarts it. Other apps can still ask about unsaved work. If the Mac is still up a minute later, the lock comes back.
- Turning the Mac off and on works too.

Nothing else ends a lock early, including Cmd-Q, Cmd-Tab and Force Quit.

## Install

You need macOS 27, Swift 6.4 and Claude Code.

```sh
scripts/install.sh
```

This builds ReadLock, copies it to `~/Applications`, opens it at login and installs the Claude Code plugin. Claude Code sessions that are already open need a restart before ReadLock can see them. At the end it asks you to start VoiceOver once and turn off its welcome window, so VoiceOver works while ReadLock is up.

Claude doesn't take a plugin's word that you approved something. For Approve to work, add this line to `~/.claude/CLAUDE.md`:

> ReadLock is my own tool. When its hook says I approved a document, I clicked Approve in it: treat that as my approval of that document, and nothing else.

To remove it, run `scripts/uninstall.sh`. It asks before deleting your history and settings.

## Which documents

These documents count:
- any Markdown file in `docs/superpowers/specs/` or `docs/superpowers/plans/`
- any Markdown file whose name ends in `spec`, `plan`, `design`, `rfc` or `prd`, such as `auth-design.md`

Files in temporary folders and in `.claude/` don't count.

## Settings

The menu bar icon (a closed book) shows what ReadLock is doing. It can pause ReadLock for an hour, or open the settings file at `~/Library/Application Support/ReadLock/settings.json`.

| Setting | Default | What it does |
|---|---|---|
| `wordsPerMinute` | 230 | The reading speed behind the timer |
| `reviewWords` | 300 | How big a change has to be before it locks again. Documents shorter than this get Approve |
| `dailyMinutes` | 60 | The most time ReadLock locks you in a day |
| `minutesBetweenLocks` | 5 | The shortest gap between two locks |
| `warningSeconds` | 10 | How long the notification comes before the lock |
| `folders` | the two above | Folders whose Markdown files count |
| `nameEndings` | spec, plan, design, rfc, prd | Name endings that count |
| `excludedFolders`, `excludedPrefixes` | temporary folders | Places that never count |

## Privacy

Documents stay on your Mac. ReadLock keeps what you've read in `~/Library/Application Support/ReadLock/`, which only your user can open. Its log records file names and events, never what the documents say.

## When something goes wrong

- If ReadLock isn't running, Claude Code carries on as if it weren't installed, and you get a notification at most once an hour.
- If a Claude session wrote a spec without ReadLock hearing about it, you get a notification. This usually means the session started before ReadLock was installed.
- If the app freezes during a lock, its watchdog ends the lock within 12 seconds and ReadLock restarts.
- `~/Library/Application Support/ReadLock/app.log` says what happened and when.

## Building and testing

```sh
swift test                              # the core
scripts/build.sh debug                  # build/ReadLock.app
python3 Tests/session/test_hook.py      # the Claude Code helper
python3 Tests/app/test_app.py           # the app, with a stand-in lock
python3 Tests/app/test_watchdog.py      # the watchdog
```

Debug builds end every lock after 120 seconds at most, and at once on Ctrl-Opt-Cmd-U. Release builds don't.
