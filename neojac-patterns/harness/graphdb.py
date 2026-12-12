"""Raw engines, no server, CPython: the same 10,000 accounts and 30,000 transfers; accounts within 3 transfers, and one balance. Kuzu (embedded graph database) and sqlite3."""
import json, os, shutil, sqlite3, sys, time
from statistics import median
import kuzu
D = "/pp/data/gdb"; shutil.rmtree(D, ignore_errors=True); os.makedirs(D); N, H = int(sys.argv[1]), 30000
T = [(i, f"a{i % N}", f"a{(i * 7919 + (i // N) * 101 + 13) % N}") for i in range(H)]; T = [t for t in T if t[1] != t[2]]
s = sqlite3.connect(D + "/s.db"); s.execute("CREATE TABLE accounts (aid TEXT PRIMARY KEY, bal INTEGER)"); s.execute("CREATE TABLE txs (id INTEGER PRIMARY KEY, src TEXT, dst TEXT, amt INTEGER)")
s.execute("CREATE INDEX a ON txs (src, id)"); s.execute("CREATE INDEX b ON txs (dst, id)")
s.executemany("INSERT INTO accounts VALUES (?, 1000000)", [(f"a{i}",) for i in range(N)]); s.executemany("INSERT INTO txs VALUES (?, ?, ?, 0)", T); s.commit()
open(D + "/acc.csv", "w").writelines(f"a{i},1000000\n" for i in range(N)); open(D + "/tx.csv", "w").writelines(f"{a},{b},{i}\n" for i, a, b in T)
k = kuzu.Connection(kuzu.Database(D + "/k")); k.execute("CREATE NODE TABLE Acct (aid STRING PRIMARY KEY, bal INT64)"); k.execute("CREATE REL TABLE Tx (FROM Acct TO Acct, id INT64)")
k.execute(f"COPY Acct FROM '{D}/acc.csv' (header=false)"); k.execute(f"COPY Tx FROM '{D}/tx.csv' (header=false)")
def sw(a):
    seen, f = {a}, [a]
    for _ in range(3):
        g = []
        for x in f:
            for (o,) in s.execute("SELECT dst FROM txs WHERE src = ? UNION SELECT src FROM txs WHERE dst = ?", (x, x)).fetchall():
                if o not in seen: seen.add(o); g.append(o)
        f = g
    return sorted(seen)
pw = k.prepare("MATCH (a:Acct {aid: $a})-[:Tx* SHORTEST 1..3]-(b:Acct) RETURN DISTINCT b.aid"); pb = k.prepare("MATCH (a:Acct {aid: $a}) RETURN a.bal")
def kw(a):
    r = k.execute(pw, {"a": a}); out = {a}
    while r.has_next(): out.add(r.get_next()[0])
    return sorted(out)
def kb(a): return k.execute(pb, {"a": a}).get_next()[0]
def sb(a): return s.execute("SELECT bal FROM accounts WHERE aid = ?", (a,)).fetchone()[0]
assert all(sw(f"a{i * 37 % N}") == kw(f"a{i * 37 % N}") for i in range(10)); assert kb("a7") == sb("a7")
for name, f in (("within sqlite3", sw), ("within kuzu", kw), ("balance sqlite3", sb), ("balance kuzu", kb)):
    meds = []
    for rep in range(5):
        v = []
        for i in range(60):
            t = time.perf_counter(); f(f"a{i * 37 % N}"); v.append((time.perf_counter() - t) * 1000)
        meds.append(median(v))
    print(json.dumps(dict(accounts=N, what=name, p50_ms_min=round(min(meds), 3), p50_ms_median=round(median(meds), 3), p50_ms_max=round(max(meds), 3), kuzu=kuzu.__version__, sqlite=sqlite3.sqlite_version)), flush=True)
