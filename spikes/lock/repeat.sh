#!/bin/bash
# Ten 5-second locks. Reports how long the app took to get focus each time.
cd "$(dirname "$0")" || exit 1
./run.sh --build || exit 1
rm -f lock.log
runs=10
for _ in $(seq $runs); do ./run.sh 5 3; done
jq -rs --argjson runs $runs '[.[] | select(.event=="lock" or .event=="focus")] as $e
  | [range(0; $e|length) | select($e[.].event=="lock") | {front: $e[.].front, focus: (if $e[.+1].event=="focus" then $e[.+1] else null end)}]
  | (.[] | "from \(.front): " + (if .focus then "\(.focus.ms) ms via \(.focus.call)" else "never got focus" end)),
    "within 1 second: \([.[] | select(.focus and .focus.ms <= 1000)] | length) of \($runs)" + (if length < $runs then ", \($runs - length) never locked" else "" end)' lock.log
