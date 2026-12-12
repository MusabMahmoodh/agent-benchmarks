"""Run one named group of cells, repetitions interleaved. usage: matrix.py <group> [reps]"""
import json, subprocess, sys, time

C = (1, 8, 64)
SERVE = (("S0", "call"), ("R1", "rest"), ("R2", "raw"))


def c(v, **k):
    return dict(variant=v, **k)


G = {
    "core": [c(v, op="transfer", conc=n, n="t8") for n in C for v in ("G0", "G1", "G2", "S0", "S1", "S2", "S3")]
    + [c(v, op=o, conc=8, n="t6") for o in ("balance", "recent") for v in ("G0", "G1", "G2", "S0", "S1")],
    "growth": [c(v, op=o, conc=1, n="t5", hist=h) for h in (0, 1000, 10000, 30000)
               for o in ("balance", "transfer") for v in ("G0", "G2", "S0")]
    + [c("G0", op=o, conc=1, n="t5", hist=h, restart=True) for h in (1000, 10000, 30000) for o in ("balance", "transfer")]
    + [c("S0", op=o, conc=1, n="t5", hist=100000) for o in ("balance", "transfer")],
    "find": [c(v, op="balance", conc=1, n="t5", accounts=m) for m in (100, 1000, 10000) for v in ("G0", "G1", "S0")],
    "serve": [c(v, style=s, op="balance", conc=n, n="t6") for n in C for v, s in SERVE]
    + [c(v, style=s, op="bulk", k=1000, conc=1, n="t6") for v, s in SERVE],
    "reply": [c("S0", op="bulk", k=k, conc=1, n="t6") for k in (1, 100, 1000, 10000, 50000)]
    + [c("S0", op="balance", conc=8, n="t8", noise_k=k) for k in (0, 1000, 10000, 50000)],
    "copies": [c(v, op=o, conc=64, n="t8", copies=n, proxy=p) for o in ("transfer", "balance") for v in ("S0", "S1")
               for n, p in ((1, False), (1, True), (2, True), (4, True), (6, True))],
    "release": [c(v, style=s, op=o, conc=8, n="t6", kind=k) for v, s in (("G0", "call"), ("S0", "call"), ("R2", "raw"))
                for o in ("transfer", "balance", "bulk") for k in ("build", "release")],
    "batch": [c(v, op="transfer", conc=n, n="t8") for n in C for v in ("S0", "S3", "S2", "S4")],
    "extra": [c("S4", op="transfer", conc=n, n="t8") for n in C] + [c("S2", op="transfer", conc=n, n="t8") for n in C]
    + [c(v, op="recent", conc=1, n="t5", hist=10000, k=10) for v in ("G0", "G2", "S0")]
    + [c("G0", op="recent", conc=1, n="t5", hist=10000, k=10, restart=True)]
    + [c(v, op="ping", conc=n, n="t5") for n in (1, 8) for v in ("G0", "S0")],
}


def main():
    group = sys.argv[1]
    reps = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    out, t0, bad = f"/pp/results/{group}.jsonl", time.time(), 0
    for rep in range(1, reps + 1):
        for x in G[group]:
            a = ["python3", "/pp/harness/cell.py", "--out", out, "--rep", str(rep), "--tag", group]
            for k, v in x.items():
                f = "--" + k.replace("_", "-")
                a += ([f] if v else []) if isinstance(v, bool) else [f, str(v)]
            try:
                r = subprocess.run(a, capture_output=True, text=True, timeout=900)
                print(r.stdout.strip() or "FAIL " + json.dumps(x) + " " + r.stderr.strip()[-300:], flush=True)
                bad += r.returncode != 0
                if "STOP:" in r.stderr:
                    sys.exit("DISK-GUARD stopped the group")
            except subprocess.TimeoutExpired:
                bad += 1
                subprocess.run(["pkill", "-f", "dist[^ ]*/api-linux"])
                with open(out, "a") as f:
                    f.write(json.dumps(dict(x, rep=rep, tag=group, timeout_s=900)) + "\n")
                print("TIMEOUT", json.dumps(x), flush=True)
    print(f"GROUP-DONE {group} bad={bad} {time.time() - t0:.0f}s", flush=True)


if __name__ == "__main__":
    main()
