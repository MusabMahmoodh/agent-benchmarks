import os, queue, sqlite3, threading, time
jobs = queue.Queue(); batches = []; stop_at = [0.0]
class Pending:
    def __init__(self, n): self.n = n; self.done = threading.Event()
def writer(c):
    while True:
        batch = [jobs.get()]
        while len(batch) < 256:
            try: batch.append(jobs.get_nowait())
            except queue.Empty: break
        c.execute("BEGIN IMMEDIATE")
        for p in batch: c.execute("INSERT INTO t (v) VALUES (?)", (p.n,))
        c.execute("COMMIT"); batches.append(len(batch))
        for p in batch: p.done.set()
def client(k):
    while time.perf_counter() < stop_at[0]:
        p = Pending(k); jobs.put(p); p.done.wait()
path = "/pp/data/batch-py.db"
for s in ("", "-wal", "-shm"):
    if os.path.exists(path + s): os.remove(path + s)
c = sqlite3.connect(path, isolation_level=None, check_same_thread=False)
c.execute("PRAGMA journal_mode=WAL"); c.execute("PRAGMA synchronous=FULL"); c.execute("CREATE TABLE t (v INTEGER)")
stop_at[0] = time.perf_counter() + 5.0
threading.Thread(target=writer, args=(c,), daemon=True).start()
ts = [threading.Thread(target=client, args=(i,)) for i in range(64)]
[t.start() for t in ts]; [t.join() for t in ts]
total = sum(batches)
print("cpython rows/s", total / 5, "commits/s", len(batches) / 5, "mean batch", round(total / len(batches), 2), "max batch", max(batches))
