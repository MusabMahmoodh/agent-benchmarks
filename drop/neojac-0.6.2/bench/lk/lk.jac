import sqlite3;
import threading;
import time;

glob ticks: list[int] = [0],
     stop: list[bool] = [False];

def spin {
    while not stop[0] {
        ticks[0] += 1;
        time.sleep(0.001);
    }
}

def heavy(c: sqlite3.Connection, use_flow: bool) -> float {
    sql = "WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM n WHERE x < 6000000) SELECT COUNT(*) FROM n";
    t = time.time();
    if use_flow {
        cur = wait flow c.execute(sql);
        cur.fetchall();
    } else {
        c.execute(sql).fetchall();
    }
    return time.time() - t;
}

with entry {
    c = sqlite3.connect(":memory:", check_same_thread=False);
    th = threading.Thread(target=spin, daemon=True);
    th.start();
    time.sleep(0.2);
    a = ticks[0];
    d1 = heavy(c, False);
    b = ticks[0];
    d2 = heavy(c, True);
    e = ticks[0];
    print("plain:", round(d1, 2), "s, other thread ticks", b - a);
    print("flow: ", round(d2, 2), "s, other thread ticks", e - b);
    stop[0] = True;
}
