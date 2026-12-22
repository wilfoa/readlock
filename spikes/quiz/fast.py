"""Throwaway: the quicker way to write a quiz. One call per kind of point, each checked as soon as it's back; failures are dropped, not rewritten.
usage: fast.py <document.md> <model> <effort>"""
import concurrent.futures as cf, json, pathlib, subprocess, sys, tempfile, time
import quiz
KINDS = {k: next(l for h in quiz.HALVES for l in h.splitlines() if l.startswith(f"- {k}:")) for k in quiz.KINDS}
spent = []
def ask(model, schema, prompt, effort=None):
    with tempfile.TemporaryDirectory() as empty:
        r = subprocess.run([quiz.HERE.parent / "questions/ask.sh", model, json.dumps(schema), *(["--effort", effort] if effort else [])], input=prompt, text=True, capture_output=True, cwd=empty, timeout=300)
    d = json.loads(r.stdout); spent.append(d.get("total_cost_usd", 0)); return d["structured_output"]
quiz.ask = lambda m, s, p: ask(m, s, p, "low")          # the checkers
def batch(doc, title, model, effort, kind, t0):
    prompt = (quiz.HERE / "prompt.md").read_text().replace("{{COUNT}}", "2").replace("{{KINDS}}", KINDS[kind]) + f"\n<document>\n{doc}\n</document>\n"
    q = ask(model, quiz.SCHEMA, prompt, effort); wrote = time.time() - t0
    kept = [p for p in q["points"] if not quiz.problems(doc, {"points": [p]})]; dropped = len(q["points"]) - len(kept)
    why = [x for p in q["points"] for x in quiz.problems(doc, {"points": [p]})]
    if not kept: return [], wrote, time.time() - t0, dropped, why
    s = {"points": kept}; quiz.shuffle(s); qs = [p[w] for p in kept for w in ("first", "second")]
    with cf.ThreadPoolExecutor(8) as pool:
        reader = pool.submit(quiz.take, "sonnet", title, qs, doc)
        for x, g in zip(qs, pool.map(lambda x: quiz.guess("sonnet", title, x), qs)): x["guess"] = g
        for x, r in zip(qs, reader.result()): x["reader_ok"] = r["choice"] == x["right"]; x["reader_problem"] = r["problem"]
    return kept, wrote, time.time() - t0, dropped, why
path, model, effort = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
doc = path.read_text(); title = next((l.lstrip("# ") for l in doc.splitlines() if l.startswith("#")), path.stem); want = quiz.count(len(doc.split())); t0 = time.time()
with cf.ThreadPoolExecutor(5) as pool: got = list(pool.map(lambda k: batch(doc, title, model, effort, k, t0), quiz.KINDS))
points = [p for g in got for p in g[0]]; quiz.choose(points, want)
name = f"{path.stem}.{model}-{effort}"
(quiz.OUT / f"{name}.fast.json").write_text(json.dumps({"doc": path.name, "title": title, "model": f"{model}-{effort}", "want": want, "points": points}, indent=1, ensure_ascii=False))
print(f"{name}: written {[round(g[1]) for g in got]} s, checked {[round(g[2]) for g in got]} s, dropped {sum(g[3] for g in got)}, sound {sum(all(p[w]['reader_ok'] and not p[w]['reader_problem'] for w in ('first','second')) for p in points)}, chosen {sum(p['chosen'] for p in points)}/{want}, guess set {quiz.chance(points):.3%}, ${sum(spent):.2f}\n   {[x[:90] for g in got for x in g[4]][:4]}")
