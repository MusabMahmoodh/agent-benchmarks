"""usage: fuzz.py <binary> <seed> <steps>. Two servers share one data directory; a plain Python model says what must be stored."""
import glob, json, os, random, shutil, sqlite3, subprocess, sys, time, urllib.error, urllib.request
BIN, SEED, STEPS = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rnd = random.Random(SEED); D = f"/pp/data/fuzz-{os.getpid()}"; PORTS = [18711, 18712]
shutil.rmtree(D, ignore_errors=True); os.makedirs(D)
def call(i, fn, **args):
    r = urllib.request.Request(f"http://127.0.0.1:{PORTS[i]}/__jac/call/api/svc/{fn}", json.dumps({"args": args}).encode(), {"content-type": "application/json"})
    return json.loads(urllib.request.urlopen(r, timeout=30).read())["data"]
def start(i):
    p = subprocess.Popen([BIN], env=dict(os.environ, JAC_API_LISTEN=f"127.0.0.1:{PORTS[i]}", JAC_API_DATA=D), stdout=subprocess.DEVNULL, stderr=open(f"{D}/err{i}", "w"))
    for _ in range(400):
        try: call(i, "ping"); return p
        except OSError: time.sleep(0.05)
    sys.exit("server did not start: " + open(f"{D}/err{i}").read()[-800:])
P, M, E, G = {}, {}, {}, {}
def want():
    out = [f"P {k} {v['s']} {v['n']} {v['b']} {v['small']} {v['tiny']}" for k, v in P.items()]
    out += [f"E {a} {b} {w}" for (a, b), w in E.items()]
    out += [f"M {k} {float(v['f'])} {v['items']} {v['note']} {v['big']}" for k, v in M.items()]
    return sorted(out)
def check(where):
    for i in (0, 1):
        got = call(i, "state")
        if got != want():
            print(f"FAIL seed {SEED} {where} server {i}: got-want {sorted(set(got)-set(want()))[:3]} want-got {sorted(set(want())-set(got))[:3]}"); stop(); sys.exit(1)
def stop():
    for p in procs: p.terminate(); p.wait()
procs = [start(0), start(1)]; made = 0; count = {}
for step in range(STEPS):
    i = rnd.randrange(2); keys = list(P)
    op = rnd.choice(["put"] * 8 + ["bump"] * 2 + ["link"] * 3 + ["unlink", "allow", "fail", "drop", "make", "back", "back"]) if len(keys) > 3 else "make"
    count[op] = count.get(op, 0) + 1
    if op == "make":
        k = f"k{made}"; made += 1; call(i, "make", key=k)
        P[k] = dict(s="", n=0, b=False, small=0, tiny=0); M[k] = dict(f=0.0, items=[], note=None, big=0)
    elif op == "put":
        k = rnd.choice(keys); f = rnd.choice(["s", "n", "b", "small", "tiny", "f", "items", "note"]); v = rnd.randrange(3); call(i, "put", key=k, field=f, v=v)
        if f == "s": P[k][f] = f"v{v}"
        elif f == "b": P[k][f] = v % 2 == 1
        elif f == "small": P[k][f] = v - 3
        elif f in ("n", "tiny"): P[k][f] = v
        elif f == "f": M[k][f] = v / 4
        elif f == "items": M[k]["items"].append(v); M[k]["big"] = v
        else: M[k]["note"] = None if v == 0 else f"n{v}"
    elif op == "bump": k = rnd.choice(keys); call(i, "bump", key=k); P[k]["n"] += 1
    elif op == "link": a, b = rnd.choice(keys), rnd.choice(keys); w = rnd.randrange(3); call(i, "link", a=a, b=b, w=w); E[a, b] = w
    elif op == "unlink":
        if E: a, b = rnd.choice(list(E)); call(i, "unlink", a=a, b=b); del E[a, b]
    elif op == "allow": k = rnd.choice(keys); l = rnd.randrange(3); call(i, "allow", key=k, level=l); G[k] = l
    elif op == "back":
        k = rnd.choice(keys); j = rnd.randrange(2); a, b = rnd.choice(keys), rnd.choice(keys); kind = rnd.choice(["field", "edge", "grant"])
        def put(who, v):
            if kind == "field": call(who, "put", key=k, field="n", v=v); P[k]["n"] = v
            elif kind == "edge": call(who, "link", a=a, b=b, w=v); E[a, b] = v
            else: call(who, "allow", key=k, level=v); G[k] = v
        put(i, 1); call(i, "state"); call(i, "ping"); put(j, 2); put(i, 1); check(f"step {step} after back {kind} {'other' if i != j else 'same'} server")
        call(i, "bump", key=k); P[k]["n"] += 1
    elif op == "fail":
        try: call(i, "put_then_fail", key=rnd.choice(keys), v=99); sys.exit("did not fail")
        except urllib.error.HTTPError: pass
    elif op == "drop":
        k = rnd.choice(keys); call(i, "drop", key=k); del P[k], M[k]; G.pop(k, None)
        for e in [e for e in E if k in e]: del E[e]
    if step % 7 == 0: check(f"step {step} after {op}")
    if step % 60 == 59:
        j = rnd.randrange(2); procs[j].terminate(); procs[j].wait(); procs[j] = start(j); check(f"step {step} after a restart")
check("end"); stop()
procs = [start(0), start(1)]; check("after both restarted"); stop()
dbs = [f for f in glob.glob(D + "/**/*", recursive=True) if os.path.isfile(f) and open(f, "rb").read(15) == b"SQLite format 3"]
got = {}
for f in dbs:
    c = sqlite3.connect(f)
    for (t,) in c.execute("select name from sqlite_master where type='table'").fetchall():
        for row in c.execute(f'select * from "{t}"'):
            for v in row:
                if isinstance(v, str) and v.startswith('{"key"') and "tiny" in v: d = json.loads(v); got[d["key"]] = d.get("__grant")
bad = {k: (got.get(k, "absent"), G.get(k)) for k in P if got.get(k, "absent") != G.get(k)}
if bad: print(f"FAIL seed {SEED} stored grants (stored, wanted): {dict(list(bad.items())[:4])}"); sys.exit(1)
shutil.rmtree(D); print(f"ok seed {SEED}: {STEPS} steps {count}, {len(P)} nodes, {len(E)} edges, {len(G)} grants checked in the store")
