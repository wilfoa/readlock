#!/bin/bash
# usage: run_all.sh [model...]   Questions for every document in out/docs, then blind guesses, then a summary.
cd "$(dirname "$0")" || exit 1
unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
[ $# -gt 0 ] || set -- sonnet haiku
v=${VARIANT:-}
for doc in out/docs/*.md; do
  [ -r "$doc" ] && [ -r "${doc%.md}.request.txt" ] || { echo "$doc and its .request.txt must both exist" >&2; exit 2; }
done
# One at a time: the seconds are part of the result.
for model in "$@"; do for doc in out/docs/*.md; do ./write.sh "$doc" "${doc%.md}.request.txt" "$model" > /dev/null; done; done
# Guessing isn't timed, so run a few at once.
for model in "$@"; do for doc in out/docs/*.md; do n=$(basename "$doc" .md); [ -s "out/$n.$model$v.json" ] && printf '%s\0' "$n" "$model$v"; done; done |
  xargs -0 -P 4 -n 2 bash -c './blind.sh "out/docs/$0.request.txt" "out/$0.$1.json" > "out/$0.$1.blind.json"'
for model in "${@/%/$v}"; do
  echo "== $model"; guessed=()
  for doc in out/docs/*.md; do
    n=$(basename "$doc" .md); b=$(jq -r '"\(.right)/\(.of)"' "out/$n.$model.blind.json" 2>/dev/null)
    [ -n "$b" ] && guessed+=("out/$n.$model.blind.json")
    jq -r --arg b "${b:-failed}" --arg w "$(wc -w < "$doc" | tr -d ' ')" '"\(if .ok then "ok  " else "FAIL" end) \(.seconds)s, \(.attempts) tries, \($w) words, guessed \($b): \(.doc)\(.problems | map("\n       " + .[0:200]) | join(""))"' "out/$n.$model.meta.json"
  done
  [ ${#guessed[@]} -gt 0 ] && jq -rs '(map(.right) | add) as $right | (map(.of) | add) as $of | "guessed right overall: \($right)/\($of) = \($right * 100 / $of | round)%"' "${guessed[@]}"
done
