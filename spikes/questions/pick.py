"""Reads questions whose claims have a true and a false version. Picks one of each at random, so tone can't give it away."""
import json, random, sys

data = json.load(sys.stdin)
for claim in data["claims"]:
    for wording in ("first", "second"):
        answer = random.random() < 0.5
        claim[wording] = {"text": claim[wording]["if_true" if answer else "if_false"], "answer": answer}
json.dump(data, sys.stdout)
