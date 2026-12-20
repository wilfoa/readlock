#!/bin/bash
# usage: wait.sh <event>   Holds Claude Code until an answer file appears. Each event is held once per test folder.
[ -n "${SPIKE_DIR:-}" ] && [ -d "$SPIKE_DIR" ] || exit 0
event=$1 input=$(cat)
log() { echo "$(date +%s) $event $1" >> "$SPIKE_DIR/wait.log"; }
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = true ] && { log continued; exit 0; }
[ -e "$SPIKE_DIR/used-$event.json" ] && { printf '%s' "$input" > "$SPIKE_DIR/in-$event.passed.json"; log passed; exit 0; }
for s in TERM INT HUP; do trap "log signal-$s; exit 0" $s; done
trap 'rm -f "$SPIKE_DIR/pid-$event"' EXIT   # drive.exp kills this pid, which something else may have by then
log start
echo $$ > "$SPIKE_DIR/pid-$event"
printf '%s' "$input" > "$SPIKE_DIR/in-$event.tmp" && mv "$SPIKE_DIR/in-$event.tmp" "$SPIKE_DIR/in-$event.json"
# Only one hook can move the answer. Any other that was waiting for the same event is let through.
until mv "$SPIKE_DIR/answer-$event.json" "$SPIKE_DIR/used-$event.json" 2>/dev/null; do
  [ -e "$SPIKE_DIR/used-$event.json" ] && { printf '%s' "$input" > "$SPIKE_DIR/in-$event.passed.json"; log passed; exit 0; }
  sleep 0.5
done
log end
cat "$SPIKE_DIR/used-$event.json"
