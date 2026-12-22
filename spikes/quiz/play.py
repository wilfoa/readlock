"""Throwaway: play the quizzes as the app would run them, then judge each question.
usage: play.py [port=8771]   Saves out/judged.jsonl"""
import http.server, json, pathlib, sys, time
OUT = pathlib.Path(__file__).resolve().parent / "out"
PAGE = r"""<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width"><title>ReadLock quiz test</title>
<style>
:root{color-scheme:light}body{font:17px/1.5 -apple-system,sans-serif;background:#f4f5f9;color:#1c2436;margin:0}main{max-width:720px;margin:0 auto;padding:40px 20px 80px}
h1{font-size:26px;margin:0 0 6px}p{margin:8px 0}.muted{color:#566079}.card{background:#fff;border:1px solid #d5daE6;border-radius:12px;padding:22px;margin:18px 0}
button{font:inherit;padding:10px 16px;border-radius:9px;border:1px solid #aab3c8;background:#fff;color:inherit;cursor:pointer}button:hover{border-color:#2b4a9b}button.main{background:#2b4a9b;color:#fff;border-color:#2b4a9b}button[aria-pressed=true]{background:#dfe6fa;border-color:#2b4a9b}button:disabled{opacity:.5;cursor:default}
button:focus-visible,textarea:focus-visible{outline:3px solid #7e9bea;outline-offset:2px}.opt{display:block;width:100%;text-align:left;margin:9px 0}.q{font-size:19px;font-weight:600}
.right{border-left:4px solid #1d7a4b;padding-left:12px}.wrong{border-left:4px solid #b3372f;padding-left:12px}blockquote{margin:8px 0;padding:8px 12px;background:#fff6d6;border-radius:6px;font-size:15px}
textarea{font:inherit;font-size:15px;width:100%;box-sizing:border-box;margin-top:10px;border:1px solid #aab3c8;border-radius:8px;padding:8px}.row{display:flex;gap:8px;flex-wrap:wrap;margin-top:14px}
</style><main id=m tabindex=-1></main><script>
const m=document.getElementById('m');let docs,d,qs,i,answers,misses,round,start
const el=(t,c,x)=>{const e=document.createElement(t);if(c)e.className=c;if(x!=null)e.textContent=x;return e}
const btn=(x,f,c)=>{const b=el('button',c,x);b.onclick=f;return b}
const save=o=>fetch('save',{method:'POST',body:JSON.stringify({doc:d.doc,model:d.model,...o})}).then(r=>{if(!r.ok)throw 0}).catch(()=>alert('That answer wasn\'t saved. Is the server still running?'))
const show=(...x)=>{m.replaceChildren(...x);scrollTo(0,0);m.focus({preventScroll:true})}
function home(){show(el('h1','','ReadLock quiz test'),el('p','muted','Pick a document. Answer the whole set, then see what you missed. You then judge each question.'),...docs.map(x=>{const c=el('div','card');c.append(el('p','q',x.title),el('p','muted',x.points.length+' questions'),btn('Quiz me',()=>{d=x;round=1;misses=[];ask(x.points.map(p=>({p,w:'first'})))},'main'));return c}))}
function ask(list){qs=list;i=0;answers=[];question()}
function question(){start=Date.now();const {p,w}=qs[i],q=p[w],c=el('div','card');let picked=null;const next=btn(i+1<qs.length?'Next':'Finish',()=>{answers.push(picked);save({event:'answer',round,point:p.point,which:w,picked,right:q.right,seconds:Math.round((Date.now()-start)/1000)});++i<qs.length?question():results()},'main');next.disabled=true
 c.append(el('p','muted','Question '+(i+1)+' of '+qs.length),el('p','q',q.text));const os=q.options.map((o,k)=>{const b=btn(o,()=>{picked=k;next.disabled=false;os.forEach((x,j)=>x.setAttribute('aria-pressed',j===k))},'opt');b.setAttribute('aria-pressed',false);return b});c.append(...os);const r=el('div','row');r.append(next);c.append(r);show(el('h1','',d.title),c)}
function results(){const bad=qs.map((x,k)=>({...x,picked:answers[k]})).filter(x=>x.picked!==x.p[x.w].right);if(round===1)misses=bad
 const top=[el('h1','',bad.length?`${qs.length-bad.length} of ${qs.length} right`:'All right. The Mac would unlock now.')]
 if(bad.length)top.push(el('p','muted','Here is what you missed. You then get a new question on each of these points.'))
 const cards=bad.map(({p,w,picked})=>{const q=p[w],c=el('div','card');c.append(el('p','q',q.text));let e=el('div','wrong');e.append(el('p','muted','You chose'),el('p','',q.options[picked]),el('p','',q.mistakes[picked]));c.append(e);e=el('div','right');e.append(el('p','muted','Correct answer'),el('p','',q.options[q.right]),el('p','',q.why));c.append(e,el('p','muted','From the document'));q.quotes.forEach(t=>c.append(el('blockquote','',t)));return c})
 const r=el('div','row');if(bad.length&&round<2)r.append(btn('New questions on these',()=>{round++;ask(bad.map(x=>({p:x.p,w:'second'})))},'main'));else if(bad.length)top.push(el('p','','The app would keep going with more new questions. This test stops here.'))
 r.append(btn('Judge the questions',judge,bad.length&&round<2?'':'main'));show(...top,...cards,r)}
function judge(){const cards=d.points.flatMap(p=>(round>1&&misses.some(x=>x.p===p)?['first','second']:['first']).map(w=>{const q=p[w],c=el('div','card'),r=el('div','row'),t=el('textarea');t.rows=2;t.placeholder='Why? (optional)';t.setAttribute('aria-label','Why, optional');let v=null;const send=()=>v&&save({event:'judge',point:p.point,which:w,verdict:v,note:t.value})
 const bs=[['Good question','good'],['Too easy','easy'],['Doesn\'t matter','trivial'],['Unclear or unfair','unfair']].map(([x,k])=>{const b=btn(x,()=>{v=k;bs.forEach(y=>y.setAttribute('aria-pressed',y===b));send()});b.setAttribute('aria-pressed',false);return b});r.append(...bs);t.onchange=send
 c.append(el('p','q',q.text),el('p','','Answer: '+q.options[q.right]),el('p','muted','What it checks: '+p.point),r,t);return c}));const r=el('div','row');r.append(btn('Done, back to the documents',home,'main'));show(el('h1','','Would you trust these to end a lock?'),el('p','muted','Saved as you click.'),...cards,r)}
fetch('data').then(r=>r.json()).then(x=>{docs=x;home()})
</script>"""
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, body, kind, code=200):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path == "/": return self.send(PAGE.encode(), "text/html; charset=utf-8")
        if self.path != "/data": return self.send(b"", "text/plain", 404)
        docs = [json.loads(f.read_text()) for f in sorted(OUT.glob("*.opus.json"))]
        for d in docs: d["points"] = [p for p in d["points"] if p["chosen"]]
        self.send(json.dumps(sorted(docs, key=lambda d: "readlock" not in d["doc"])).encode(), "application/json")
    def do_POST(self):
        if self.headers.get("Origin", "").split("//")[-1] != self.headers.get("Host"): return self.send(b"", "text/plain", 403)
        row = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with (OUT / "judged.jsonl").open("a") as f: f.write(json.dumps({"at": round(time.time()), **row}, ensure_ascii=False) + "\n")
        self.send(b"ok", "text/plain")
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8771), H).serve_forever()
