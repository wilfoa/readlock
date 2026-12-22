#!/bin/bash
# usage: lines.sh <document> <request.txt> <model>
# Writes "find the line" questions, has a second Claude answer them from the numbered passages, and keeps the ones it got right.
# Saves out/<document>.<model>.lines.json and .lines.meta.json (seconds, attempts, counts). Retries once if too few are left.
[ $# -eq 3 ] && [ -r "$1" ] && [ -r "$2" ] || { echo "usage: lines.sh <document> <request.txt> <model>   Both files must exist." >&2; exit 2; }
doc=$1 request=$2 model=$3
here=$(cd "$(dirname "$0")" && pwd); out=${OUT_DIR:-$here/out}; mkdir -p "$out"
readlock=${READLOCK:-$here/../../.build/debug/readlock}
name=$(basename "$doc" .md).$model
for f in lines.json lines.meta.json; do [ -e "$out/$name.$f" ] && mv -f "$out/$name.$f" "$out/$name.$f.old"; done
work=$(mktemp -d) || exit 1; trap 'rm -rf "${work:?}"' EXIT
"$readlock" passages "$doc" > "$work/passages.json" || { echo "readlock passages failed: build it with swift build" >&2; exit 2; }
need=$(python3 "$here/lines.py" need "$doc")
{ sed "s/{{COUNT}}/$((need + 3))/" "$here/prompt-lines.md"
  printf '\n<developer_messages>\n'; cat "$request"; printf '\n</developer_messages>\n\n<document>\n'; cat "$doc"; printf '\n</document>\n'; } > "$work/input"
start=$(date +%s) problems=""
for attempt in 1 2; do
  # Run from an empty folder so no project instructions are loaded.
  (cd "$work" && "$here/ask.sh" "$model" "$(cat "$here/schema-lines.json")" < "$work/input") > "$work/reply" 2> "$work/err"
  if jq -e '.structured_output | objects' "$work/reply" > "$work/questions.json" 2>/dev/null; then
    { cat "$here/prompt-pick.md"; echo; python3 "$here/lines.py" numbered "$work/passages.json" "$work/questions.json"; } > "$work/pick-input"
    (cd "$work" && "$here/ask.sh" "$model" "$(cat "$here/schema-pick.json")" < "$work/pick-input") > "$work/pick-reply" 2>> "$work/err"
    jq -e '.structured_output | objects' "$work/pick-reply" > "$work/picks.json" 2>/dev/null || echo '{"picks": []}' > "$work/picks.json"
    python3 "$here/lines.py" keep "$work/passages.json" "$work/questions.json" "$work/picks.json" "$need" > "$out/$name.lines.json" && { problems=""; break; }
    problems=$(jq -r --argjson need "$need" '"\(.questions | length) questions survived, and the game needs \($need + 1).", (.dropped[] | "question \(.question): \(.reason)")' "$out/$name.lines.json")
  else
    problems="no usable reply: $(head -c 300 "$work/err" "$work/reply" | tr '\n' ' ')"
  fi
  printf '\nYour previous answer had these problems. Write all of it again and fix them:\n%s\n' "$problems" >> "$work/input"
done
kept=$(jq '.questions | length' "$out/$name.lines.json" 2>/dev/null || echo 0)
jq -n --arg doc "$(basename "$doc")" --arg model "$model" --argjson seconds $(($(date +%s) - start)) --argjson attempts $attempt \
  --argjson need "$need" --argjson kept "$kept" --arg problems "$problems" \
  '{doc: $doc, model: $model, seconds: $seconds, attempts: $attempts, need: $need, kept: $kept, ok: ($problems == ""), problems: ($problems | split("\n") | map(select(. != "")))}' \
  | tee "$out/$name.lines.meta.json"
[ -z "$problems" ]
