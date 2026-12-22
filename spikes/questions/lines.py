"""Find the line: keep the questions a second Claude answers right, and see how far word matching gets.
usage: lines.py need <document>                                     how many questions the game asks
       lines.py numbered <passages.json> <questions.json>           the checker's view: passages and questions, no answers
       lines.py keep <passages.json> <questions.json> <picks.json> <need>   prints what survives; exits 1 if too few
       lines.py match <passages.json> <kept.json>                   how often the most word-alike passage is right"""
import json, math, pathlib, re, sys

from check import expected_claims

STOP = set("a an and are as at be by can do does for from has have how if in is it its of on or so that the their them then there "
           "this to was what when where which who why will with would you your".split())
BULLET = re.compile(r"^\s*(?:>\s*)*(?:[-*+]|\d+[.)])\s+")

def squash(text):
    return " ".join(text.split())

def located(passages, quote):
    q = squash("\n".join(BULLET.sub("", line) for line in quote.splitlines()))
    return [p["id"] for p in passages if q and q in squash(p["text"])]

def keep(passages, questions, picks, need):
    picked = {p["question"]: p["passage"] for p in picks["picks"]}
    kept, dropped = [], []
    for n, item in enumerate(questions["questions"], 1):
        answers, reason = set(), None
        for quote in item["answers"]:
            ids = located(passages, quote)
            if not ids:
                reason = f"quote not in any passage: {quote}"
                break
            answers.update(ids)
        if reason is None and not answers:
            reason = "no answers listed"
        if reason is None:
            reason = ("the checker gave no pick" if n not in picked
                      else None if picked[n] in answers else f"the checker picked passage {picked[n]}")
        if reason:
            dropped.append({"question": n, "reason": reason})
        else:
            kept.append({**item, "answers": sorted(answers)})
    topics = [t for t in ("what", "why", "change", "risk")
              if not (t == "why" and not questions["why_stated"]) and t not in {k["topic"] for k in kept}]
    return {"ok": len(kept) >= need + 1, "need": need, "why_stated": questions["why_stated"],
            "questions": kept, "dropped": dropped, "missing_topics": topics}

def words(text):
    return {w for w in re.findall(r"[a-z0-9]+", text.lower()) if w not in STOP}

def best_match(passages, question):
    bags = [words(p["text"]) for p in passages]
    rarity = {w: math.log(len(bags) / sum(w in b for b in bags)) + 1 for w in set().union(*bags)}
    asked = words(question)
    scores = [sum(rarity[w] for w in asked & bag) for bag in bags]
    return passages[max(range(len(scores)), key=scores.__getitem__)]["id"]

def match(passages, kept):
    right = sum(best_match(passages, q["question"]) in q["answers"] for q in kept["questions"])
    return {"right": right, "of": len(kept["questions"])}

def numbered(passages, questions):
    body = "\n\n".join(f"[{p['id']}] {p['text']}" for p in passages)
    asked = "\n".join(f"{n}. {q['question']}" for n, q in enumerate(questions["questions"], 1))
    return f"<passages>\n{body}\n</passages>\n\n<questions>\n{asked}\n</questions>\n"

def load(path):
    return json.loads(pathlib.Path(path).read_text())

if __name__ == "__main__":
    cmd, args = (sys.argv[1], sys.argv[2:]) if len(sys.argv) > 1 else ("", [])
    if cmd == "need" and len(args) == 1:
        print(expected_claims(len(pathlib.Path(args[0]).read_text().split())))
    elif cmd == "numbered" and len(args) == 2:
        print(numbered(load(args[0]), load(args[1])), end="")
    elif cmd == "keep" and len(args) == 4:
        result = keep(load(args[0]), load(args[1]), load(args[2]), int(args[3]))
        print(json.dumps(result, indent=1))
        sys.exit(0 if result["ok"] else 1)
    elif cmd == "match" and len(args) == 2:
        print(json.dumps(match(load(args[0]), load(args[1]))))
    else:
        sys.exit(__doc__)
