#!/bin/bash
# usage: blind.sh <request.txt> <questions.json> [model=sonnet]
# A Claude that never saw the document guesses every claim. Each wording is asked separately, so one can't give away the other.
request=$1 questions=$2 model=${3:-sonnet}
work=$(mktemp -d) || exit 1; trap 'rm -rf "${work:?}"' EXIT
schema='{"type":"object","additionalProperties":false,"required":["answers"],"properties":{"answers":{"type":"array","items":{"type":"boolean"}}}}'
guess() {
  { echo "A developer sent the messages below, and a document was written from them. You can't see it. Judge each claim about that document true or false, using your best guess. Reply with one answer per claim, in order."
    printf '\n<developer_messages>\n'; cat "$request"; printf '\n</developer_messages>\n\nClaims:\n'
    jq -r --arg w "$1" '.claims | to_entries[] | "\(.key + 1). \(.value[$w].text)"' "$questions"; } > "$work/$1.in"
  (cd "$work" && claude -p --model "$model" --tools "" --strict-mcp-config --settings '{"disableAllHooks": true}' --no-session-persistence \
    --output-format json --json-schema "$schema" < "$work/$1.in") > "$work/$1.out" 2>/dev/null
}
guess first & guess second & wait
jq -n --slurpfile q "$questions" --slurpfile a "$work/first.out" --slurpfile b "$work/second.out" '
  def score($w; $got): [$q[0].claims | to_entries[] | .value[$w].answer == $got[.key]] | {right: (map(select(.)) | length), of: length};
  ($a[0].structured_output.answers) as $x | ($b[0].structured_output.answers) as $y | ($q[0].claims | length) as $n
  | if ($x | length) != $n or ($y | length) != $n then error("wrong number of guesses") else
  {first: score("first"; $x), second: score("second"; $y)} | . + {right: (.first.right + .second.right), of: (.first.of + .second.of)} end'
