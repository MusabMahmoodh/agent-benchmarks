import os;
import sqlite3;
import threading;
import json;
import from stdjac { Request, Response }

obj TxView {
    has key: str,
        src: str,
        dst: str,
        amt: int;
}

glob conns: list[sqlite3.Connection] = [],
     guard: threading.Lock = threading.Lock();

def open_db -> sqlite3.Connection {
    path = os.path.join(os.environ.get("JAC_API_DATA", "."), "svc.db");
    c = sqlite3.connect(path, timeout=60.0, check_same_thread=False, isolation_level=None);
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=NORMAL");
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
    with guard {
        return move(db(), src, dst, amt, key);
    }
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

def as_dict(t: TxView) -> dict[str, any] {
    return {"key": t.key, "src": t.src, "dst": t.dst, "amt": t.amt};
}

def reply(status: int, data: any) -> Response {
    return Response(status=status, ctype="application/json", body=json.dumps(data).encode());
}

def route(name: str, b: dict[str, any]) -> Response {
    if name == "transfer" {
        return reply(200, transfer(str(b["src"]), str(b["dst"]), int(b["amt"]), str(b["key"])));
    }
    if name == "balance" {
        return reply(200, balance(str(b["aid"])));
    }
    if name == "recent" {
        return reply(200, [as_dict(t) for t in recent(str(b["aid"]), int(b["k"]))]);
    }
    if name == "bulk" {
        return reply(200, [as_dict(t) for t in bulk(int(b["k"]))]);
    }
    if name == "ping" {
        return reply(200, ping());
    }
    if name == "audit" {
        return reply(200, audit());
    }
    if name == "setup" {
        return reply(200, setup(int(b["n"]), int(b["start"])));
    }
    if name == "seed" {
        return reply(200, seed(int(b["first"]), int(b["count"]), int(b["n"])));
    }
    return reply(404, {"error": "not_found"});
}

@restspec(method=HTTPMethod.POST, path="/api/{rest...}")
def:pub api(asked: Request, rest: str) -> Response {
    try {
        b: dict[str, any] = {};
        if len(asked.body) > 0 {
            b = json.loads(asked.body.decode());
        }
        return route(rest.strip("/"), b);
    } except Exception as e {
        print("api failed:", rest, str(e));
        return reply(500, {"error": "failed"});
    }
}
