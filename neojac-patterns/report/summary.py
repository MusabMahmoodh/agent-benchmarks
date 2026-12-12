"""Summarize results/*.jsonl: min / median / max per cell. usage: summary.py <group>..."""
import json, sys, pathlib
from statistics import median
D = pathlib.Path(__file__).parent.parent / "results"
KEYS = ("variant", "style", "op", "conc", "accounts", "hist", "restart", "k", "copies", "proxy", "noise_k", "kind")

def load(group):
    cells = {}
    for line in open(D / f"{group}.jsonl"):
        r = json.loads(line)
        cells.setdefault(tuple(r.get(k) for k in KEYS), []).append(r)
    return cells

def mmm(v):
    return min(v), median(v), max(v)

if __name__ == "__main__":
    for g in sys.argv[1:]:
        print("==", g)
        for key, rs in load(g).items():
            good = [r for r in rs if "drive" in r and "rps" in r["drive"]]
            name = " ".join(f"{k}={v}" for k, v in zip(KEYS, key) if v not in (None, False, 0) and not (k, v) in (("style", "call"), ("kind", "build"), ("copies", 1), ("k", 10), ("accounts", 100)))
            if not good: print(name, "NO RESULT", rs); continue
            q = lambda f: mmm([f(r) for r in good])
            rps, p50, p99 = (q(lambda r, x=x: r["drive"][x]) for x in ("rps", "p50", "p99"))
            cpu, pss = q(lambda r: r["cpu_ms_per_req"])[1], q(lambda r: r["pss_mb_after"])[1]
            flags = "" if all(r["books_exact"] and not r["drive"]["err"] for r in good) else f" BOOKS/ERR {[ (r['books_exact'], r['drive']['err']) for r in good]}"
            print(f"{name:62} n={len(good)} rps {rps[0]:.0f}/{rps[1]:.0f}/{rps[2]:.0f} p50 {p50[1]:.2f} p99 {p99[1]:.2f} cpu {cpu:.2f} pss {pss:.0f}{flags}")
