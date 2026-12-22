"""Throwaway: writes a quiz on a document, checks it, and keeps the points a Claude with the document gets right and one without it can't guess.
usage: quiz.py <document.md> [model=opus]   Saves out/<name>.<model>.json"""
import concurrent.futures, json, math, pathlib, random, re, subprocess, sys, tempfile, time

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "out"
KINDS = ["purpose", "mechanism", "consequence", "trade-off", "boundary"]
STR = {"type": "string"}
def obj(**p): return {"type": "object", "additionalProperties": False, "required": list(p), "properties": p}
def arr(item): return {"type": "array", "items": item}
QUESTION = obj(text=STR, options=arr(STR), right={"type": "integer"}, why=STR, mistakes=arr(STR), quotes=arr(STR))
SCHEMA = obj(points=arr(obj(point=STR, regret=STR, kind={"type": "string", "enum": KINDS}, first=QUESTION, second=QUESTION)))
ANSWERS = obj(answers=arr(obj(choice={"type": "integer"}, problem=STR)))
ODDS = obj(answers=arr(obj(percent=arr({"type": "number"}))))
HALVES = ["""- purpose: what problem this really solves, what would still be broken without it, or why it's done this way and not the obvious way
- trade-off: what was given up, and who or what pays for it
- boundary: what this deliberately leaves alone, or a case where it behaves differently than you'd assume""",
"""- mechanism: how the parts work together, what causes what, in what order and why that order
- consequence: what a person sees or what breaks in a concrete situation, including failures"""]

def ask(model, schema, prompt):
    with tempfile.TemporaryDirectory() as empty:      # so no project instructions load
        r = subprocess.run([HERE.parent / "questions/ask.sh", model, json.dumps(schema)], input=prompt, text=True, capture_output=True, cwd=empty, timeout=400)
    try: return json.loads(r.stdout)["structured_output"]
    except (ValueError, KeyError): sys.exit(f"no usable reply: {(r.stderr or r.stdout)[:400]}")

def count(words): return 3 if words < 300 else 4 if words < 1500 else 5 if words < 4000 else 6
def tokens(t): return re.findall(r"[a-z0-9']+", t.lower())
def squash(t): return " ".join(tokens(t))
def runs(t, n=5):
    w = tokens(t); return {tuple(w[i:i + n]) for i in range(len(w) - n + 1)}

def problems(doc, quiz):
    found, inside, flat = [], runs(doc), squash(doc)
    longest = 0
    for i, p in enumerate(quiz["points"], 1):
        for which in ("first", "second"):
            q, name = p[which], f"point {i} {which}"
            if len(q["options"]) != 4 or len(q["mistakes"]) != 4 or not 0 <= q["right"] <= 3:
                found.append(f"{name}: needs four options, four mistakes and a right index 0 to 3"); continue
            for text in [q["text"], *q["options"]]:
                for r in list(runs(text) & inside)[:1]: found.append(f'{name}: reuses the document\'s phrase "{" ".join(r)}"')
            for quote in q["quotes"]:
                if squash(quote) not in flat: found.append(f'{name}: this quote isn\'t in the document: "{quote[:80]}"')
            if any(re.search(r"\b(because|since|so that)\b", o) for o in q["options"]): found.append(f"{name}: an option gives a reason; state only the outcome")
            sizes = [len(o) for o in q["options"]]
            if sizes[q["right"]] == max(sizes): longest += 1
            if max(sizes) > 2 * min(sizes): found.append(f"{name}: options differ too much in length")
    if longest > len(quiz["points"]): found.append(f"the right option is the longest in {longest} of {2 * len(quiz['points'])} questions; make that rare")
    return found

def shuffle(quiz):
    rng = random.Random(7)
    for p in quiz["points"]:
        for which in ("first", "second"):
            q = p[which]; order = list(range(4)); rng.shuffle(order)
            q["options"] = [q["options"][i] for i in order]; q["mistakes"] = [q["mistakes"][i] for i in order]; q["right"] = order.index(q["right"])

def take(model, title, qs, doc):
    listed = "\n\n".join(f"{i}. {q['text']}\n" + "\n".join(f"   {k}. {o}" for k, o in enumerate(q["options"])) for i, q in enumerate(qs, 1))
    return ask(model, ANSWERS, f"Answer each question from the document alone. In `problem`, say so if more than one option is defensible, or if the document doesn't settle it; otherwise leave it empty.\nReply with one answer per question, in order; `choice` is the option's number, 0 to 3.\n\n{listed}\n\n<document>\n{doc}\n</document>")["answers"]

def guess(model, title, q):
    """The chance someone with only common sense gives the right option. Each question alone, so others can't give it away."""
    listed = "\n".join(f"{k}. {o}" for k, o in enumerate(q["options"]))
    a = ask(model, ODDS, f"This question is about a document you can't see, titled \"{title}\". It has one right option. Use common sense and any hint in the wording. In `percent`, give your chance for each option in order, adding to 100. Reply with one answer.\n\n{q['text']}\n{listed}")["answers"][0]["percent"]
    return round(a[q["right"]] / (sum(a) or 1), 2)

def write(model, doc, kinds, n):
    prompt = (HERE / "prompt.md").read_text().replace("{{COUNT}}", str(n)).replace("{{KINDS}}", kinds) + f"\n<document>\n{doc}\n</document>\n"
    quiz = ask(model, SCHEMA, prompt); first = left = problems(doc, quiz)
    if first:
        quiz = ask(model, SCHEMA, prompt + "\nYour previous answer:\n" + json.dumps(quiz) + "\n\nIt had these problems. Return the whole quiz again with them fixed, keeping what was good:\n- " + "\n- ".join(first))
        left = problems(doc, quiz)
    shuffle(quiz)
    return quiz["points"], first, left

def choose(points, want):
    """Every answer must be right, so what counts is the chance of guessing the whole set. Drop unsound points, then take the hardest to guess."""
    for p in points: p["chosen"] = False
    sound = [p for p in points if all(p[w]["reader_ok"] and not p[w]["reader_problem"] for w in ("first", "second"))]
    for p in sorted(sound, key=lambda p: p["first"]["guess"] + p["second"]["guess"] / 2)[:want]: p["chosen"] = True
    points.sort(key=lambda p: not p["chosen"])

def chance(points): return math.prod(p["first"]["guess"] for p in points if p["chosen"])

def main():
    path = pathlib.Path(sys.argv[1]); model = sys.argv[2] if len(sys.argv) > 2 else "opus"
    doc = path.read_text(); title = next((l.lstrip("# ") for l in doc.splitlines() if l.startswith("#")), path.stem)
    want = count(len(doc.split())); start = time.time()
    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        halves = list(pool.map(lambda k: write(model, doc, k, want), HALVES))
        points = [p for h in halves for p in h[0]]; wrote = time.time() - start
        qs = [p[w] for p in points for w in ("first", "second")]
        reader = pool.submit(take, model, title, qs, doc)
        for q, g in zip(qs, pool.map(lambda q: guess("sonnet", title, q), qs), strict=True): q["guess"] = g
        for q, r in zip(qs, reader.result(), strict=True): q["reader_ok"] = r["choice"] == q["right"]; q["reader_problem"] = r["problem"]
    choose(points, want)
    OUT.mkdir(exist_ok=True)
    result = {"doc": path.name, "title": title, "model": model, "write_seconds": round(wrote), "seconds": round(time.time() - start), "want": want,
              "first_problems": [x for h in halves for x in h[1]], "problems": [x for h in halves for x in h[2]], "points": points}
    (OUT / f"{path.stem}.{model}.json").write_text(json.dumps(result, indent=1, ensure_ascii=False))
    print(f"{path.stem[:45]}: wanted {want} points, wrote {len(points)}, chance of guessing the chosen set {chance(points):.2%}; written in {wrote:.0f} s, total {result['seconds']} s\n"
          f"   reader right {sum(q['reader_ok'] for q in qs)}/{len(qs)}, reader objected to {sum(bool(q['reader_problem']) for q in qs)}; guesser's chance per question {sorted(q['guess'] for q in qs)}\n"
          f"   problems at first {len(result['first_problems'])}, left {len(result['problems'])}")

if __name__ == "__main__": main()
