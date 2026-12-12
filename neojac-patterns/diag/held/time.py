import json, os, shutil, statistics, subprocess, time, urllib.request

def call(fn, **args):
    r = urllib.request.Request("http://127.0.0.1:18700/__jac/call/api/svc/" + fn, json.dumps({"args": args}).encode(), {"content-type": "application/json"})
    return json.loads(urllib.request.urlopen(r).read())["data"]

def start():
    p = subprocess.Popen(["/pp/r2/held"], env=dict(os.environ, JAC_API_LISTEN="127.0.0.1:18700", JAC_API_DATA="data"), stdout=subprocess.DEVNULL)
    while True:
        try:
            call("ping"); return p
        except OSError:
            time.sleep(0.05)

def ping(label):
    v = []
    for _ in range(20):
        t = time.perf_counter(); call("ping"); v.append((time.perf_counter() - t) * 1000)
    rss = [l for l in open(f"/proc/{p.pid}/status") if l.startswith("VmRSS")][0].split()[1]
    print(f"{label}: ping {statistics.median(v):.1f} ms, {int(rss) // 1024} MB", flush=True)

shutil.rmtree("data", ignore_errors=True); os.makedirs("data")
p = start(); ping("empty"); call("add", count=30000); ping("after add(30000)")
p.terminate(); p.wait(); p = start(); ping("restarted")
call("total"); ping("after one total()"); time.sleep(30); ping("30 s later")
p.terminate()
