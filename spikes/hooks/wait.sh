#!/bin/bash
# usage: wait.sh <event>   Holds Claude Code until an answer file appears. Each event is held once per test folder.
[ -n "${SPIKE_DIR:-}" ] && [ -d "$SPIKE_DIR" ] || exit 0
event=$1 input=$(cat)
log() { echo "$(date +%s) $event $1" >> "$SPIKE_DIR/wait.log"; }
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = true ] && { log continued; exit 0; }
[ -e "$SPIKE_DIR/used-$event.json" ] && { printf '%s' "$input" > "$SPIKE_DIR/in-$event.passed.json"; log passed; exit 0; }
for s in TERM INT HUP; do trap "log signal-$s; exit 0" $s; done
log start
echo $$ > "$SPIKE_DIR/pid-$event"
printf '%s' "$input" > "$SPIKE_DIR/in-$event.tmp" && mv "$SPIKE_DIR/in-$event.tmp" "$SPIKE_DIR/in-$event.json"
until [ -e "$SPIKE_DIR/answer-$event.json" ]; do sleep 0.5; done
mv "$SPIKE_DIR/answer-$event.json" "$SPIKE_DIR/used-$event.json"
log end
cat "$SPIKE_DIR/used-$event.json"
