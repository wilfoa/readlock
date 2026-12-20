#!/bin/bash
# Safety-net tests. Nothing here touches the screen.
cd "$(dirname "$0")" || exit 1
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi; }

out=$(./run.sh --dry-run 121 2>&1); check "121 seconds is rejected" "$?" 2
out=$(./run.sh --dry-run abc 2>&1); check "a non-number is rejected" "$?" 2
check "defaults are 60 and 10" "$(./run.sh --dry-run 2>&1)" "seconds=60 delay=10 hang=0"
check "arguments are passed on" "$(./run.sh --dry-run --hang 30 5 2>&1)" "seconds=30 delay=5 hang=1"

# A process that ignores polite signals must still die on time.
bash -c 'trap "" TERM INT HUP; while :; do sleep 0.2; done' & victim=$!
start=$(date +%s)
./watchdog.sh "$victim" 2 bash
for _ in $(seq 10); do kill -0 "$victim" 2>/dev/null || break; sleep 0.1; done   # a killed process can take a moment to go
if kill -0 "$victim" 2>/dev/null; then kill -9 "$victim"; wait "$victim" 2>/dev/null; code="survived"
else wait "$victim" 2>/dev/null; code=$?; fi
check "the watchdog force-kills a stuck process" "$code" 137
took=$(( $(date +%s) - start )); check "it does so on time" "$([ $took -ge 2 ] && [ $took -le 4 ] && echo yes)" yes

# If the app already quit, return early instead of waiting out the limit.
sleep 0.3 & gone=$!
start=$(date +%s); ./watchdog.sh "$gone" 20 sleep
check "it stops early when the app is gone" "$([ $(( $(date +%s) - start )) -le 3 ] && echo yes)" yes

# The pid may have been reused by something else: never kill the wrong process.
sleep 30 & other=$!
./watchdog.sh "$other" 1 readlock-spike
check "it leaves an unrelated process alone" "$(kill -0 "$other" 2>/dev/null && echo alive)" alive
kill "$other" 2>/dev/null

# The report must name who took the focus and for how long.
t=$(mktemp -d) || exit 1
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"focus","call":"activate","ms":50,"t":100.05}' \
  '{"event":"lost","to":"com.apple.finder","t":110}' '{"event":"focus","call":"activate","ms":400,"t":110.4}' \
  '{"event":"lost","to":"com.apple.dock","t":120}' '{"event":"unlock","t":160}' > "$t/log"
check "the report lists focus losses" "$(./try.sh --report "$t/log" 2>/dev/null | paste -sd'|' -)" "lost focus to com.apple.finder after 10 s, back in 400 ms|lost focus to com.apple.dock after 20 s, NOT back before unlocking"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"unlock","t":160}' > "$t/log"
check "a clean run says so" "$(./try.sh --report "$t/log" 2>/dev/null)" "never lost focus"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"key","keys":"ctrl+cmd+q","blocked":false,"t":130}' \
  '{"event":"key","keys":"cmd+w","blocked":true,"t":140}' '{"event":"unlock","t":160}' > "$t/log"
check "the report lists shortcuts that reached the app" "$(./try.sh --report "$t/log" 2>/dev/null | paste -sd'|' -)" "never lost focus|ctrl+cmd+q reached the app after 30 s, passed on|cmd+w reached the app after 40 s, blocked"
rm -rf "${t:?}"

# Without a watchdog the app must refuse to lock.
./run.sh --build; check "the app builds" "$?" 0
bin=build/ReadLockSpike.app/Contents/MacOS/readlock-spike

# Only shortcuts that could close or hide the lock are swallowed. Key codes, so the keyboard layout doesn't matter.
for k in "12 cmd" "13 cmd" "4 cmd" "46 cmd"; do check "blocked: $k" "$($bin --blocks $k 2>/dev/null)" blocked; done
for k in "12 ctrl cmd" "96 cmd" "48 cmd" "0 cmd"; do check "passed on: $k" "$($bin --blocks $k 2>/dev/null)" "passed on"; done
t=$(mktemp -d)
$bin 5 0 0 "$t/log" "$t/pid" "$t/armed"
check "it refuses to lock without a watchdog" "$?:$(jq -r .event "$t/log" | paste -sd, -)" "3:refused"
rm -rf "${t:?}"
[ $fail = 0 ] && echo "all lock tests passed"; exit $fail
