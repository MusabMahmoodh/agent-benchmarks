import sqlite3;
import threading;
import time;

glob counts: list[int] = [],
     slowest: list[float] = [0.0],
     errors: list[str] = [],
     guard: threading.Lock = threading.Lock();

def opened -> sqlite3.Connection {
    c = sqlite3.connect("one.db", timeout=5.0, isolation_level=None);
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=NORMAL");
    return c;
}

def work(until: float) -> None {
    c = opened();
    done = 0;
    while time.time() < until {
        t = time.time();
        try {
            with guard {
                c.execute("BEGIN IMMEDIATE");
                c.execute("SELECT n FROM t WHERE id = 1").fetchone();
                c.execute("UPDATE t SET n = n + 1 WHERE id = 1");
                c.execute("COMMIT");
            }
            done += 1;
        } except sqlite3.OperationalError as e {
            errors.append(str(e));
        }
        slowest[0] = max(slowest[0], time.time() - t);
    }
    counts.append(done);
}

with entry {
    c = opened();
    c.execute("CREATE TABLE IF NOT EXISTS t (id INTEGER PRIMARY KEY, n INTEGER)");
    c.execute("INSERT OR IGNORE INTO t VALUES (1, 0)");
    until = time.time() + 10.0;
    threads = [threading.Thread(target=work, args=(until,)) for i in range(8)];
    for t in threads {
        t.start();
    }
    for t in threads {
        t.join();
    }
    print("transactions", sum(counts), "slowest", round(slowest[0], 2), "s, errors", len(errors), errors[:1]);
}
