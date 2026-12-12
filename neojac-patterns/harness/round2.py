"""In pp-box: graph store now / compare trial / let-go trial / sqlite3, one client. usage: round2.py <reps> <out>"""
import hashlib, http.client, json, os, shutil, subprocess, sys, time
from statistics import median
ARMS = {"graph": ("r2-now", {}), "graph-glance": ("r2-glance", {}), "graph-letgo": ("r2-letgo", {"JAC_TRIAL_LETGO": "svc.Tx"}), "sqlite3": ("r2-sql", {})}
CFG = [(100, 30000), (10000, 30000)]
OPS = [("balance", lambda i, n: {"aid": f"a{i * 37 % n}"}), ("recent", lambda i, n: {"aid": f"a{i * 37 % n}", "k": 10}), ("within", lambda i, n: {"aid": f"a{i * 37 % n}", "hops": 3}),
       ("transfer", lambda i, n: {"src": f"a{i * 37 % n}", "dst": f"a{(i * 37 + 11) % n}", "amt": 1, "key": f"k{i}"})]
def call(f, a, t=900):
    c = http.client.HTTPConnection("127.0.0.1", 18991, timeout=t); c.request("POST", "/__jac/call/api/svc/" + f, json.dumps({"args": a}), {"content-type": "application/json"})
    r = c.getresponse(); b = r.read(); c.close(); assert r.status == 200, (f, r.status, b[:300]); return json.loads(b)["data"]
reps, out = int(sys.argv[1]), sys.argv[2]; only = sys.argv[3].split(",") if len(sys.argv) > 3 else list(ARMS)
for rep in range(1, reps + 1):
    for n, h in CFG:
        for arm in only:
            assert shutil.disk_usage("/pp").free > 1_300_000_000, "DISK"
            d = "/pp/data/r2"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d); b, env = ARMS[arm]
            p = subprocess.Popen([f"/pp/r2/{b}"], env=dict(os.environ, JAC_API_LISTEN="127.0.0.1:18991", JAC_API_DATA=d, JAC_TICKS_OFF="all", **env), stdout=open("/pp/logs/r2-server.log", "a"), stderr=subprocess.STDOUT)
            try:
                for _ in range(200):
                    try: call("ping", {}); break
                    except OSError: time.sleep(.05)
                t = time.time(); call("setup", {"n": n, "start": 1000000})
                for i in range(0, h, 10000): call("mesh", {"first": i, "count": 10000, "n": n})
                row = dict(arm=arm, accounts=n, hist=h, rep=rep, seed_s=round(time.time() - t, 1), ops={})
                for op, args in OPS:
                    v, ans, end, i = [], hashlib.sha256(), time.time() + 5, 0
                    while i < 12 or time.time() < end:
                        t = time.perf_counter(); r = call(op, args(i, n)); v.append((time.perf_counter() - t) * 1000)
                        if i < 12: ans.update(json.dumps(r).encode())
                        i += 1
                    v.sort(); row["ops"][op] = dict(n=len(v), p50=round(median(v), 2), p99=round(v[int(len(v) * .99)], 2), answers=ans.hexdigest()[:12])
                a = call("audit", {}); row["total"] = a["total"]; row["txs_ok"] = a["txs"] == h - (h - a["txs"] + row["ops"]["transfer"]["n"]) + row["ops"]["transfer"]["n"] and a["txs"] >= row["ops"]["transfer"]["n"]; row["txs"] = a["txs"]
                row["rss_mb"] = round(int([l for l in open(f"/proc/{p.pid}/status") if l.startswith("VmRSS")][0].split()[1]) / 1024, 1)
            except Exception as e: row = dict(arm=arm, accounts=n, hist=h, rep=rep, error=repr(e)[:400])
            finally: p.kill(); p.wait()
            open(out, "a").write(json.dumps(row) + "\n"); print(json.dumps(row), flush=True)
print("ROUND2-DONE", flush=True)
