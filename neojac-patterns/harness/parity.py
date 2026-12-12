"""Run the fixed request sequence against every variant and compare the answers with G0's."""
import json, os, shutil, subprocess, sys, time
sys.path.insert(0, "/pp/harness")
import cell
runs = [("G0","call"),("G1","call"),("G2","call"),("S0","call"),("S1","call"),("S2","call"),("S3","call"),("R1","call"),("R1","rest"),("R2","call"),("R2","raw")]
if len(sys.argv) > 1:
    runs = [tuple(x.split(":")) for x in sys.argv[1:]]
first = None
for v, style in runs:
    d = f"/pp/data/parity-{v}"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    env = dict(os.environ, JAC_API_LISTEN="127.0.0.1:18590", JAC_API_DATA=d, JAC_TICKS_OFF="all")
    log = open(f"/pp/logs/parity-{v}.log", "w")
    p = subprocess.Popen([f"/pp/sample/{v}/dist/api-linux-x86_64"], env=env, stdout=log, stderr=log)
    try:
        cell.wait_up("http://127.0.0.1:18590", [p])
        r = subprocess.run(["node", "/opt/ledger/pp-parity.mjs", "http://127.0.0.1:18590", style], capture_output=True, text=True, timeout=300, cwd="/opt/ledger")
        if r.returncode:
            print(v, style, "FAILED", r.stderr[-500:]); continue
        ans = json.loads(r.stdout)
        first = first or ans
        bad = [(i, a, b) for i, (a, b) in enumerate(zip(first, ans)) if a != b]
        print(v, style, "same" if not bad else f"DIFFERS at {len(bad)}: {str(bad[0])[:400]}", "answers", len(ans))
        if not bad and v == "G0":
            trues = sum(1 for s, x in ans[2:122] if x is True); print("  transfers true/false:", trues, 120 - trues, "audit", ans[-2], "recent rows", len(ans[-4][1]))
    finally:
        p.terminate(); p.wait(); shutil.rmtree(d, ignore_errors=True)
