import os;
import sqlite3;
import queue;
import threading;
import time;

obj TxView {
    has key: str,
        src: str,
        dst: str,
        amt: int;
}

obj Pending {
    has src: str,
        dst: str,
        amt: int,
        key: str,
        done: threading.Event,
        ok: bool = False;
}

glob conns: list[sqlite3.Connection] = [],
     guard: threading.Lock = threading.Lock(),
     pending: queue.Queue[Pending] = queue.Queue(),
     starting: threading.Lock = threading.Lock(),
     writers: list[threading.Thread] = [],
     sizes: list[int] = [];

def open_db -> sqlite3.Connection {
    path = os.path.join(os.environ.get("JAC_API_DATA", "."), "svc.db");
    c = sqlite3.connect(path, timeout=60.0, check_same_thread=False, isolation_level=None);
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=FULL");
    c.execute("PRAGMA busy_timeout=60000");
    c.execute("CREATE TABLE IF NOT EXISTS accounts (aid TEXT PRIMARY KEY, bal INTEGER NOT NULL)");
    c.execute(
        "CREATE TABLE IF NOT EXISTS txs (id INTEGER PRIMARY KEY, key TEXT, src TEXT, dst TEXT, amt INTEGER)"
    );
    c.execute("CREATE INDEX IF NOT EXISTS txs_src ON txs (src, id)");
    c.execute("CREATE INDEX IF NOT EXISTS txs_dst ON txs (dst, id)");
    return c;
}

def db -> sqlite3.Connection {
    if len(conns) == 0 {
        conns.append(open_db());
    }
    return conns[0];
}

def move(c: sqlite3.Connection, src: str, dst: str, amt: int, key: str) -> bool {
    c.execute("BEGIN IMMEDIATE");
    try {
        row = c.execute("SELECT bal FROM accounts WHERE aid = ?", (src,)).fetchone();
        to = c.execute("SELECT 1 FROM accounts WHERE aid = ?", (dst,)).fetchone();
        if row is None or to is None or int(row[0]) < amt {
            c.execute("ROLLBACK");
            return False;
        }
        c.execute("UPDATE accounts SET bal = bal - ? WHERE aid = ?", (amt, src));
        c.execute("UPDATE accounts SET bal = bal + ? WHERE aid = ?", (amt, dst));
        c.execute("INSERT INTO txs (key, src, dst, amt) VALUES (?, ?, ?, ?)", (key, src, dst, amt));
        c.execute("COMMIT");
        return True;
    } except Exception as e {
        c.execute("ROLLBACK");
        raise e;
    }
}

def apply(c: sqlite3.Connection, p: Pending) -> bool {
    row = c.execute("SELECT bal FROM accounts WHERE aid = ?", (p.src,)).fetchone();
    to = c.execute("SELECT 1 FROM accounts WHERE aid = ?", (p.dst,)).fetchone();
    if row is None or to is None or int(row[0]) < p.amt {
        return False;
    }
    c.execute("UPDATE accounts SET bal = bal - ? WHERE aid = ?", (p.amt, p.src));
    c.execute("UPDATE accounts SET bal = bal + ? WHERE aid = ?", (p.amt, p.dst));
    c.execute(
        "INSERT INTO txs (key, src, dst, amt) VALUES (?, ?, ?, ?)", (p.key, p.src, p.dst, p.amt)
    );
    return True;
}

def write_batch(batch: list[Pending]) -> None {
    with guard {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        try {
            for p in batch {
                p.ok = apply(c, p);
            }
            c.execute("COMMIT");
        } except Exception as e {
            c.execute("ROLLBACK");
            for p in batch {
                p.ok = False;
            }
            print("write_batch failed:", str(e));
        }
    }
    for p in batch {
        p.done.set();
    }
}

def writer_loop -> None {
    while True {
        batch = [pending.get()];
        time.sleep(0.003);
        while len(batch) < 256 {
            try {
                batch.append(pending.get_nowait());
            } except queue.Empty {
                break;
            }
        }
        write_batch(batch);
        sizes.append(len(batch));
        if len(sizes) == 100 {
            print("BATCH mean", sum(sizes) / 100, "max", max(sizes), flush=True);
            sizes.clear();
        }
    }
}

def:pub ping -> str {
    return "ok";
}

def:pub setup(n: int, start: int) -> int {
    with guard {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        c.executemany(
            "INSERT INTO accounts (aid, bal) VALUES (?, ?)",
            [("a" + str(i), start) for i in range(n)]
        );
        c.execute("COMMIT");
        return int(c.execute("SELECT count(*) FROM accounts").fetchone()[0]);
    }
}

def:pub seed(first: int, count: int, n: int) -> int {
    with guard {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        c.executemany(
            "INSERT INTO txs (key, src, dst, amt) VALUES (?, ?, ?, 0)",
            [("s" + str(i), "a" + str(i % n), "a" + str((i + 1) % n)) for i in range(first, first + count)]
        );
        c.execute("COMMIT");
        return int(c.execute("SELECT count(*) FROM txs").fetchone()[0]);
    }
}

def:pub transfer(src: str, dst: str, amt: int, key: str) -> bool {
    if src == dst or amt <= 0 {
        return False;
    }
    with starting {
        if len(writers) == 0 {
            t = threading.Thread(target=writer_loop, daemon=True);
            t.start();
            writers.append(t);
        }
    }
    p = Pending(src=src, dst=dst, amt=amt, key=key, done=threading.Event());
    pending.put(p);
    p.done.wait();
    return p.ok;
}

def:pub balance(aid: str) -> int {
    with guard {
        row = db().execute("SELECT bal FROM accounts WHERE aid = ?", (aid,)).fetchone();
    }
    if row is None {
        return -1;
    }
    return int(row[0]);
}

def:pub recent(aid: str, k: int) -> list[TxView] {
    with guard {
        rows = db().execute(
            "SELECT key, src, dst, amt FROM txs WHERE id IN (SELECT id FROM txs WHERE src = ? UNION ALL SELECT id FROM txs WHERE dst = ?) ORDER BY id DESC LIMIT ?",
            (aid, aid, k)
        ).fetchall();
    }
    return [TxView(key=str(r[0]), src=str(r[1]), dst=str(r[2]), amt=int(r[3])) for r in rows];
}

def:pub audit -> dict[str, int] {
    with guard {
        c = db();
        a = c.execute("SELECT count(*), coalesce(sum(bal), 0) FROM accounts").fetchone();
        t = c.execute("SELECT count(*) FROM txs").fetchone();
    }
    return {"accounts": int(a[0]), "total": int(a[1]), "txs": int(t[0])};
}

def:pub bulk(k: int) -> list[TxView] {
    return [TxView(key="r" + str(i), src="a0", dst="a1", amt=i) for i in range(k)];
}
