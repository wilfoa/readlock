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

# Without a watchdog the app must refuse to lock.
./run.sh --build; check "the app builds" "$?" 0
t=$(mktemp -d)
build/ReadLockSpike.app/Contents/MacOS/readlock-spike 5 0 0 "$t/log" "$t/pid" "$t/armed"
check "it refuses to lock without a watchdog" "$?:$(jq -r .event "$t/log" | paste -sd, -)" "3:refused"
rm -rf "${t:?}"
[ $fail = 0 ] && echo "all lock tests passed"; exit $fail
