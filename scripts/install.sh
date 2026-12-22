#!/bin/sh
# Installs ReadLock: builds a release, copies it to /Applications, opens it at login,
# and adds the Claude Code plugin. Run it again to update.
set -eu
cd "$(dirname "$0")/.."
label=local.readlock.ReadLock
dest=/Applications/ReadLock.app
agent="$HOME/Library/LaunchAgents/$label.plist"

[ -w /Applications ] || { echo "Your account can't add apps to /Applications. Run this from an administrator account."; exit 1; }

echo "Building a release..."
app=$(scripts/build.sh release)

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
pkill -TERM -x ReadLockApp 2>/dev/null && sleep 1 || true
mkdir -p "$HOME/Library/LaunchAgents"
rm -rf "$dest" "$HOME/Applications/ReadLock.app"        # the second is where it used to go
cp -R "$app" "$dest"
echo "Copied to $dest"

# Opens at login, and comes back if it crashes or its watchdog stops it. Quitting from the menu keeps it closed.
cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$dest/Contents/MacOS/ReadLockApp</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$agent"
echo "ReadLock is running, and opens at login."

claude plugin marketplace add "$PWD" >/dev/null 2>&1 || claude plugin marketplace update readlock >/dev/null
claude plugin install readlock@readlock --scope user
echo "The Claude Code plugin is installed. Sessions already open need a restart to use it."

cat <<'STEP'

One step for VoiceOver to work while ReadLock is up:
  1. Press Cmd-F5 to start VoiceOver.
  2. In its welcome window, turn off "Show this message again", then close it.
  3. Press Cmd-F5 again to stop VoiceOver.
STEP
cat <<'STEP'

And one for Approve to work: Claude doesn't take a plugin's word that you approved something, so tell it yourself.
Add this line to ~/.claude/CLAUDE.md:

  ReadLock is my own tool. When its hook says I approved a document, I clicked Approve in it: treat that as my approval of that document, and nothing else.

STEP
if [ -t 0 ]; then printf "Press Return when that's done. "; read -r _; fi
echo "ReadLock is installed."
