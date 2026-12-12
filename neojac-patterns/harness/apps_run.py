"""On the rig host: each archived app in a fresh container with fresh data, 3 interleaved runs."""
import json, os, re, shutil, subprocess, sys, time
P = "/srv/patternperf"
ARMS = {  # arm: (app folder, edits to start.sh, jobs)
    "l1": ("l1", [], ["transfer", "me", "/healthz"]),
    "l3": ("l3", [], ["transfer", "me", "/healthz"]),
    "l3-one-copy": ("l3", [('PORTS="8101 8102 8103 8104 8105 8106"', 'PORTS="8101"')], ["transfer", "me"]),
    "l3-no-writer": ("l3", [(" LEDGER_WRITER=127.0.0.1:8098", "")], ["transfer"]),
    "canvas": ("canvas", [], ["/healthz"]),
    "drop": ("drop", [], ["/healthz", "/api/events"]),
}
def sh(*a, **k): return subprocess.run(a, capture_output=True, text=True, **k)
def dx(cmd, **k): return sh("docker", "exec", "pp-app", "bash", "-c", cmd, **k)
only = sys.argv[1].split(",") if len(sys.argv) > 1 else list(ARMS)
for rep in (1, 2, 3):
    for arm in only:
        app, edits, jobs = ARMS[arm]
        for job in jobs:
            for conc in (1, 8, 64):
                w = f"{P}/apps/{app}"; sh("docker", "rm", "-f", "pp-app")
                sh("docker", "run", "--rm", "-u", "0", "-v", f"{w}:/work", "ledgerbench:1", "bash", "-c", "rm -rf /work/app/data /work/app/logs")
                if shutil.disk_usage("/").free < 1_300_000_000: sys.exit("DISK-GUARD")
                s = open(f"{w}/start.sh").read()
                for o, n in edits:
                    assert s.count(o) == 1, (arm, o); s = s.replace(o, n)
                open(f"{w}/start-pp.sh", "w").write(s)
                r = sh("docker", "run", "-d", "--name", "pp-app", "--init", "--cpus", "6", "--memory", "8g", "--ulimit", "nofile=65536:65536", "-u", "agent", "-e", "HOME=/pp/nj",
                       "-e", "NEOJAC_CACHE_DIR=/pp/cache", "-e", "PATH=/pp/nj/.local/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/bin", "-v", f"{P}:/pp", "-v", f"{w}:/work", "ledgerbench:1", "sleep", "infinity")
                st = dx("bash /work/start-pp.sh; for i in $(seq 60); do curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null && exit 0; sleep 0.5; done; exit 9", timeout=180)
                row = {"arm": arm, "job": job, "conc": conc, "rep": rep, "ts": time.strftime("%FT%TZ", time.gmtime())}
                if st.returncode: row["error"] = "did not start: " + (st.stdout + st.stderr + r.stderr)[-300:]
                else:
                    cmd = f"node /pp/harness/get-drive.mjs http://127.0.0.1:8080 {job} 6 {conc}" if job[0] == "/" else f"node /pp/harness/ledger-drive.mjs http://127.0.0.1:8080 /work/ADMIN_TOKEN {job} t10 {conc} 200 10"
                    d = dx(cmd, timeout=400)
                    try: row["drive"] = json.loads(d.stdout.strip().splitlines()[-1])
                    except Exception: row["error"] = (d.stdout + d.stderr)[-400:]
                    m = dx("for p in $(pgrep 'ledger-linux|canvas|drop'); do grep ^Pss: /proc/$p/smaps_rollup; done; pgrep -c 'ledger-linux|canvas|drop'")
                    row["pss_mb"] = round(sum(map(int, re.findall(r"Pss:\s+(\d+)", m.stdout))) / 1024, 1); row["procs"] = m.stdout.strip().splitlines()[-1]
                open(f"{P}/results/apps.jsonl", "a").write(json.dumps(row) + "\n"); print(json.dumps(row)[:420], flush=True)
sh("docker", "rm", "-f", "pp-app")
for x in ("l1", "l3", "canvas", "drop"): sh("docker", "run", "--rm", "-u", "0", "-v", f"{P}/apps/{x}:/work", "ledgerbench:1", "bash", "-c", "rm -rf /work/app/data /work/app/logs")
print("APPS-DONE", flush=True)
