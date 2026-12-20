#!/bin/bash
# usage: watchdog.sh <pid> <limit seconds> <process name> [armed file]
# Force-kills the process at the limit. Stops early if it has gone, or if the pid now belongs to something else.
pid=$1 limit=$2 name=$3 armed=${4:-}
mine() { case "$(ps -p "$pid" -o comm= 2>/dev/null)" in *"$name"*) return 0 ;; *) return 1 ;; esac; }
end=$(( $(date +%s) + limit ))
mine || exit 0
[ -n "$armed" ] && echo "$pid" > "$armed"
while mine; do
  [ "$(date +%s)" -ge "$end" ] && { kill -9 "$pid"; exit 0; }
  sleep 0.2
done
