#!/bin/bash
# usage: run.sh [--dry-run] [--build] [--hang] [seconds=60] [delay=10]
cd "$(dirname "$0")" || exit 1
dry=0 hang=0 build=0
while :; do case "${1:-}" in --dry-run) dry=1 ;; --hang) hang=1 ;; --build) build=1 ;; *) break ;; esac; shift; done
seconds=${1:-60} delay=${2:-10}
for n in "$seconds" "$delay"; do case "$n" in ''|*[!0-9]*) echo "not a whole number: $n" >&2; exit 2 ;; esac; done
[ "$seconds" -le 120 ] && [ "$delay" -le 60 ] || { echo "at most 120 seconds locked and 60 seconds delay" >&2; exit 2; }
[ "$delay" -ge 1 ] || { echo "at least 1 second delay, so the watchdog is ready before the lock" >&2; exit 2; }
seconds=$((10#$seconds)) delay=$((10#$delay))   # or 08 would be read as octal
[ $dry = 1 ] && { echo "seconds=$seconds delay=$delay hang=$hang"; exit 0; }

app=build/ReadLockSpike.app bin=$app/Contents/MacOS/readlock-spike
if [ ! -x "$bin" ] || [ main.swift -nt "$bin" ]; then
  mkdir -p "$app/Contents/MacOS"
  cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.readlock.spike</string>
<key>CFBundleExecutable</key><string>readlock-spike</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
  swiftc -O main.swift -o "$bin" && codesign -s - --force "$app" 2>/dev/null || { echo "build failed" >&2; exit 1; }
fi
[ $build = 1 ] && exit 0

pidfile=$PWD/build/pid armed=$PWD/build/armed
rm -f "$pidfile" "$armed"
# -g: start in the background, so the app has to take focus by itself, as the real one will.
open -g -n "$app" --args "$seconds" "$delay" "$hang" "$PWD/lock.log" "$pidfile" "$armed"
for _ in $(seq 50); do [ -s "$pidfile" ] && break; sleep 0.1; done
[ -s "$pidfile" ] || { echo "the app did not start" >&2; exit 1; }
limit=$(( seconds + 15 )); [ $limit -gt 120 ] && limit=120
pid=$(cat "$pidfile")
# The app doesn't belong to this terminal, so without this it would still lock after Ctrl-C.
# Ends by the same signal, so that repeat.sh and try.sh stop too.
cancel() { kill -9 "$pid" 2>/dev/null; trap - "$1"; kill -s "$1" $$; }
for s in INT TERM HUP; do trap "cancel $s" $s; done
nohup ./watchdog.sh "$pid" $(( delay + limit )) readlock-spike "$armed" >/dev/null 2>&1 &
wait $!
