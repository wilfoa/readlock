"""usage: check.py <document> <questions.json>   Exits 1 and lists every problem."""
import json, pathlib, sys

def squash(text):
    return " ".join(text.split())

def expected_claims(words):
    return min(10, 6 + max(0, (words - 2000) // 1000))

def problems(doc, data):
    text, found = squash(doc), []
    def quoted(label, item):
        q = squash(item["quote"])
        if not q or q not in text:
            found.append(f"{label}: quote not in document")
    decisions, claims = data["decisions"], data["claims"]
    if not 3 <= len(decisions) <= 5:
        found.append(f"{len(decisions)} decisions, expected 3 to 5")
    for i, d in enumerate(decisions, 1):
        quoted(f"decision {i}", d)
        if d["document_choice"] not in d["options"]:
            found.append(f"decision {i}: document_choice is not one of its options")
    want = expected_claims(len(doc.split()))
    if len(claims) != want:
        found.append(f"{len(claims)} claims, expected {want}")
    for i, c in enumerate(claims, 1):
        quoted(f"claim {i}", c)
    topics = {c["topic"] for c in claims}
    for t in ("what", "why", "change", "risk"):
        if t not in topics and not (t == "why" and not data["why_stated"]):
            found.append(f"no claim about {t}")
    return found

if __name__ == "__main__":
    if sys.argv[1] == "--count":
        print(expected_claims(len(pathlib.Path(sys.argv[2]).read_text().split()))); sys.exit()
    found = problems(pathlib.Path(sys.argv[1]).read_text(), json.loads(pathlib.Path(sys.argv[2]).read_text()))
    print("\n".join(found) or "ok")
    sys.exit(bool(found))
