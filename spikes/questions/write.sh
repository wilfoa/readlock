#!/bin/bash
# usage: write.sh <document> <request.txt> <model> [claude flag...]
# Saves out/<document>.<model>.json and .meta.json (seconds, attempts, problems). Retries once if check.py objects.
# VARIANT=-pairs asks for a true and a false version of each claim.
[ $# -ge 3 ] && [ -r "$1" ] && [ -r "$2" ] || { echo "usage: write.sh <document> <request.txt> <model> [claude flag...]   Both files must exist." >&2; exit 2; }
doc=$1 request=$2 model=$3; shift 3
here=$(cd "$(dirname "$0")" && pwd); out=${OUT_DIR:-$here/out}; mkdir -p "$out"
variant=${VARIANT:-} name=$(basename "$doc" .md).$model$variant
[ -r "$here/prompt$variant.md" ] && [ -r "$here/schema$variant.json" ] || { echo "no prompt or schema for VARIANT=$variant" >&2; exit 2; }
# Claude runs in another folder, so a relative plugin folder needs its full path.
flags=() last=""
for f in "$@"; do
  if [ "$last" = --plugin-dir ]; then
    case "$f" in /*) ;; *) f=$PWD/$f ;; esac
    [ -e "$f" ] || { echo "no plugin at $f" >&2; exit 2; }
  fi
  flags+=("$f"); last=$f
done
# Set the last run's results aside, so a failed run can't be scored on them.
for f in json meta.json blind.json; do [ -e "$out/$name.$f" ] && mv -f "$out/$name.$f" "$out/$name.$f.old"; done
work=$(mktemp -d) || exit 1; trap 'rm -rf "${work:?}"' EXIT
{ sed "s/{{CLAIMS}}/$(python3 "$here/check.py" --count "$doc")/" "$here/prompt$variant.md"
  printf '\n<developer_messages>\n'; cat "$request"; printf '\n</developer_messages>\n\n<document>\n'; cat "$doc"; printf '\n</document>\n'; } > "$work/input"
start=$(date +%s) problems=""
for attempt in 1 2; do
  # Run from an empty folder so no project instructions are loaded.
  (cd "$work" && "$here/ask.sh" "$model" "$(cat "$here/schema$variant.json")" "${flags[@]}" < "$work/input") > "$work/reply" 2> "$work/err"
  if jq -e '.structured_output | objects' "$work/reply" > "$work/questions" 2>/dev/null; then
    if [ -n "$variant" ]; then python3 "$here/pick.py" < "$work/questions"; else cat "$work/questions"; fi > "$out/$name.json"
    problems=$(python3 "$here/check.py" "$doc" "$out/$name.json" 2>&1) && { problems=""; break; }
    problems=${problems:-the checker stopped without saying why}
  else
    problems="no usable reply: $(head -c 300 "$work/err" "$work/reply" | tr '\n' ' ')"
  fi
  printf '\nYour previous answer had these problems. Write all of it again and fix them:\n%s\n' "$problems" >> "$work/input"
done
jq -n --arg doc "$(basename "$doc")" --arg model "$model$variant" --argjson seconds $(($(date +%s) - start)) --argjson attempts $attempt --arg problems "$problems" \
  '{doc: $doc, model: $model, seconds: $seconds, attempts: $attempts, ok: ($problems == ""), problems: ($problems | split("\n") | map(select(. != "")))}' | tee "$out/$name.meta.json"
[ -z "$problems" ]
