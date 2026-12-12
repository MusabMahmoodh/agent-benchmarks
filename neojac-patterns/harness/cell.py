"""One measured cell: start a built variant (1 or N copies), seed it, drive it, record time, CPU and PSS.

Runs inside the measurement container. Appends one JSON line per cell to the results file.
usage: cell.py --variant S0 --style call --op transfer --n 3000 --conc 8 --accounts 100 --hist 0
               [--copies 1] [--proxy] [--k 10] [--noise-k 0] [--rep 1] [--kind build] --out results.jsonl
"""

import argparse
import json
import os
import shutil
import signal
import socket
import subprocess
import time
import urllib.request

ROOT = "/pp"
TICK = os.sysconf("SC_CLK_TCK")


def post(url, body, timeout=600):
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def call(base, fn, args):
    return post(f"{base}/__jac/call/api/svc/{fn}", {"args": args})["data"]


def cpu_ticks(pids):
    total = 0
    for p in pids:
        with open(f"/proc/{p}/stat") as f:
            parts = f.read().rsplit(")", 1)[1].split()
        total += int(parts[11]) + int(parts[12])
    return total


def pss_kb(pids):
    total = 0
    for p in pids:
        with open(f"/proc/{p}/smaps_rollup") as f:
            for line in f:
                if line.startswith("Pss:"):
                    total += int(line.split()[1])
    return total


def wait_up(base, procs):
    for _ in range(600):
        if any(p.poll() is not None for p in procs):
            raise SystemExit("server exited at start")
        try:
            if call(base, "ping", {}) == "ok":
                return
        except Exception:
            time.sleep(0.1)
    raise SystemExit("server did not answer ping")


def haproxy_cfg(path, port, ports):
    lines = ["global", "  maxconn 4096", "defaults", "  mode http", "  timeout connect 5s",
             "  timeout client 300s", "  timeout server 300s", "  option http-keep-alive",
             f"frontend f", f"  bind 127.0.0.1:{port}", "  default_backend b",
             "backend b", "  balance roundrobin"]
    lines += [f"  server s{i} 127.0.0.1:{p} maxconn 256" for i, p in enumerate(ports)]
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", required=True)
    ap.add_argument("--style", default="call")
    ap.add_argument("--op", default="transfer")
    ap.add_argument("--n", default="3000")
    ap.add_argument("--conc", type=int, default=8)
    ap.add_argument("--accounts", type=int, default=100)
    ap.add_argument("--hot", type=int, default=10)
    ap.add_argument("--hist", type=int, default=0)
    ap.add_argument("--k", type=int, default=10)
    ap.add_argument("--copies", type=int, default=1)
    ap.add_argument("--proxy", action="store_true")
    ap.add_argument("--noise-k", type=int, default=0)
    ap.add_argument("--kind", default="build")
    ap.add_argument("--rep", type=int, default=1)
    ap.add_argument("--tag", default="")
    ap.add_argument("--restart", action="store_true")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    if shutil.disk_usage("/pp").free < 1_300_000_000:
        raise SystemExit("STOP: under 1.3 GB free on the disk")

    binary = f"{ROOT}/sample/{a.variant}/dist/api-linux-x86_64"
    if a.kind == "release":
        binary = f"{ROOT}/sample/{a.variant}/dist-release/api-linux-x86_64"
    data = f"{ROOT}/data/{a.variant}"
    shutil.rmtree(data, ignore_errors=True)
    os.makedirs(data)
    ports = [18601 + i for i in range(a.copies)]
    procs = []
    log = open(f"{ROOT}/logs/server.log", "a")

    def start():
        for p in ports:
            with socket.socket() as probe:
                probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                try:
                    probe.bind(("127.0.0.1", p))
                except OSError:
                    raise SystemExit(f"STOP: port {p} is taken by another server")
            env = dict(os.environ, JAC_API_LISTEN=f"127.0.0.1:{p}", JAC_API_DATA=data, JAC_TICKS_OFF="all")
            procs.append(subprocess.Popen([binary], env=env, stdout=log, stderr=subprocess.STDOUT))

    start()
    hap = None
    front = ports[0]
    try:
        for p in ports:
            wait_up(f"http://127.0.0.1:{p}", procs)
        if a.proxy:
            front = 18600
            haproxy_cfg(f"{ROOT}/logs/haproxy.cfg", front, ports)
            hap = subprocess.Popen(["/usr/sbin/haproxy", "-db", "-f", f"{ROOT}/logs/haproxy.cfg"], stdout=log,
                                   stderr=subprocess.STDOUT)
            wait_up(f"http://127.0.0.1:{front}", procs)
        base = f"http://127.0.0.1:{front}"
        direct = f"http://127.0.0.1:{ports[0]}"
        call(direct, "setup", {"n": a.accounts, "start": 1_000_000})
        t_seed = time.time()
        done = 0
        while done < a.hist:
            step = min(10_000, a.hist - done)
            call(direct, "seed", {"first": done, "count": step, "n": a.accounts})
            done += step
        seed_s = time.time() - t_seed
        if a.restart:
            for p in procs:
                p.terminate()
            for p in procs:
                p.wait(timeout=60)
            procs.clear()
            start()
            for p in ports:
                wait_up(f"http://127.0.0.1:{p}", procs)
        before = call(direct, "audit", {})
        pids = [p.pid for p in procs]
        pss_before = pss_kb(pids)
        noise = None
        if a.noise_k:
            noise = subprocess.Popen(["node", f"{ROOT}/harness/drive.mjs", base, a.style, "bulk", "t100000",
                                      "1", str(a.accounts), str(a.hot), str(a.noise_k)],
                                     cwd="/opt/ledger", stdout=subprocess.PIPE, text=True)
            time.sleep(1.0)
        c0 = cpu_ticks(pids)
        t0 = time.time()
        r = subprocess.run(["node", f"{ROOT}/harness/drive.mjs", base, a.style, a.op, a.n, str(a.conc),
                            str(a.accounts), str(a.hot), str(a.k)],
                           cwd="/opt/ledger", capture_output=True, text=True, timeout=3600)
        wall = time.time() - t0
        c1 = cpu_ticks(pids)
        noise_out = None
        if noise:
            noise.send_signal(signal.SIGTERM)
            try:
                noise_out = noise.communicate(timeout=30)[0].strip()
            except subprocess.TimeoutExpired:
                noise.kill()
        drive = json.loads(r.stdout.strip().splitlines()[-1]) if r.stdout.strip() else {"error": r.stderr[-400:]}
        pss_after = pss_kb(pids)
        after = call(direct, "audit", {})
        reqs = drive.get("ok", 0) + drive.get("refused", 0)
        moved = after["txs"] - before["txs"]
        books = after["total"] == before["total"] and (a.op != "transfer" or moved == drive.get("ok", 0))
        row = {
            "variant": a.variant, "style": a.style, "op": a.op, "n": a.n, "conc": a.conc,
            "accounts": a.accounts, "hist": a.hist, "k": a.k, "copies": a.copies, "proxy": a.proxy,
            "noise_k": a.noise_k, "kind": a.kind, "rep": a.rep, "tag": a.tag, "restart": a.restart,
            "drive": drive, "wall_s": round(wall, 2), "seed_s": round(seed_s, 2),
            "cpu_ms_per_req": round(1000 * (c1 - c0) / TICK / max(1, reqs), 3),
            "cpu_s": round((c1 - c0) / TICK, 2),
            "pss_mb_before": round(pss_before / 1024, 1), "pss_mb_after": round(pss_after / 1024, 1),
            "audit_before": before, "audit_after": after, "books_exact": books,
            "neojac": os.environ.get("PP_NEOJAC", ""), "client": "undici (node 22) in the same container",
            "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        }
        if noise_out:
            row["noise"] = json.loads(noise_out.splitlines()[-1])
        with open(a.out, "a") as f:
            f.write(json.dumps(row) + "\n")
        print(json.dumps({k: row[k] for k in ("variant", "op", "conc", "hist", "copies", "rep")}),
              json.dumps(drive), "cpu/req", row["cpu_ms_per_req"], "pss", row["pss_mb_after"], "books", books)
    finally:
        if hap:
            hap.terminate()
            hap.wait()
        for p in procs:
            p.terminate()
        for p in procs:
            try:
                p.wait(timeout=20)
            except subprocess.TimeoutExpired:
                p.kill()
        shutil.rmtree(data, ignore_errors=True)


if __name__ == "__main__":
    main()
