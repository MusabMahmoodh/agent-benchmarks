import sqlite3, threading, time
counts = []; slowest = [0.0]; errors = []
def opened():
    c = sqlite3.connect("one.db", timeout=5.0, isolation_level=None)
    c.execute("PRAGMA journal_mode=WAL"); c.execute("PRAGMA synchronous=NORMAL"); return c
def work(until):
    c = opened(); done = 0
    while time.time() < until:
        t = time.time()
        try:
            c.execute("BEGIN IMMEDIATE"); c.execute("SELECT n FROM t WHERE id = 1").fetchone()
            c.execute("UPDATE t SET n = n + 1 WHERE id = 1"); c.execute("COMMIT"); done += 1
        except sqlite3.OperationalError as e: errors.append(str(e))
        slowest[0] = max(slowest[0], time.time() - t)
    counts.append(done)
c = opened(); c.execute("CREATE TABLE IF NOT EXISTS t (id INTEGER PRIMARY KEY, n INTEGER)"); c.execute("INSERT OR IGNORE INTO t VALUES (1, 0)")
until = time.time() + 10.0; ts = [threading.Thread(target=work, args=(until,)) for i in range(8)]
[t.start() for t in ts]; [t.join() for t in ts]
print("transactions", sum(counts), "slowest", round(slowest[0], 2), "s, errors", len(errors), errors[:1])
