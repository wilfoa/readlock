#!/bin/bash
cd "$(dirname "$0")" || exit 1
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi; }
export SPIKE_DIR; SPIKE_DIR=$(mktemp -d)

echo '{"stop_hook_active":false,"n":1}' | ./wait.sh Stop > "$SPIKE_DIR/out" & pid=$!
for _ in $(seq 50); do [ -e "$SPIKE_DIR/in-Stop.json" ] && break; sleep 0.1; done
check "the input is saved" "$(jq -r .n "$SPIKE_DIR/in-Stop.json" 2>/dev/null)" 1
check "its pid is recorded" "$(cat "$SPIKE_DIR/pid-Stop" 2>/dev/null)" "$pid"
check "it is still waiting" "$(kill -0 $pid 2>/dev/null && echo waiting)" waiting
echo '{"decision":"block"}' > "$SPIKE_DIR/tmp" && mv "$SPIKE_DIR/tmp" "$SPIKE_DIR/answer-Stop.json"
wait $pid; check "it exits cleanly" "$?" 0
check "its pid is forgotten: drive.exp kills what is listed" "$([ -e "$SPIKE_DIR/pid-Stop" ] && echo listed)" ""
check "it prints the answer" "$(cat "$SPIKE_DIR/out")" '{"decision":"block"}'
check "start and end are logged" "$(awk '{print $3}' "$SPIKE_DIR/wait.log" 2>/dev/null | paste -sd, -)" start,end

out=$(echo '{}' | perl -e 'alarm 3; exec @ARGV' ./wait.sh Stop); check "an event is held only once" "$?:$out" "0:"
check "the input of a passed event is kept" "$(cat "$SPIKE_DIR/in-Stop.passed.json" 2>/dev/null)" "{}"
rm -rf "${SPIKE_DIR:?}"; mkdir "$SPIKE_DIR"
out=$(echo '{"stop_hook_active":true}' | perl -e 'alarm 3; exec @ARGV' ./wait.sh Stop)
check "a continued turn is let through" "$?:$out" "0:"
check "a continued turn is logged" "$(grep -c 'Stop continued' "$SPIKE_DIR/wait.log" 2>/dev/null)" 1

echo '{}' | ./wait.sh PreToolUse > /dev/null & pid=$!
for _ in $(seq 50); do [ -e "$SPIKE_DIR/in-PreToolUse.json" ] && break; sleep 0.1; done
kill -TERM $pid 2>/dev/null; wait $pid
check "a signal is logged" "$(grep -c 'PreToolUse signal-TERM' "$SPIKE_DIR/wait.log" 2>/dev/null)" 1

# Claude can ask two questions at once. One answer must not leave the other hook waiting for a day.
rm -rf "${SPIKE_DIR:?}"; mkdir "$SPIKE_DIR"; held=()
for n in 1 2; do
  echo '{}' | perl -e 'alarm 8; exec @ARGV' ./wait.sh PreToolUse > "$SPIKE_DIR/out$n" 2>/dev/null & held+=($!)
  for _ in $(seq 50); do [ "$(grep -c start "$SPIKE_DIR/wait.log" 2>/dev/null)" = $n ] && break; sleep 0.1; done
  sleep 0.2   # so the two don't look for the answer at the same moment
done
echo '{"n":1}' > "$SPIKE_DIR/tmp" && mv "$SPIKE_DIR/tmp" "$SPIKE_DIR/answer-PreToolUse.json"
wait "${held[0]}"; first=$?; wait "${held[1]}"
check "two held at once: one gets the answer, the other is let through" "$first:$?:$(cat "$SPIKE_DIR"/out[12])" '0:0:{"n":1}'

out=$(unset SPIKE_DIR; echo '{}' | ./wait.sh Stop); check "without a test folder it never blocks" "$?:$out" "0:"
rm -rf "${SPIKE_DIR:?}"

# The session driver, with a stand-in claude that only notes it was started.
t=$(mktemp -d) || exit 1; mkdir "$t/bin" "$t/used"; echo '{}' > "$t/used/in-Stop.json"
printf '%s\n' '#!/bin/bash' 'echo > "$STARTED"' > "$t/bin/claude"; chmod +x "$t/bin/claude"
drive() { STARTED=$t/started PATH=$t/bin:$PATH ./drive.exp "$t/$1" "${2-stop}" "${3-1}" > /dev/null 2>&1; echo "$?:$([ -e "$t/started" ] && echo started)"; }
check "a used test folder is refused: its old files would pass" "$(drive used)" "2:"
check "an unknown scenario stops before Claude starts" "$(drive typo ask_deny)" "2:"
check "a missing hold time stops before Claude starts" "$(drive typo stop "")" "2:"
check "a new test folder goes ahead" "$(drive new)" "1:started"
rm -rf "${t:?}"
[ $fail = 0 ] && echo "all hook tests passed"; exit $fail
