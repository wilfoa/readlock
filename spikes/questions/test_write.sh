#!/bin/bash
# Tests the scripts around Claude, with a stand-in claude that replays canned replies.
cd "$(dirname "$0")" || exit 1
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi; }
t=$(mktemp -d) || exit 1; mkdir "$t/bin"; export OUT_DIR=$t/out REPLIES=$t/replies; mkdir "$REPLIES"
cat > "$t/bin/claude" <<'STUB'
#!/bin/bash
# The lock makes this safe when two calls run at once.
until mkdir "$REPLIES/lock" 2>/dev/null; do sleep 0.05; done
n=$(( $(cat "$REPLIES/n" 2>/dev/null || echo 0) + 1 )); echo $n > "$REPLIES/n"
rmdir "$REPLIES/lock"
cat > "$REPLIES/input-$n"; cat "$REPLIES/$n" 2>/dev/null
STUB
chmod +x "$t/bin/claude"; PATH=$t/bin:$PATH
python3 - "$t" <<'PY'
import json, sys, pathlib
sys.path.insert(0, "."); import test_check as c
t = pathlib.Path(sys.argv[1]); (t/"d.md").write_text(c.DOC); (t/"r.txt").write_text("please export")
bad = json.loads(json.dumps(c.GOOD)); bad["claims"][0]["quote"] = "The file is faxed."
for name, body in (("good", c.GOOD), ("bad", bad)): (t/name).write_text(json.dumps({"structured_output": body}))
(t/"q.json").write_text(json.dumps(c.GOOD))
PY
meta() { jq -r "$1" "$OUT_DIR/d.m.meta.json"; }
fresh() { rm -f "${REPLIES:?}"/*; }
cp "$t/bad" "$REPLIES/1"; cp "$t/good" "$REPLIES/2"
./write.sh "$t/d.md" "$t/r.txt" m > /dev/null; check "a bad reply is retried once and can recover" "$?:$(meta .attempts):$(meta .ok)" "0:2:true"
check "the retry says what was wrong" "$(grep -c 'claim 1: quote not in document' "$REPLIES/input-2")" 1
check "the claim count is filled in" "$(grep -c 'CLAIMS: exactly 6\.' "$REPLIES/input-1")" 1
fresh; cp "$t/bad" "$REPLIES/1"; cp "$t/bad" "$REPLIES/2"
./write.sh "$t/d.md" "$t/r.txt" m > /dev/null; check "two bad replies fail" "$?:$(meta .ok):$(cat "$REPLIES/n")" "1:false:2"
fresh; echo "not json" > "$REPLIES/1"; echo "{}" > "$REPLIES/2"
./write.sh "$t/d.md" "$t/r.txt" m > /dev/null; check "an unusable reply fails instead of passing" "$?:$(meta .ok)" "1:false"
fresh; for i in 1 2; do echo '{"structured_output":{"claims":[{}],"decisions":[]}}' > "$REPLIES/$i"; done
./write.sh "$t/d.md" "$t/r.txt" m > /dev/null 2>&1; check "a crash in the checker isn't a pass" "$?:$(meta .ok):$(meta '.problems | length > 0')" "1:false:true"
fresh; for i in 1 2; do echo '{"structured_output":{"answers":[true,true,true,true,true,false]}}' > "$REPLIES/$i"; done
# first wordings are all true and second all false: 5 of 6, then 1 of 6
check "guesses are scored against the right answers" "$(./blind.sh "$t/r.txt" "$t/q.json" m | jq -c '[.right,.of]')" "[6,12]"
fresh; for i in 1 2; do echo '{"structured_output":{"answers":[true]}}' > "$REPLIES/$i"; done
./blind.sh "$t/r.txt" "$t/q.json" m > /dev/null 2>&1; check "too few guesses is an error" "$([ $? -ne 0 ] && echo error)" error
fresh; jq '.structured_output.claims |= map(.first = {if_true: "a", if_false: "b"} | .second = {if_true: "c", if_false: "d"})' "$t/good" > "$REPLIES/1"
VARIANT=-pairs ./write.sh "$t/d.md" "$t/r.txt" m > /dev/null
check "pairs become claims under their own name" "$?:$(jq -r '[.claims[].first | has("text") and has("answer")] | all' "$OUT_DIR/d.m-pairs.json" 2>/dev/null)" "0:true"
check "pairs use their own prompt" "$(grep -q 'if_false' "$REPLIES/input-1" && echo yes)" yes
rm -rf "${t:?}"; [ $fail = 0 ] && echo "all writer tests passed"; exit $fail
