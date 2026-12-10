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
    return conn;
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

impl add_change(board: str, seq: int, data: str) {
    queue.append(("INSERT INTO changes (board, seq, data) VALUES (?, ?, ?)", [board, seq, data]));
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
        d: any = json.loads(srow[1]);
        fr: any = d["frameId"];
        s = Shape(
            id=d["id"],
            kind=d["type"],
            x=float(d["x"]),
            y=float(d["y"]),
            w=float(d["w"]),
            h=float(d["h"]),
            text=d["text"],
            color=d["color"],
            frame=fr if isinstance(fr, str) else "",
            version=int(d["version"]),
            ord=srow[0],
            js=srow[1],
        );
        b.shapes[s.id] = s;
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
