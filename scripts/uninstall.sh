#!/bin/sh
# Removes ReadLock: the plugin, the login item and the app. Asks before deleting its history and settings.
set -u
label=local.readlock.ReadLock
data="$HOME/Library/Application Support/ReadLock"

claude plugin uninstall readlock@readlock >/dev/null 2>&1 && echo "Removed the Claude Code plugin."
claude plugin marketplace remove readlock >/dev/null 2>&1
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
pkill -TERM -x ReadLockApp 2>/dev/null && sleep 1
rm -f "$HOME/Library/LaunchAgents/$label.plist"
rm -rf /Applications/ReadLock.app "$HOME/Applications/ReadLock.app"        # the second is where it used to go
echo "Removed the app and its login item."

if [ -d "$data" ]; then
  printf "Also delete ReadLock's history and settings in %s? [y/N] " "$data"
  answer=n
  [ -t 0 ] && read -r answer
  case "$answer" in
    y|Y|yes) rm -rf "$data"; echo "Deleted." ;;
    *) echo "Kept." ;;
  esac
fi
