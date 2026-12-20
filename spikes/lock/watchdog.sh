#!/bin/bash
# usage: watchdog.sh <pid> <limit seconds> <process name> [armed file]
# Force-kills the process at the limit. Stops early if it has gone, or if the pid now belongs to something else.
pid=$1 limit=$2 name=$3 armed=${4:-}
# 0: it's ours. 1: it has gone, or the pid is something else's. 2: it's running, but ps didn't say what it is.
look() {
  case "$(ps -p "$pid" -o comm= 2>/dev/null)" in
    *"$name"*) return 0 ;;
    '') kill -0 "$pid" 2>/dev/null && return 2; return 1 ;;
    *) return 1 ;;
  esac
}
SECONDS=0   # bash keeps this count itself
look || exit 0
# From here on, however this script ends, the app goes with it: at the limit, on a signal, or when bash can't start a command.
trap 'kill -9 "$pid" 2>/dev/null' EXIT
[ -n "$armed" ] && echo "$pid" > "$armed"
while look; [ $? -ne 1 ]; do
  [ $SECONDS -ge "$limit" ] && exit 0
  sleep 0.2
done
trap - EXIT   # it has gone by itself
