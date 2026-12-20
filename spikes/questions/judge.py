"""usage: judge.py <output.html> <questions.json>...   A page for marking each claim and decision fair, unfair or trivial.
The page goes to the local mockup server, which records every click on a data-choice element."""
import hashlib, html, json, pathlib, re, sys

e = html.escape

def marks(key):
    return '<div class="marks" data-key="%s">%s</div>' % (key, "".join(
        f'<button data-choice="{key}:{m}">{m.capitalize()}</button>' for m in ("fair", "unfair", "trivial")))

def wording(label, w):
    return f'<p><span>{label}</span> {e(w["text"])} <b>{"True" if w["answer"] else "False"}</b></p>'

def page(files):
    sections = []
    for n, f in enumerate(files):
        data = json.loads(pathlib.Path(f).read_text())
        title = re.sub(r"^[\d-]+|\.[^.]+\.json$", "", pathlib.Path(f).name).replace("-", " ")
        body = [f"<h2>{e(title)}</h2>"]
        for i, c in enumerate(data["claims"]):
            body.append(f'<article>{wording("Claim", c["first"])}{wording("If missed", c["second"])}<blockquote>{e(c["quote"])}</blockquote>{marks(f"{n}-claim-{i}")}</article>')
        for i, d in enumerate(data["decisions"]):
            options = "".join(f'<li{" class=chosen" if o == d["document_choice"] else ""}>{e(o)}</li>' for o in d["options"])
            body.append(f'<article><p><span>Decision</span> {e(d["question"])}</p><ul>{options}</ul><p><span>Reason given</span> {e(d["reason"])}</p><blockquote>{e(d["quote"])}</blockquote>{marks(f"{n}-decision-{i}")}</article>')
        sections.append("<section>" + "".join(body) + "</section>")
    body = "".join(sections)
    # The id keeps one page's saved marks from showing up on another.
    return TEMPLATE.replace("{{ID}}", hashlib.sha256(body.encode()).hexdigest()[:16]).replace("{{SECTIONS}}", body)

TEMPLATE = """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Are these questions fair?</title><style>
body{margin:0;background:#1d2a49;color:#eef2fb;font:17px/1.5 system-ui,sans-serif}
header{position:sticky;top:0;background:#1d2a49;border-bottom:1px solid #41537f;padding:16px 24px}
header div,section{max-width:820px;margin:auto} header b{color:#ffe14d;font-variant-numeric:tabular-nums}
h1{font-size:24px;margin:0} h2{font-size:26px;margin:48px 0 8px} section{padding:0 24px 40px}
article{border-top:1px solid #41537f;padding:22px 0} p{margin:0 0 8px} span{color:#b3bfda} ul{margin:0 0 8px} .chosen{color:#ffe14d;font-weight:600}
blockquote{margin:12px 0;padding:10px 16px;background:#fbfcfe;color:#1a2232;font:16px/1.5 ui-serif,Georgia,serif;overflow-wrap:anywhere}
.marks{display:flex;gap:10px} button{font:inherit;color:inherit;background:none;border:1px solid #41537f;border-radius:8px;padding:8px 18px;cursor:pointer}
button:hover{background:#293961} button[aria-pressed=true]{background:#ffe14d;border-color:#ffe14d;color:#1a2232;font-weight:600}
:focus-visible{outline:3px solid #ffe14d;outline-offset:3px}</style></head><body>
<header><div><h1>Are these questions fair?</h1>Fair: answerable from the document, and worth knowing before you approve. Trivial: true, but who cares. Unfair: wrong, ambiguous or a trick. <b id="left"></b></div></header>
{{SECTIONS}}
<script>
const all=[...document.querySelectorAll('.marks')], key='judge:{{ID}}'; let saved={}; try{saved=JSON.parse(localStorage.getItem(key))||{}}catch{}
function show(){all.forEach(m=>m.querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',saved[m.dataset.key]===b.dataset.choice)));
 const n=all.filter(m=>!saved[m.dataset.key]).length; document.getElementById('left').textContent=n?n+' left':'All done. Go back to the terminal.'}
document.addEventListener('click',e=>{const b=e.target.closest('.marks button'); if(!b)return; saved[b.parentElement.dataset.key]=b.dataset.choice; localStorage.setItem(key,JSON.stringify(saved)); show()}); show();
</script></body></html>"""

if __name__ == "__main__":
    if len(sys.argv) < 3 or not sys.argv[1].endswith(".html"):   # or it would write the page over the first questions file
        sys.exit(__doc__)
    pathlib.Path(sys.argv[1]).write_text(page(sys.argv[2:]))
