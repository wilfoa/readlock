"""usage: fake_app.py <socket> <approved|none|close> <delay seconds> <log>
Stands in for the ReadLock app: logs each request, waits, then answers it (or hangs up, for close)."""
import json, os, socket, sys, threading, time

path, verdict, delay, log = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]

def serve(conn):
    with conn, conn.makefile("rwb") as f:
        request = json.loads(f.readline())
        with open(log, "a") as out:
            out.write(json.dumps(request) + "\n")
        time.sleep(delay)
        if verdict != "close":
            f.write(json.dumps({"id": request["id"], "verdict": verdict}).encode() + b"\n"); f.flush()

if os.path.exists(path):
    os.unlink(path)
server = socket.socket(socket.AF_UNIX); server.bind(path); server.listen()
print("ready", flush=True)
while True:
    conn, _ = server.accept()
    threading.Thread(target=serve, args=(conn,), daemon=True).start()
