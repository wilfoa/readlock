#!/bin/bash
# Safety-net tests. Nothing here touches the screen.
cd "$(dirname "$0")" || exit 1
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi; }

out=$(./run.sh --dry-run 121 2>&1); check "121 seconds is rejected" "$?" 2
out=$(./run.sh --dry-run abc 2>&1); check "a non-number is rejected" "$?" 2
check "defaults are 60 and 10" "$(./run.sh --dry-run 2>&1)" "seconds=60 delay=10 hang=0"
check "arguments are passed on" "$(./run.sh --dry-run --hang 30 5 2>&1)" "seconds=30 delay=5 hang=1"
check "leading zeros don't make a number octal" "$(./run.sh --dry-run 08 09 2>&1)" "seconds=8 delay=9 hang=0"
out=$(./run.sh --dry-run 5 0 2>&1); check "no delay is rejected: the watchdog couldn't be ready" "$?" 2

# A process that ignores polite signals must still die on time.
bash -c 'trap "" TERM INT HUP; for _ in $(seq 40); do sleep 0.2; done' & victim=$!   # ends by itself, in case the watchdog is broken
start=$(date +%s)
./watchdog.sh "$victim" 2 bash
wait "$victim" 2>/dev/null; code=$?
check "the watchdog force-kills a stuck process" "$code" 137
took=$(( $(date +%s) - start )); check "it does so on time" "$([ $took -ge 2 ] && [ $took -le 4 ] && echo yes)" yes

# One failed ps call doesn't mean the app has gone.
t=$(mktemp -d) || exit 1
printf '%s\n' '#!/bin/bash' 'echo >> "$0.calls"; [ "$(grep -c "" "$0.calls")" = 3 ] && exit 1' 'exec /bin/ps "$@"' > "$t/ps"; chmod +x "$t/ps"
sleep 6 & victim=$!
PATH=$t:$PATH ./watchdog.sh "$victim" 2 sleep
wait "$victim" 2>/dev/null; check "a failed ps call doesn't end the watch" "$?" 137
rm -rf "${t:?}"

# If the watchdog itself stops, the app must go too, or nothing could free the screen.
t=$(mktemp -d) || exit 1
sleep 6 & victim=$!
./watchdog.sh "$victim" 20 sleep "$t/armed" & dog=$!
for _ in $(seq 50); do [ -s "$t/armed" ] && break; sleep 0.1; done
kill "$dog"; wait "$victim" 2>/dev/null; check "stopping the watchdog stops the app" "$?" 137
echo 'sleep() { ulimit -u 1; }' > "$t/env"   # from its first pause on, the watchdog can't start any command
sleep 6 & victim=$!
BASH_ENV=$t/env ./watchdog.sh "$victim" 20 sleep 2>/dev/null
wait "$victim" 2>/dev/null; check "a watchdog that can't start commands still stops the app" "$?" 137

# Cancelling during the delay, in a copy of this folder. Stand-ins for open and the app, so nothing can lock.
mkdir -p "$t/bin" "$t/c/build/ReadLockSpike.app/Contents/MacOS"; cp run.sh watchdog.sh repeat.sh "$t/c/"
: > "$t/c/main.swift"; : > "$t/c/build/ReadLockSpike.app/Contents/MacOS/readlock-spike"; chmod +x "$t/c/build/ReadLockSpike.app/Contents/MacOS/readlock-spike"
printf '%s\n' '#!/bin/bash' '(exec -a readlock-spike sleep 20) > /dev/null 2>&1 &' 'echo $! > "$9"; echo >> "$OPENED"' > "$t/bin/open"; chmod +x "$t/bin/open"
cancel() {   # usage: cancel <script> [argument...]   Ctrl-C for the script and what it started, as a terminal sends it
  rm -f "$t/c/build/armed" "$t/opened"
  OPENED=$t/opened PATH=$t/bin:$PATH perl -e '$SIG{INT} = "DEFAULT"; setpgrp; exec @ARGV' "$t/c/$1" "${@:2}" > /dev/null 2>&1 & job=$!
  for _ in $(seq 50); do [ -s "$t/c/build/armed" ] && break; sleep 0.1; done
  kill -INT -- "-$job"; wait "$job" 2>/dev/null
  app=$(cat "$t/c/build/pid"); for _ in $(seq 10); do kill -0 "$app" 2>/dev/null || break; sleep 0.1; done
  kill -9 "$app" 2>/dev/null && echo "the app is still running"
  echo "started $(grep -c '' "$t/opened")"
}
check "Ctrl-C during the delay cancels the lock" "$(cancel run.sh 5 30)" "started 1"
check "Ctrl-C during repeat.sh cancels the other locks too" "$(cancel repeat.sh)" "started 1"

# Runs that never locked must not drop out of the count.
printf '%s\n' '#!/bin/bash' '[ "$1" = --build ] && exit' 'n=$(grep -c "" lock.log 2>/dev/null)' \
  '[ "${n:-0}" -lt 14 ] && printf "%s\n" "{\"event\":\"lock\",\"front\":\"x\"}" "{\"event\":\"focus\",\"ms\":60,\"call\":\"activate\"}" >> lock.log || echo "{\"event\":\"refused\"}" >> lock.log' > "$t/c/run.sh"
check "runs that never locked are counted" "$("$t/c/repeat.sh" 2>/dev/null | tail -1)" "within 1 second: 7 of 10, 3 never locked"
rm -rf "${t:?}"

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
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"focus","call":"activate","ms":50,"t":100.05}' '{"event":"unlock","t":160}' > "$t/log"
check "a clean run says so" "$(./try.sh --report "$t/log" 2>/dev/null)" "never lost focus"
check "the log can be relative to the caller's folder" "$(here=$PWD; cd "$t" && "$here/try.sh" --report log 2>/dev/null)" "never lost focus"
echo '{"event":"refused","why":"watchdog not armed","t":100}' > "$t/log"
check "a run that never locked isn't a clean run" "$(./try.sh --report "$t/log" 2>/dev/null)" "the app never locked, so this run shows nothing"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"active":false,"locked":true,"t":101}' '{"event":"unlock","t":160}' > "$t/log"
check "a run that never got focus isn't a clean run" "$(./try.sh --report "$t/log" 2>/dev/null)" "the app never got focus"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"active":true,"locked":true,"t":101}' '{"event":"unlock","t":160}' > "$t/log"
check "an app that already had focus did get it" "$(./try.sh --report "$t/log" 2>/dev/null)" "never lost focus"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"focus","call":"activate","ms":50,"t":100.05}' '{"active":true,"locked":true,"t":130}' > "$t/log"
check "a run that was cut short says so" "$(./try.sh --report "$t/log" 2>/dev/null | paste -sd'|' -)" "the app stopped after 30 s without unlocking, so this covers only that long|never lost focus"
check "a missing log isn't a clean run" "$(./try.sh --report "$t/none" 2>/dev/null; echo "exit $?")" "exit 1"
printf '%s\n' '{"event":"lock","front":"x","t":100}' '{"event":"focus","call":"activate","ms":50,"t":100.05}' '{"event":"key","keys":"ctrl+cmd+q","t":130}' \
  '{"event":"key","keys":"cmd+w","t":140}' '{"event":"unlock","t":160}' > "$t/log"
check "the report lists shortcuts that reached the app" "$(./try.sh --report "$t/log" 2>/dev/null | paste -sd'|' -)" "never lost focus|ctrl+cmd+q reached the app after 30 s|cmd+w reached the app after 40 s"
rm -rf "${t:?}"

# Without a watchdog the app must refuse to lock.
./run.sh --build; check "the app builds" "$?" 0
bin=build/ReadLockSpike.app/Contents/MacOS/readlock-spike
t=$(mktemp -d)
$bin 5 0 0 "$t/log" "$t/pid" "$t/armed"
check "it refuses to lock without a watchdog" "$?:$(jq -r .event "$t/log" | paste -sd, -)" "3:refused"
rm -rf "${t:?}"
[ $fail = 0 ] && echo "all lock tests passed"; exit $fail
