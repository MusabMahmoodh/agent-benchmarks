"""Diagnose the multi-process stall: 2 copies sharing one database, 64 transfers in flight. While it runs,
sample where each server thread waits; report max latency. usage: stall.py <label> <binary> <seconds>"""
import collections, json, os, shutil, subprocess, sys, time
sys.path.insert(0, "/pp/harness"); import cell
label, binary, secs = sys.argv[1:4]
for rep in range(1, 4):
    d = "/pp/data/stall"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d); ports = [18611, 18612]
    log = open(f"/pp/logs/stall-{label}.log", "a")
    ps = [subprocess.Popen([binary], env=dict(os.environ, JAC_API_LISTEN=f"127.0.0.1:{p}", JAC_API_DATA=d, JAC_TICKS_OFF="all"), stdout=log, stderr=log) for p in ports]
    h = None
    try:
        for p in ports: cell.wait_up(f"http://127.0.0.1:{p}", ps)
        cell.haproxy_cfg("/pp/logs/stall.cfg", 18610, ports)
        h = subprocess.Popen(["/usr/sbin/haproxy", "-db", "-f", "/pp/logs/stall.cfg"], stdout=log, stderr=log)
        cell.wait_up("http://127.0.0.1:18610", ps)
        cell.call("http://127.0.0.1:18611", "setup", {"n": 100, "start": 1000000})
        c = subprocess.Popen(["node", "/pp/harness/drive.mjs", "http://127.0.0.1:18610", "call", "transfer", "t" + secs, "64", "100", "10", "10"], stdout=subprocess.PIPE, text=True)
        idle, last, shown = 0, None, False
        while c.poll() is None:
            time.sleep(0.25); t = [cell.cpu_ticks([p.pid]) for p in ps]
            still = last is not None and any(a - b <= 1 for a, b in zip(t, last)); last = t
            idle = idle + 1 if still else 0
            if idle == 3 and not shown:
                shown = True
                for p in ps:
                    w = collections.Counter()
                    for tid in os.listdir(f"/proc/{p.pid}/task"):
                        try: w[open(f"/proc/{p.pid}/task/{tid}/syscall").read().split()[0]] += 1
                        except OSError as e: w[type(e).__name__] += 1
                    print(f"  stalled pid {p.pid} cpu ticks {t}: threads by syscall number {dict(w)}", flush=True)
        print(label, "rep", rep, c.stdout.read().strip(), flush=True)
    finally:
        for x in ps + ([h] if h else []): x.kill()
        for x in ps + ([h] if h else []): x.wait()
        shutil.rmtree(d, ignore_errors=True)
