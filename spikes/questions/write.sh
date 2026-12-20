#!/bin/bash
# usage: write.sh <document> <request.txt> <model>
# Saves out/<document>.<model>.json and .meta.json (seconds, attempts, problems). Retries once if check.py objects.
# CLAUDE_EXTRA adds flags to the claude call. VARIANT=-pairs asks for a true and a false version of each claim.
doc=$1 request=$2 model=$3
here=$(cd "$(dirname "$0")" && pwd); out=${OUT_DIR:-$here/out}; mkdir -p "$out"
variant=${VARIANT:-} name=$(basename "$doc" .md).$model${VARIANT:-}
work=$(mktemp -d) || exit 1; trap 'rm -rf "${work:?}"' EXIT
{ sed "s/{{CLAIMS}}/$(python3 "$here/check.py" --count "$doc")/" "$here/prompt$variant.md"
  printf '\n<developer_messages>\n'; cat "$request"; printf '\n</developer_messages>\n\n<document>\n'; cat "$doc"; printf '\n</document>\n'; } > "$work/input"
start=$(date +%s) problems="" attempt=0
while [ $attempt -lt 2 ]; do
  attempt=$((attempt + 1))
  # Run from an empty folder so no project instructions are loaded.
  # shellcheck disable=SC2086
  (cd "$work" && claude -p --model "$model" --tools "" --strict-mcp-config --settings '{"disableAllHooks": true}' \
    --no-session-persistence --output-format json --json-schema "$(cat "$here/schema$variant.json")" ${CLAUDE_EXTRA:-} < "$work/input") > "$work/reply" 2> "$work/err"
  if jq -e '.structured_output | objects' "$work/reply" > "$work/questions" 2>/dev/null; then
    if [ -n "$variant" ]; then python3 "$here/pick.py" < "$work/questions"; else cat "$work/questions"; fi > "$out/$name.json"
    problems=$(python3 "$here/check.py" "$doc" "$out/$name.json") && { problems=""; break; }
  else
    problems="no usable reply: $(head -c 300 "$work/err" "$work/reply" | tr '\n' ' ')"
  fi
  printf '\nYour previous answer had these problems. Write all of it again and fix them:\n%s\n' "$problems" >> "$work/input"
done
jq -n --arg doc "$(basename "$doc")" --arg model "$model$variant" --argjson seconds $(($(date +%s) - start)) --argjson attempts $attempt --arg problems "$problems" \
  '{doc: $doc, model: $model, seconds: $seconds, attempts: $attempts, ok: ($problems == ""), problems: ($problems | split("\n") | map(select(. != "")))}' | tee "$out/$name.meta.json"
[ -z "$problems" ]
