import sqlite3;
import json;
import time;
import hashlib;
import socket;
import selectors;
import threading;

def bench_basic {
    c = sqlite3.connect(":memory:", isolation_level=None, check_same_thread=False);
    c.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, a INTEGER, b INTEGER)");
    for i in range(1000) {
        c.execute("INSERT INTO t VALUES (?, ?, ?)", (i, i * 2, i * 3));
    }
    n = 100000;
    t0 = time.time();
    for i in range(n) {
        r = c.execute("SELECT a, b FROM t WHERE id = ?", (i % 1000,)).fetchall();
    }
    t1 = time.time();
    print("sqlite select us:", (t1 - t0) * 1000000.0 / n);
    t0 = time.time();
    for i in range(n) {
        s = json.dumps({"error": "unavailable"});
    }
    t1 = time.time();
    print("json.dumps us:", (t1 - t0) * 1000000.0 / n);
    t0 = time.time();
    for i in range(n) {
        d: any = json.loads("{\"seats\": [\"A-1-1\", \"A-1-2\"]}");
    }
    t1 = time.time();
    print("json.loads us:", (t1 - t0) * 1000000.0 / n);
    t0 = time.time();
    for i in range(n) {
        h = hashlib.sha256(b"abcdefghijklmnopqrstuvwx").hexdigest();
    }
    t1 = time.time();
    print("sha256 us:", (t1 - t0) * 1000000.0 / n);
    lock = threading.RLock();
    t0 = time.time();
    for i in range(n) {
        with lock {
            x = i;
        }
    }
    t1 = time.time();
    print("rlock us:", (t1 - t0) * 1000000.0 / n);
    head = b"POST /api/events/12/holds HTTP/1.1\r\nhost: x\r\nauthorization: Bearer abcdefghijklmnopqrstuvwx\r\ncontent-type: application/json\r\ncontent-length: 20\r\n\r\n";
    t0 = time.time();
    for i in range(n) {
        end = head.find(b"\r\n\r\n");
        lines = head[:end].decode("latin-1").split("\r\n");
        hd: dict[str, str] = {};
        for ln in lines[1:] {
            cut = ln.find(":");
            if cut > 0 {
                hd[ln[:cut].strip().lower()] = ln[cut + 1:].strip();
            }
        }
    }
    t1 = time.time();
    print("parse head us:", (t1 - t0) * 1000000.0 / n);
}

def serve(port: int) {
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM);
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1);
    srv.bind(("127.0.0.1", port));
    srv.listen(1024);
    srv.setblocking(False);
    sel = selectors.DefaultSelector();
    sel.register(srv, selectors.EVENT_READ, None);
    bufs: dict[int, bytes] = {};
    reply = b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 12\r\n\r\n{\"ok\": true}";
    while True {
        for (key, ev) in sel.select(1.0) {
            if key.fileobj is srv {
                (conn, peer) = srv.accept();
                conn.setblocking(False);
                conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
                sel.register(conn, selectors.EVENT_READ, conn);
                bufs[conn.fileno()] = b"";
            } else {
                conn: socket.socket = key.data;
                fd = conn.fileno();
                try {
                    chunk = conn.recv(65536);
                } except Exception {
                    chunk = b"";
                }
                if len(chunk) == 0 {
                    sel.unregister(conn);
                    conn.close();
                    continue;
                }
                buf = bufs[fd] + chunk;
                end = buf.find(b"\r\n\r\n");
                if end >= 0 {
                    buf = buf[end + 4:];
                    conn.send(reply);
                }
                bufs[fd] = buf;
            }
        }
    }
}

with entry {
    bench_basic();
    print("serving 9100");
    serve(9100);
}
