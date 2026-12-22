#!/usr/bin/env python3
"""Stands in for `claude -p` in the quiz. The right option always says "The right one". $FAKE_CLAUDE: down (fails), slow (never answers), stuck (slow, and ignores being told to stop) or verbose (answers with every message)."""
import json, os, re, signal, sys, time
if os.environ.get("FAKE_CLAUDE") == "stuck": signal.signal(signal.SIGTERM, signal.SIG_IGN)
args, prompt = sys.argv[1:], sys.stdin.read()
assert args[args.index("--tools") + 1] == "" and json.loads(args[args.index("--settings") + 1]) == {"disableAllHooks": True}, args
log = os.environ.get("FAKE_CLAUDE_LOG")
schema = args[args.index("--json-schema") + 1]
kind = "guess" if '"percent"' in schema else "read" if '"choice"' in schema else "write"
if log:
    with open(log, "a") as f: f.write(json.dumps({"kind": kind, "model": args[args.index("--model") + 1], "cwd_empty": not os.listdir("."), "own_system_prompt": "--system-prompt" in args, "pid": os.getpid(),
                                         "claude_code": sorted(k for k in os.environ if k.startswith("CLAUDE_CODE_"))}) + "\n")
mode = os.environ.get("FAKE_CLAUDE", "")
if mode == "down": sys.exit(1)
if mode in ("slow", "stuck"): time.sleep(600)
time.sleep(float(os.environ.get("FAKE_CLAUDE_DELAY", "0")))
if kind == "guess": out = {"percent": [25, 25, 25, 25]}
elif kind == "read": out = {"answers": [{"choice": int(n), "problem": ""} for n in re.findall(r"^\s*(\d)\. The right one$", prompt, re.M)]}
else:
    quote = " ".join(re.search(r'<document name="[^"]*">\s*(?:#[^\n]*\n)?\s*(.+)', prompt).group(1).split()[:6])
    fresh = "<already_asked>" in prompt
    def q(name): return {"text": f"{name}?", "options": ["Wrong A", "The right one", "Wrong B", "Wrong C"], "right": 1, "why": "Because it says so.", "mistakes": ["Not A.", "", "Not B.", "Not C."], "quotes": [quote]}
    names = re.findall(r"^- (.+)$", prompt.split("exactly these, in this order:")[1].split("\n\n")[0], re.M) if fresh else [f"{re.search(r'^- ([a-z-]+): ', prompt.split('Only these points:')[1], re.M).group(1)} {2 if 'leave out' in prompt else 1}"]
    out = {"points": [{"point": n, "first": q(f"{n} {'third' if fresh else 'first'}"), "second": q(f"{n} {'fourth' if fresh else 'second'}")} for n in names]}
result = {"type": "result", "structured_output": out, "total_cost_usd": 0.01}
print(json.dumps([{"type": "system"}, {"type": "assistant"}, result] if mode == "verbose" else result))
