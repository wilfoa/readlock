#!/bin/bash
# usage: blind.sh <request.txt> <questions.json> [model=sonnet]
# A Claude that never saw the document guesses every claim. Each wording is asked separately, so one can't give away the other.
request=$1 questions=$2 model=${3:-sonnet} here=$(cd "$(dirname "$0")" && pwd)
[ -r "$request" ] && [ -r "$questions" ] || { echo "usage: blind.sh <request.txt> <questions.json> [model]   Both files must exist." >&2; exit 2; }
work=$(mktemp -d) || exit 1; trap 'rm -rf "${work:?}"' EXIT
schema='{"type":"object","additionalProperties":false,"required":["answers"],"properties":{"answers":{"type":"array","items":{"type":"boolean"}}}}'
guess() {
  { echo "A developer sent the messages below, and a document was written from them. You can't see it. Judge each claim about that document true or false, using your best guess. Reply with one answer per claim, in order."
    printf '\n<developer_messages>\n'; cat "$request"; printf '\n</developer_messages>\n\nClaims:\n'
    jq -r --arg w "$1" '.claims | to_entries[] | "\(.key + 1). \(.value[$w].text)"' "$questions"; } > "$work/$1.in"
  (cd "$work" && "$here/ask.sh" "$model" "$schema" < "$work/$1.in") > "$work/$1.out" 2>/dev/null
}
guess first & guess second & wait
jq -n --slurpfile q "$questions" --slurpfile a "$work/first.out" --slurpfile b "$work/second.out" '
  def score($w; $reply): [$q[0].claims[][$w].answer] as $want | $reply[0].structured_output.answers as $got
    | if ($got | length) != ($want | length) then error("wrong number of guesses") else
      {right: ([range($want | length) | select($want[.] == $got[.])] | length), of: ($want | length)} end;
  {first: score("first"; $a), second: score("second"; $b)} | . + {right: (.first.right + .second.right), of: (.first.of + .second.of)}'
