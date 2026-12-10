impl open_db -> sqlite3.Connection {
    os.makedirs(data_dir, exist_ok=True);
    conn = sqlite3.connect(os.path.join(data_dir, "canvas.db"), isolation_level=None);
    conn.execute("PRAGMA journal_mode=WAL");
    conn.execute("PRAGMA synchronous=NORMAL");
    conn.execute("PRAGMA busy_timeout=5000");
    conn.execute(
        "CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, username TEXT UNIQUE NOT NULL, "
        "salt BLOB, pwhash BLOB)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, user TEXT NOT NULL) WITHOUT "
        "ROWID",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS boards (id TEXT PRIMARY KEY, name TEXT NOT NULL, owner TEXT "
        "NOT NULL)",
    );
    conn.execute("CREATE INDEX IF NOT EXISTS boards_owner ON boards (owner)");
    conn.execute(
        "CREATE TABLE IF NOT EXISTS shapes (board TEXT NOT NULL, id TEXT NOT NULL, ord INTEGER NOT "
        "NULL, data TEXT NOT NULL, PRIMARY KEY (board, id)) WITHOUT ROWID",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS changes (board TEXT NOT NULL, seq INTEGER NOT NULL, data TEXT "
        "NOT NULL, PRIMARY KEY (board, seq)) WITHOUT ROWID",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS comments (board TEXT NOT NULL, n INTEGER PRIMARY KEY "
        "AUTOINCREMENT, id TEXT NOT NULL, shape TEXT NOT NULL, data TEXT NOT NULL)",
    );
    conn.execute("CREATE INDEX IF NOT EXISTS comments_board ON comments (board, n)");
    conn.execute(
        "CREATE TABLE IF NOT EXISTS images (id TEXT PRIMARY KEY, board TEXT NOT NULL, ctype TEXT "
        "NOT NULL, data BLOB NOT NULL)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS applied (key TEXT PRIMARY KEY, at REAL NOT NULL) WITHOUT ROWID"
    );
    level = conn.execute("PRAGMA user_version").fetchone();
    if level is None or int(level[0]) < 2 {
        migrate(conn);
        conn.execute("PRAGMA user_version = 2");
    }
    return conn;
}

impl migrate(conn: sqlite3.Connection) {
    cols = [row[1] for row in conn.execute("PRAGMA table_info(changes)").fetchall()];
    if "sid" not in cols {
        conn.execute("BEGIN");
        conn.execute("ALTER TABLE changes ADD COLUMN sid TEXT");
        conn.execute("ALTER TABLE changes ADD COLUMN kind TEXT");
        conn.execute("ALTER TABLE changes ADD COLUMN by TEXT");
        conn.execute("ALTER TABLE changes ADD COLUMN at REAL");
        conn.execute("COMMIT");
    }
    stamp = time.time();
    while True {
        rows = conn.execute(
            "SELECT board, seq, data FROM changes WHERE sid IS NULL LIMIT 5000"
        ).fetchall();
        if not rows {
            break;
        }
        conn.execute("BEGIN");
        for row in rows {
            d: any = json.loads(row[2]);
            kind: str = d["kind"];
            sid: str = d["id"] if kind == "delete" else d["shape"]["id"];
            who: any = d.get("by");
            conn.execute(
                "UPDATE changes SET sid = ?, kind = ?, by = ?, at = ? WHERE board = ? AND seq = ?",
                [sid, kind, who if isinstance(who, str) else "", stamp, row[0], row[1]],
            );
        }
        conn.execute("COMMIT");
    }
    conn.execute("CREATE INDEX IF NOT EXISTS changes_sid ON changes (board, sid, seq)");
}

impl flush_store {
    if not queue and not shape_ops {
        return;
    }
    db.execute("BEGIN");
    for (sql, args) in queue {
        db.execute(sql, args);
    }
    for (board, sid, ord, data) in shape_ops.values() {
        if data == "" {
            db.execute("DELETE FROM shapes WHERE board = ? AND id = ?", [board, sid]);
        } else {
            db.execute(
                "INSERT INTO shapes (board, id, ord, data) VALUES (?, ?, ?, ?) ON CONFLICT (board, "
                "id) DO UPDATE SET data = excluded.data",
                [board, sid, ord, data],
            );
        }
    }
    db.execute("COMMIT");
    queue.clear();
    shape_ops.clear();
}

impl add_change(board: str, seq: int, data: str, sid: str, kind: str, who: str) {
    queue.append((
        "INSERT INTO changes (board, seq, data, sid, kind, by, at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        [board, seq, data, sid, kind, who, time.time()],
    ));
}

impl history(bid: str, limit: int, before: int) -> list[tuple[int, str, str, str, float]] {
    flush_store();
    rows = db.execute(
        "SELECT seq, kind, sid, by, at FROM changes WHERE board = ? AND seq < ? ORDER BY seq DESC "
        "LIMIT ?",
        [bid, before, limit],
    ).fetchall();
    return [(row[0], row[1], row[2], row[3] or "", float(row[4] or 0.0)) for row in rows];
}

impl shapes_at(bid: str, seq: int) -> list[str] {
    flush_store();
    rows = db.execute(
        "SELECT data FROM changes WHERE board = ?1 AND seq IN (SELECT max(seq) FROM changes WHERE "
        "board = ?1 AND seq <= ?2 GROUP BY sid) AND kind = 'shape' ORDER BY seq",
        [bid, seq],
    ).fetchall();
    found: list[str] = [];
    for row in rows {
        data: str = row[0];
        a = data.find('"shape":');
        z = data.find(',"by":');
        found.append(data[a + 8:z]);
    }
    return found;
}

impl last_version(bid: str, sid: str) -> int {
    flush_store();
    row = db.execute(
        "SELECT data FROM changes WHERE board = ? AND sid = ? AND kind = 'shape' ORDER BY seq DESC "
        "LIMIT 1",
        [bid, sid],
    ).fetchone();
    if row is None {
        return 0;
    }
    d: any = json.loads(row[0]);
    return int(d["shape"]["version"]);
}

impl add_comment(bid: str, c: Comment, at: float) {
    queue.append((
        "INSERT INTO comments (board, id, shape, data) VALUES (?, ?, ?, ?)",
        [bid, c.id, c.shape, c.js],
    ));
}

impl drop_comments(bid: str, sid: str) {
    queue.append(("DELETE FROM comments WHERE board = ? AND shape = ?", [bid, sid]));
}

impl add_image(iid: str, bid: str, ctype: str, data: bytes) {
    queue.append((
        "INSERT INTO images (id, board, ctype, data) VALUES (?, ?, ?, ?)",
        [iid, bid, ctype, data],
    ));
}

impl load_image(iid: str) -> tuple[str, bytes] | None {
    flush_store();
    row = db.execute("SELECT ctype, data FROM images WHERE id = ?", [iid]).fetchone();
    if row is None {
        return None;
    }
    return (row[0], bytes(row[1]));
}

impl load_image_ids -> list[str] {
    return [row[0] for row in db.execute("SELECT id FROM images").fetchall()];
}

impl put_shape(board: str, s: Shape) {
    shape_ops[board + "/" + s.id] = (board, s.id, s.ord, s.js);
}

impl drop_shape(board: str, sid: str) {
    shape_ops[board + "/" + sid] = (board, sid, 0, "");
}

impl add_user(u: User) {
    queue.append((
        "INSERT INTO users (id, username, salt, pwhash) VALUES (?, ?, ?, ?)",
        [u.id, u.name, u.salt, u.pwhash],
    ));
}

impl add_token(hash: str, uid: str) {
    queue.append(("INSERT OR REPLACE INTO tokens (hash, user) VALUES (?, ?)", [hash, uid]));
}

impl drop_token(hash: str) {
    queue.append(("DELETE FROM tokens WHERE hash = ?", [hash]));
}

impl add_board(b: Board) {
    queue.append((
        "INSERT INTO boards (id, name, owner) VALUES (?, ?, ?)",
        [b.id, b.name, b.owner],
    ));
}

impl load_users -> list[User] {
    found: list[User] = [];
    for row in db.execute("SELECT id, username, salt, pwhash FROM users").fetchall() {
        found.append(User(id=row[0], name=row[1], salt=row[2] or b"", pwhash=row[3] or b""));
    }
    return found;
}

impl load_tokens -> list[tuple[str, str]] {
    return [(row[0], row[1]) for row in db.execute("SELECT hash, user FROM tokens").fetchall()];
}

impl list_boards(owner: str) -> list[tuple[str, str]] {
    flush_store();
    rows = db.execute(
        "SELECT id, name FROM boards WHERE owner = ? ORDER BY rowid", [owner]
    ).fetchall();
    return [(row[0], row[1]) for row in rows];
}

impl load_board(bid: str) -> Board | None {
    flush_store();
    row = db.execute("SELECT name, owner FROM boards WHERE id = ?", [bid]).fetchone();
    if row is None {
        return None;
    }
    b = Board(id=bid, name=row[0], owner=row[1]);
    top = db.execute("SELECT max(seq) FROM changes WHERE board = ?", [bid]).fetchone();
    if top is not None and top[0] is not None {
        b.seq = top[0];
    }
    for srow in db.execute(
        "SELECT ord, data FROM shapes WHERE board = ? ORDER BY ord", [bid]
    ).fetchall() {
        s = shape_from(json.loads(srow[1]), srow[0], srow[1]);
        b.shapes[s.id] = s;
    }
    for crow in db.execute(
        "SELECT id, shape, data FROM comments WHERE board = ? ORDER BY n", [bid]
    ).fetchall() {
        b.comments.append(Comment(id=crow[0], shape=crow[1], js=crow[2]));
    }
    return b;
}

impl changes_since(bid: str, since: int) -> list[str] {
    flush_store();
    rows = db.execute(
        "SELECT data FROM changes WHERE board = ? AND seq > ? ORDER BY seq", [bid, since]
    ).fetchall();
    return [row[0] for row in rows];
}

impl load_ops {
    db.execute("DELETE FROM applied WHERE at < ?", [time.time() - 86400.0]);
    for row in db.execute("SELECT key, at FROM applied").fetchall() {
        applied[row[0]] = float(row[1]);
    }
}

impl seen_op(key: str) -> bool {
    return key in applied;
}

impl keep_op(key: str) {
    stamp = time.time();
    applied[key] = stamp;
    queue.append(("INSERT OR REPLACE INTO applied (key, at) VALUES (?, ?)", [key, stamp]));
}

impl prune_ops {
    cutoff = time.time() - 86400.0;
    old = [k for (k, at) in applied.items() if at < cutoff];
    if old {
        for k in old {
            del applied[k];
        }
        queue.append(("DELETE FROM applied WHERE at < ?", [cutoff]));
    }
}
