#!/bin/bash
# usage: try.sh [seconds=90]        Locks the screen after 5 seconds so a person can try to escape, then reports.
#        try.sh --report <log>      Only the report.
[ "${1:-}" = --report ] && case "${2:-}" in /*) ;; *) set -- --report "$PWD/${2:-}" ;; esac
cd "$(dirname "$0")" || exit 1
report() {
  [ -f "$1" ] || { echo "no log: $1" >&2; return 1; }
  jq -rs 'map(select(.event)) as $e | ($e | map(select(.event=="lock")) | last.t) as $start
    | if $start == null then "the app never locked, so this run shows nothing"
      elif any(.[]; .event=="focus" or .active == true) | not then "the app never got focus" else
      (if any($e[]; .event=="unlock") then empty else "the app stopped after \(last.t - $start | round) s without unlocking, so this covers only that long" end), (
      [range(0; $e|length) | select($e[.].event=="lost") | . as $i | ($e[$i+1:] | map(select(.event=="focus")) | first) as $back
       | "lost focus to \($e[$i].to) after \($e[$i].t - $start | round) s, " + (if $back then "back in \($back.ms) ms" else "NOT back before unlocking" end)]
    | (if length == 0 then "never lost focus" else .[] end),
      ($e[] | select(.event=="key") | "\(.keys) reached the app after \(.t - $start | round) s")) end' "$1"
}
[ "${1:-}" = --report ] && { report "$2"; exit; }
./run.sh --build || exit 1
rm -f lock.log
# Something to click on while locked.
(sleep 20; osascript -e 'display notification "Try clicking me" with title "ReadLock test" sound name "Glass"') &
./run.sh "${1:-90}" 5
cp lock.log "try-$(date +%H%M%S).log"
report lock.log && jq -rs 'map(select(.screens) | .screens) | unique | "displays seen: \(map(tostring) | join(", "))"' lock.log
