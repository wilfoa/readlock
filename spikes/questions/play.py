"""Play "find the line" on real documents and mark each question fair, unfair or trivial.
usage: play.py serve <port> <records.jsonl> <document.md>...   uses out/<document>.sonnet.lines.json for the questions
       play.py report <records.jsonl>"""
import html, http.server, json, os, pathlib, re, statistics, subprocess, sys

HERE = pathlib.Path(__file__).parent
READLOCK = os.environ.get("READLOCK", str(HERE / "../../.build/debug/readlock"))
HEADING = re.compile(r"^ {0,3}#{1,6}\s+(.*?)\s*#*\s*$")
FENCE = re.compile(r"^ {0,3}(```|~~~)")
DIVIDER = re.compile(r"^\s*\|?\s*:?-{3,}")

def layout(doc, passages):
    """Headings and passages in document order. Code keeps its line breaks."""
    lines, items, fenced = doc.split("\n"), [], False
    for n, line in enumerate(lines, 1):
        if FENCE.match(line):
            fenced = not fenced
        elif not fenced and (m := HEADING.match(line)):
            items.append({"kind": "heading", "text": m.group(1), "line": n})
        elif not fenced and "|" in line and n < len(lines) and DIVIDER.match(lines[n]):
            items.append({"kind": "tableHead", "text": line.strip(), "line": n})
    for p in passages:
        item = dict(p)
        if p["kind"] == "code":
            body = []
            for line in lines[p["line"]:]:
                if FENCE.match(line):
                    break
                body.append(line)
            item["text"] = "\n".join(body)
        items.append(item)
    return sorted(items, key=lambda i: i["line"])

def inline(text):
    s = html.escape(text, quote=False)
    s = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    return re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)

def render(item):
    if item["kind"] == "heading":
        return f"<h3>{inline(item['text'])}</h3>"
    cells = lambda: "".join(f"<span>{inline(c.strip())}</span>" for c in item["text"].strip().strip("|").split("|"))
    if item["kind"] == "tableHead":
        return f"<div class='row head'>{cells()}</div>"
    if item["kind"] == "code":
        body = f"<pre>{html.escape(item['text'], quote=False)}</pre>"
    elif item["kind"] == "tableRow":
        body = f"<div class=row>{cells()}</div>"
    else:
        body = ("• " if item["kind"] == "listItem" else "") + inline(item["text"])
    return f'<div class="p {item["kind"]}" data-id="{item["id"]}" tabindex="0" role="button">{body}</div>'

def documents(paths):
    docs = []
    for path in map(pathlib.Path, paths):
        passages = json.loads(subprocess.run([READLOCK, "passages", str(path)], capture_output=True, check=True).stdout)
        kept = json.loads((HERE / "out" / f"{path.stem}.sonnet.lines.json").read_text())
        title = re.sub(r"^[\d-]+", "", path.stem).replace("-", " ")
        questions = [{"n": n, "question": q["question"], "topic": q["topic"], "answers": q["answers"]}
                     for n, q in enumerate(kept["questions"][:kept["need"]], 1)]
        docs.append({"name": path.stem, "title": title, "html": "".join(render(i) for i in layout(path.read_text(), passages)), "questions": questions})
    return docs

def report(rows):
    def summary(rs):
        marks = [r["mark"] for r in rs]
        return {"questions": len(rs), "fair": marks.count("fair"), "unfair": marks.count("unfair"), "trivial": marks.count("trivial"),
                "fair_share": round(marks.count("fair") / len(rs), 2), "right": sum(r["right"] for r in rs),
                "median_seconds": statistics.median(r["ms"] for r in rs) / 1000}
    out = {d: summary([r for r in rows if r["doc"] == d]) for d in dict.fromkeys(r["doc"] for r in rows)}
    return {**out, "all": summary(rows)}

PAGE = """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Find the line</title><style>
body{margin:0;background:#1d2a49;color:#eef2fb;font:17px/1.5 system-ui,sans-serif}
#panel{position:sticky;top:0;z-index:1;background:#1d2a49;border-bottom:1px solid #41537f;padding:14px 24px}
#panel div,#doc{max-width:860px;margin:auto} #where{color:#b3bfda;font-size:15px} #q{font-size:22px;font-weight:600;margin:4px 0}
#result{min-height:24px} .marks{display:flex;gap:10px;margin-top:6px}
button{font:inherit;color:inherit;background:none;border:1px solid #41537f;border-radius:8px;padding:6px 16px;cursor:pointer} button:hover{background:#293961}
#doc{background:#fbfcfe;color:#1a2232;padding:24px 40px 60vh;font:17px/1.55 ui-serif,Georgia,serif}
h3{font:600 19px system-ui,sans-serif;margin:26px 0 6px} .p{padding:6px 10px;margin:2px -10px;border-radius:6px;cursor:pointer}
.p:hover{background:#eef1f8} .listItem{padding-left:26px} .head{font-weight:600;padding:6px 0 0} .row{display:grid;grid-auto-flow:column;grid-auto-columns:1fr;gap:12px;font-size:15px}
pre{margin:0;white-space:pre-wrap;font-size:14px} code{font-size:.9em;background:#eef1f8;padding:0 3px;border-radius:3px}
.answer{background:#c9f2d3!important;outline:2px solid #1f9d4c} .wrong{background:#ffd5d5!important;outline:2px solid #c93838}
:focus-visible{outline:3px solid #ffb703;outline-offset:2px}</style></head><body>
<div id="panel"><div><span id="where"></span><div id="q"></div><div id="result">Click the passage that answers it.</div></div></div>
<div id="doc"></div>
<script>
const DOCS=__DOCS__; let d=0,i=0,t0=0,state='pick',done=new Set();
const $=s=>document.querySelector(s);
function next(){
  while(d<DOCS.length && (i>=DOCS[d].questions.length || done.has(DOCS[d].name+':'+DOCS[d].questions[i].n))){ if(i>=DOCS[d].questions.length){d++;i=0} else i++ }
  if(d>=DOCS.length){ $('#where').textContent=''; $('#q').textContent='All done. Go back to the terminal.'; $('#result').textContent=''; $('#doc').innerHTML=''; return }
  const doc=DOCS[d], q=doc.questions[i];
  if($('#doc').dataset.name!==doc.name){ $('#doc').innerHTML=doc.html; $('#doc').dataset.name=doc.name; scrollTo(0,0) }
  document.querySelectorAll('.answer,.wrong').forEach(e=>e.classList.remove('answer','wrong'));
  $('#where').textContent=`${doc.title}: document ${d+1} of ${DOCS.length}, question ${i+1} of ${doc.questions.length}`;
  $('#q').textContent=q.question; $('#result').textContent='Click the passage that answers it.'; state='pick'; t0=performance.now();
}
function pick(el){
  if(state!=='pick') return; state='mark';
  const q=DOCS[d].questions[i], id=+el.dataset.id, right=q.answers.includes(id), ms=Math.round(performance.now()-t0);
  q.answers.forEach(a=>document.querySelector(`.p[data-id="${a}"]`)?.classList.add('answer'));
  if(!right){ el.classList.add('wrong'); document.querySelector(`.p[data-id="${q.answers[0]}"]`)?.scrollIntoView({block:'center',behavior:'smooth'}) }
  $('#result').innerHTML=(right?'Right.':'Not that one. The green passage answers it.')+' Is this question fair? <span class="marks">'+
    ['fair','unfair','trivial'].map(m=>`<button data-mark="${m}">${m[0].toUpperCase()+m.slice(1)}</button>`).join('')+'</span>';
  pick.last={doc:DOCS[d].name,n:q.n,topic:q.topic,question:q.question,picked:id,answers:q.answers,right,ms};
}
async function mark(m){
  if(state!=='mark') return; state='saving';
  await fetch('/record',{method:'POST',body:JSON.stringify({...pick.last,mark:m})});
  done.add(pick.last.doc+':'+pick.last.n); i++; next();
}
document.addEventListener('click',e=>{const b=e.target.closest('button[data-mark]'); if(b) return mark(b.dataset.mark); const p=e.target.closest('.p'); if(p) pick(p)});
document.addEventListener('keydown',e=>{const p=e.target.closest?.('.p'); if(p&&(e.key==='Enter'||e.key===' ')){e.preventDefault();pick(p)}});
fetch('/done').then(r=>r.json()).then(keys=>{done=new Set(keys); next()});
</script></body></html>"""

def serve(port, records, paths):
    page = PAGE.replace("__DOCS__", json.dumps(documents(paths)).replace("</", "<\\/")).encode()
    records = pathlib.Path(records)

    class Handler(http.server.BaseHTTPRequestHandler):
        def send(self, body, kind):
            self.send_response(200); self.send_header("Content-Type", kind); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(body)
        def do_GET(self):
            if self.path == "/done":
                rows = [json.loads(l) for l in records.read_text().splitlines()] if records.exists() else []
                return self.send(json.dumps([f"{r['doc']}:{r['n']}" for r in rows]).encode(), "application/json")
            self.send(page, "text/html; charset=utf-8")
        def do_POST(self):
            row = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            with records.open("a") as f:
                f.write(json.dumps(row) + "\n")
            self.send(b"{}", "application/json")
        def log_message(self, *args):
            pass

    print(f"http://127.0.0.1:{port}/", flush=True)
    http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()

if __name__ == "__main__":
    if len(sys.argv) >= 5 and sys.argv[1] == "serve":
        serve(int(sys.argv[2]), sys.argv[3], sys.argv[4:])
    elif len(sys.argv) == 3 and sys.argv[1] == "report":
        print(json.dumps(report([json.loads(l) for l in pathlib.Path(sys.argv[2]).read_text().splitlines()]), indent=1))
    else:
        sys.exit(__doc__)
