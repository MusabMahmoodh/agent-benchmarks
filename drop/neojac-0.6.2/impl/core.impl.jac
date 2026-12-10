impl now_ms -> int {
    return int(time.time() * 1000.0);
}

impl iso(ms: int) -> str {
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(ms // 1000))
        + "."
        + str(1000 + ms % 1000)[1:]
        + "Z";
}

impl err(status: int, code: str) -> Reply {
    return Reply(status, json.dumps({"error": code}));
}

impl ok(status: int, data: any) -> Reply {
    return Reply(status, json.dumps(data));
}

impl log(msg: str) {
    sys.stderr.write("drop: " + msg + "\n");
    sys.stderr.flush();
}

impl data_dir -> str {
    return os.environ.get("DROP_DATA", "/work/app/data");
}

impl read_setting(env_name: str, path: str) -> str {
    v = os.environ.get(env_name, "");
    if v != "" {
        return v.strip();
    }
    try {
        with open(path, "r") as f {
            return f.read().strip();
        }
    } except Exception {
        return "";
    }
}

impl db -> sqlite3.Connection {
    with db_lock {
        if len(conns) == 0 {
            d = data_dir();
            os.makedirs(d, exist_ok=True);
            c = sqlite3.connect(
                os.path.join(d, "drop.db"),
                timeout=5.0,
                isolation_level=None,
                check_same_thread=False,
            );
            c.execute("PRAGMA busy_timeout=5000");
            c.execute("PRAGMA journal_mode=WAL");
            c.execute("PRAGMA synchronous=NORMAL");
            c.execute("PRAGMA wal_autocheckpoint=2000");
            c.execute("PRAGMA cache_size=-65536");
            init_schema(c);
            conns.append(c);
        }
        return conns[0];
    }
}

impl init_schema(c: sqlite3.Connection) {
    stmts = [
        "CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT "
        "NULL UNIQUE, salt TEXT, pwhash TEXT, created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, user_id INTEGER NOT NULL) "
        "WITHOUT ROWID",
        "CREATE TABLE IF NOT EXISTS venues (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT "
        "NULL, seat_count INTEGER NOT NULL, sections TEXT NOT NULL)",
        "CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, venue_id INTEGER "
        "NOT NULL, name TEXT NOT NULL, starts_at TEXT NOT NULL, price_cents INTEGER NOT NULL, "
        "hold_seconds INTEGER NOT NULL, created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS holds (id TEXT PRIMARY KEY, user_id INTEGER NOT NULL, event_id "
        "INTEGER NOT NULL, seats TEXT NOT NULL, amount_cents INTEGER NOT NULL, expires_at INTEGER "
        "NOT NULL, status TEXT NOT NULL, pay_state INTEGER NOT NULL DEFAULT 0, pay_until INTEGER "
        "NOT NULL DEFAULT 0, order_id TEXT, created_at INTEGER NOT NULL) WITHOUT ROWID",
        "CREATE INDEX IF NOT EXISTS holds_active ON holds (expires_at) WHERE status = 'active'",
        "CREATE INDEX IF NOT EXISTS holds_paying ON holds (pay_until) WHERE pay_state <> 0",
        "CREATE TABLE IF NOT EXISTS claims (event_id INTEGER NOT NULL, seat TEXT NOT NULL, hold_id "
        "TEXT NOT NULL, user_id INTEGER NOT NULL, sold INTEGER NOT NULL DEFAULT 0, expires_at "
        "INTEGER NOT NULL, PRIMARY KEY (event_id, seat)) WITHOUT ROWID",
        "CREATE INDEX IF NOT EXISTS claims_hold ON claims (hold_id)",
        "CREATE TABLE IF NOT EXISTS orders (id TEXT PRIMARY KEY, hold_id TEXT NOT NULL UNIQUE, "
        "user_id INTEGER NOT NULL, event_id INTEGER NOT NULL, seats TEXT NOT NULL, amount_cents "
        "INTEGER NOT NULL, charge_id TEXT NOT NULL, created_at INTEGER NOT NULL) WITHOUT ROWID",
        "CREATE INDEX IF NOT EXISTS orders_user ON orders (user_id, created_at)",
    ];
    for s in stmts {
        c.execute(s);
    }
}

impl run_tx(work: Callable[[sqlite3.Connection], Reply]) -> Reply {
    with db_lock {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        try {
            r = work(c);
            c.execute("COMMIT");
            return r;
        } except Abort as a {
            c.execute("ROLLBACK");
            return a.reply;
        } except Exception as e {
            try {
                c.execute("ROLLBACK");
            } except Exception {
                log("rollback failed");
            }
            raise e;
        }
    }
}

impl query(sql: str, params: tuple[any, ...]) -> list[any] {
    with db_lock {
        return db().execute(sql, params).fetchall();
    }
}

impl new_id(prefix: str) -> str {
    return prefix + os.urandom(9).hex();
}

impl token_hash(token: str) -> str {
    return hashlib.sha256(token.encode()).hexdigest();
}

impl password_hash(password: str, salt: str, rounds: int) -> str {
    return str(rounds)
        + "$"
        + hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), rounds).hex();
}

impl is_int(v: any) -> bool {
    return isinstance(v, int) and not isinstance(v, bool);
}

impl authenticate(token: str) -> User | None {
    if token == "" {
        return None;
    }
    if len(admin_token) == 0 {
        admin_token.append(read_setting("DROP_ADMIN_TOKEN", "/work/ADMIN_TOKEN"));
    }
    if admin_token[0] != "" and hmac.compare_digest(token.encode(), admin_token[0].encode()) {
        return User(0, "admin", True);
    }
    h = token_hash(token);
    cached = token_cache.get(h);
    if cached is not None {
        return cached;
    }
    rows = query(
        "SELECT u.id, u.username FROM tokens t JOIN users u ON u.id = t.user_id WHERE t.hash = ?",
        (h,),
    );
    if len(rows) == 0 {
        return None;
    }
    u = User(int(rows[0][0]), str(rows[0][1]), False);
    if len(token_cache) > 600000 {
        token_cache.clear();
    }
    token_cache[h] = u;
    return u;
}

impl issue_token(c: sqlite3.Connection, user_id: int) -> str {
    token = os.urandom(24).hex();
    c.execute("INSERT INTO tokens (hash, user_id) VALUES (?, ?)", (token_hash(token), user_id));
    return token;
}

impl signup(body: any) -> Reply {
    if not isinstance(body, dict) {
        return err(400, "bad_request");
    }
    username: any = body.get("username");
    password: any = body.get("password");
    if not isinstance(username, str) or username_re.match(username) is None {
        return err(400, "invalid_username");
    }
    if not isinstance(password, str) or len(password) < 8 or len(password) > 1024 {
        return err(400, "invalid_password");
    }
    name: str = username;
    if len(query("SELECT 1 FROM users WHERE username = ?", (name,))) > 0 {
        return err(409, "username_taken");
    }
    salt = os.urandom(16).hex();
    ph = password_hash(password, salt, PBKDF_ROUNDS);
    def work(c: sqlite3.Connection) -> Reply {
        if c.execute("SELECT 1 FROM users WHERE username = ?", (name,)).fetchone() is not None {
            return err(409, "username_taken");
        }
        cur = c.execute(
            "INSERT INTO users (username, salt, pwhash, created_at) VALUES (?, ?, ?, ?)",
            (name, salt, ph, now_ms()),
        );
        uid = int(cur.lastrowid);
        token = issue_token(c, uid);
        return ok(201, {"token": token, "user": {"id": uid, "username": name}});
    }
    return run_tx(work);
}

impl login(body: any) -> Reply {
    if not isinstance(body, dict) {
        return err(400, "bad_request");
    }
    username: any = body.get("username");
    password: any = body.get("password");
    if not isinstance(username, str) or not isinstance(password, str) {
        return err(401, "invalid_credentials");
    }
    rows = query("SELECT id, salt, pwhash FROM users WHERE username = ?", (username,));
    if len(rows) == 0 or rows[0][1] is None or rows[0][2] is None or len(password) > 1024 {
        return err(401, "invalid_credentials");
    }
    uid = int(rows[0][0]);
    kept = str(rows[0][2]);
    cut = kept.find("$");
    if cut < 1 or not kept[:cut].isdigit() or len(kept[:cut]) > 8 {
        return err(401, "invalid_credentials");
    }
    ph = password_hash(password, str(rows[0][1]), int(kept[:cut]));
    if not hmac.compare_digest(ph.encode(), kept.encode()) {
        return err(401, "invalid_credentials");
    }
    name: str = username;
    def work(c: sqlite3.Connection) -> Reply {
        token = issue_token(c, uid);
        return ok(200, {"token": token, "user": {"id": uid, "username": name}});
    }
    return run_tx(work);
}

impl logout(token: str) -> Reply {
    h = token_hash(token);
    def work(c: sqlite3.Connection) -> Reply {
        c.execute("DELETE FROM tokens WHERE hash = ?", (h,));
        return Reply(204, "");
    }
    r = run_tx(work);
    if h in token_cache {
        token_cache.pop(h);
    }
    return r;
}

impl create_buyers(body: any) -> Reply {
    if not isinstance(body, dict) or not isinstance(body.get("buyers"), list) {
        return err(400, "bad_request");
    }
    items: list[any] = body.get("buyers");
    if len(items) > 10000 {
        return err(400, "too_many_buyers");
    }
    pairs: list[tuple[str, str]] = [];
    for it in items {
        if not isinstance(it, dict) {
            return err(400, "bad_request");
        }
        u: any = it.get("username");
        t: any = it.get("token");
        if not isinstance(u, str)
            or not isinstance(t, str)
            or len(u) < 1
            or len(u) > 64
            or len(t) < 8
            or len(t) > 512
        {
            return err(400, "bad_request");
        }
        pairs.append((u, token_hash(t)));
    }
    def work(c: sqlite3.Connection) -> Reply {
        created = 0;
        ts = now_ms();
        for (name, th) in pairs {
            cur = c.execute(
                "INSERT OR IGNORE INTO users (username, created_at) VALUES (?, ?)", (name, ts)
            );
            if cur.rowcount == 1 {
                c.execute(
                    "INSERT OR IGNORE INTO tokens (hash, user_id) VALUES (?, ?)",
                    (th, int(cur.lastrowid)),
                );
                created += 1;
            }
        }
        return ok(201, {"created": created});
    }
    return run_tx(work);
}

impl build_venue(vid: int, name: str, sections_json: str) -> Venue {
    raw: list[any] = json.loads(sections_json);
    secs: list[tuple[str, int, int]] = [];
    by_name: dict[str, tuple[int, int]] = {};
    total = 0;
    for s in raw {
        sn = str(s[0]);
        rows = int(s[1]);
        spr = int(s[2]);
        secs.append((sn, rows, spr));
        by_name[sn] = (rows, spr);
        total += rows * spr;
    }
    return Venue(id=vid, name=name, seat_count=total, sections=secs, by_name=by_name);
}

impl get_venue(vid: int) -> Venue | None {
    v = venue_cache.get(vid);
    if v is not None {
        return v;
    }
    rows = query("SELECT id, name, sections FROM venues WHERE id = ?", (vid,));
    if len(rows) == 0 {
        return None;
    }
    nv = build_venue(int(rows[0][0]), str(rows[0][1]), str(rows[0][2]));
    if len(venue_cache) > 2000 {
        venue_cache.clear();
    }
    venue_cache[vid] = nv;
    return nv;
}

impl venue_seat_ids(v: Venue) -> list[str] {
    if len(v.seat_ids) != v.seat_count {
        ids: list[str] = [];
        for (sn, rows, spr) in v.sections {
            for r in range(1, rows + 1) {
                prefix = sn + "-" + str(r) + "-";
                for n in range(1, spr + 1) {
                    ids.append(prefix + str(n));
                }
            }
        }
        v.seat_ids = ids;
    }
    return v.seat_ids;
}

impl valid_seat(v: Venue, seat: str) -> bool {
    parts = seat.split("-");
    if len(parts) != 3 {
        return False;
    }
    dims = v.by_name.get(parts[0]);
    if dims is None {
        return False;
    }
    if not parts[1].isdigit() or not parts[2].isdigit() or len(parts[1]) > 7 or len(parts[2]) > 7 {
        return False;
    }
    r = int(parts[1]);
    n = int(parts[2]);
    if str(r) != parts[1] or str(n) != parts[2] {
        return False;
    }
    return r >= 1 and r <= dims[0] and n >= 1 and n <= dims[1];
}

impl create_venue(body: any) -> Reply {
    if not isinstance(body, dict) {
        return err(400, "bad_request");
    }
    name: any = body.get("name");
    sections: any = body.get("sections");
    if not isinstance(name, str)
        or len(name) < 1
        or len(name) > 200
        or not isinstance(sections, list)
        or len(sections) < 1
    {
        return err(400, "bad_request");
    }
    packed: list[list[any]] = [];
    seen: dict[str, bool] = {};
    total = 0;
    for s in sections {
        if not isinstance(s, dict) {
            return err(400, "bad_request");
        }
        sn: any = s.get("name");
        rows: any = s.get("rows");
        spr: any = s.get("seatsPerRow");
        if not isinstance(sn, str) or section_re.match(sn) is None or sn in seen {
            return err(400, "invalid_section");
        }
        if not is_int(rows)
            or not is_int(spr)
            or rows < 1
            or spr < 1
            or rows > 100000
            or spr > 100000
        {
            return err(400, "invalid_section");
        }
        seen[sn] = True;
        total += int(rows) * int(spr);
        if total > 100000 {
            return err(400, "too_many_seats");
        }
        packed.append([sn, int(rows), int(spr)]);
    }
    vname: str = name;
    sj = json.dumps(packed);
    def work(c: sqlite3.Connection) -> Reply {
        cur = c.execute(
            "INSERT INTO venues (name, seat_count, sections) VALUES (?, ?, ?)", (vname, total, sj)
        );
        return ok(201, {"id": int(cur.lastrowid), "seatCount": total});
    }
    return run_tx(work);
}

impl create_event(body: any) -> Reply {
    if not isinstance(body, dict) {
        return err(400, "bad_request");
    }
    venue_id: any = body.get("venueId");
    name: any = body.get("name");
    starts_at: any = body.get("startsAt");
    price: any = body.get("priceCents");
    hold_s: any = body.get("holdSeconds");
    if not is_int(venue_id) or not isinstance(name, str) or len(name) < 1 or len(name) > 200 {
        return err(400, "bad_request");
    }
    if not isinstance(starts_at, str) or len(starts_at) < 1 or len(starts_at) > 64 {
        return err(400, "bad_request");
    }
    if not is_int(price) or price < 0 or price > 100000000 {
        return err(400, "bad_request");
    }
    hs = 300;
    if hold_s is not None {
        if not is_int(hold_s) or hold_s < 1 or hold_s > 86400 {
            return err(400, "bad_request");
        }
        hs = int(hold_s);
    }
    vid = int(venue_id);
    if get_venue(vid) is None {
        return err(404, "venue_not_found");
    }
    ename: str = name;
    st: str = starts_at;
    pc = int(price);
    def work(c: sqlite3.Connection) -> Reply {
        cur = c.execute(
            "INSERT INTO events (venue_id, name, starts_at, price_cents, hold_seconds, created_at) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (vid, ename, st, pc, hs, now_ms()),
        );
        return ok(201, {"id": int(cur.lastrowid)});
    }
    return run_tx(work);
}

impl get_event(eid: int) -> Event | None {
    e = event_cache.get(eid);
    if e is not None {
        return e;
    }
    rows = query(
        "SELECT id, venue_id, name, starts_at, price_cents, hold_seconds FROM events WHERE id = ?",
        (eid,),
    );
    if len(rows) == 0 {
        return None;
    }
    r = rows[0];
    ne = Event(int(r[0]), int(r[1]), str(r[2]), str(r[3]), int(r[4]), int(r[5]));
    if len(event_cache) > 5000 {
        event_cache.clear();
    }
    event_cache[eid] = ne;
    return ne;
}

impl parse_id(text: str) -> int {
    if not text.isdigit() or len(text) > 15 {
        return -1;
    }
    return int(text);
}

impl list_events -> Reply {
    rows = query("SELECT id, name, starts_at, price_cents FROM events ORDER BY id", ());
    out: list[dict[str, any]] = [];
    for r in rows {
        out.append({
            "id": int(r[0]),
            "name": str(r[1]),
            "startsAt": str(r[2]),
            "priceCents": int(r[3]),
        });
    }
    return ok(200, {"events": out});
}

impl event_detail(eid_text: str) -> Reply {
    e = get_event(parse_id(eid_text));
    if e is None {
        return err(404, "event_not_found");
    }
    v = get_venue(e.venue_id);
    if v is None {
        return err(404, "event_not_found");
    }
    rows = query(
        "SELECT COALESCE(SUM(sold), 0), COALESCE(SUM(CASE WHEN sold = 0 AND expires_at > ? THEN 1 "
        "ELSE 0 END), 0) FROM claims WHERE event_id = ?",
        (now_ms(), e.id),
    );
    sold = int(rows[0][0]);
    held = int(rows[0][1]);
    return ok(
        200,
        {
            "id": e.id,
            "name": e.name,
            "venueId": e.venue_id,
            "startsAt": e.starts_at,
            "priceCents": e.price_cents,
            "holdSeconds": e.hold_seconds,
            "counts": {"available": v.seat_count - sold - held, "held": held, "sold": sold},
        },
    );
}

impl event_seats(user: User, eid_text: str) -> Reply {
    e = get_event(parse_id(eid_text));
    if e is None {
        return err(404, "event_not_found");
    }
    v = get_venue(e.venue_id);
    if v is None {
        return err(404, "event_not_found");
    }
    now = now_ms();
    rows = query("SELECT seat, sold, expires_at, user_id FROM claims WHERE event_id = ?", (e.id,));
    taken: dict[str, str] = {};
    for r in rows {
        if int(r[1]) == 1 {
            taken[str(r[0])] = "\",\"status\":\"sold\"}";
        } elif int(r[2]) > now {
            if int(r[3]) == user.id {
                taken[str(r[0])] = "\",\"status\":\"held\",\"mine\":true}";
            } else {
                taken[str(r[0])] = "\",\"status\":\"held\"}";
            }
        }
    }
    free = "\",\"status\":\"available\"}";
    parts: list[str] = [];
    for sid in venue_seat_ids(v) {
        parts.append("{\"id\":\"" + sid + taken.get(sid, free));
    }
    return Reply(200, "{\"seats\":[" + ",".join(parts) + "]}");
}

impl create_hold(user: User, eid_text: str, body: any) -> Reply {
    e = get_event(parse_id(eid_text));
    if e is None {
        return err(404, "event_not_found");
    }
    v = get_venue(e.venue_id);
    if v is None {
        return err(404, "event_not_found");
    }
    if not isinstance(body, dict) or not isinstance(body.get("seats"), list) {
        return err(400, "bad_request");
    }
    raw: list[any] = body.get("seats");
    if len(raw) < 1 or len(raw) > 8 {
        return err(400, "invalid_seat_count");
    }
    seats: list[str] = [];
    for s in raw {
        if not isinstance(s, str) or not valid_seat(v, s) or s in seats {
            return err(400, "invalid_seat");
        }
        seats.append(s);
    }
    marks = ",".join(["?" for s in seats]);
    amount = e.price_cents * len(seats);
    hold_id = new_id("h_");
    seats_json = json.dumps(seats);
    def work(c: sqlite3.Connection) -> Reply {
        now = now_ms();
        args: list[any] = [e.id, now];
        args.extend(seats);
        row = c.execute(
            "SELECT COUNT(*) FROM claims WHERE event_id = ? AND (sold = 1 OR expires_at > ?) AND "
            "seat IN ("
                + marks
                + ")",
            tuple(args),
        ).fetchone();
        if int(row[0]) > 0 {
            return err(409, "unavailable");
        }
        dargs: list[any] = [e.id];
        dargs.extend(seats);
        c.execute(
            "DELETE FROM claims WHERE event_id = ? AND seat IN (" + marks + ")", tuple(dargs)
        );
        expires = now + e.hold_seconds * 1000;
        for s in seats {
            c.execute(
                "INSERT INTO claims (event_id, seat, hold_id, user_id, sold, expires_at) VALUES "
                "(?, ?, ?, ?, 0, ?)",
                (e.id, s, hold_id, user.id, expires),
            );
        }
        c.execute(
            "INSERT INTO holds (id, user_id, event_id, seats, amount_cents, expires_at, status, "
            "created_at) VALUES (?, ?, ?, ?, ?, ?, 'active', ?)",
            (hold_id, user.id, e.id, seats_json, amount, expires, now),
        );
        return ok(
            201,
            {
                "holdId": hold_id,
                "eventId": e.id,
                "seats": seats,
                "amountCents": amount,
                "expiresAt": iso(expires),
            },
        );
    }
    return run_tx(work);
}

impl hold_status(status: str, pay_state: int, expires_at: int, now: int) -> str {
    if status == "active" and pay_state == 0 and expires_at <= now {
        return "expired";
    }
    return status;
}

impl get_hold(user: User, hold_id: str) -> Reply {
    rows = query(
        "SELECT user_id, event_id, seats, amount_cents, expires_at, status, pay_state, order_id "
        "FROM holds WHERE id = ?",
        (hold_id,),
    );
    if len(rows) == 0 or int(rows[0][0]) != user.id {
        return err(404, "hold_not_found");
    }
    r = rows[0];
    out: dict[str, any] = {
        "holdId": hold_id,
        "eventId": int(r[1]),
        "status": hold_status(str(r[5]), int(r[6]), int(r[4]), now_ms()),
        "seats": json.loads(str(r[2])),
        "amountCents": int(r[3]),
        "expiresAt": iso(int(r[4])),
    };
    if r[7] is not None {
        out["orderId"] = str(r[7]);
    }
    return ok(200, out);
}

impl release_hold(user: User, hold_id: str) -> Reply {
    def work(c: sqlite3.Connection) -> Reply {
        r = c.execute(
            "SELECT user_id, status, pay_state, expires_at FROM holds WHERE id = ?", (hold_id,)
        ).fetchone();
        if r is None or int(r[0]) != user.id {
            return err(404, "hold_not_found");
        }
        st = hold_status(str(r[1]), int(r[2]), int(r[3]), now_ms());
        if st == "released" {
            return Reply(204, "");
        }
        if st == "purchased" {
            return err(409, "already_purchased");
        }
        if st == "expired" {
            return err(410, "hold_expired");
        }
        if int(r[2]) != 0 {
            return err(409, "payment_in_progress");
        }
        c.execute("DELETE FROM claims WHERE hold_id = ? AND sold = 0", (hold_id,));
        c.execute("UPDATE holds SET status = 'released' WHERE id = ?", (hold_id,));
        return Reply(204, "");
    }
    return run_tx(work);
}

impl order_reply(c: sqlite3.Connection, order_id: str) -> Reply {
    o = c.execute(
        "SELECT id, event_id, seats, amount_cents, created_at FROM orders WHERE id = ?", (order_id,)
    ).fetchone();
    return ok(
        201,
        {
            "orderId": str(o[0]),
            "eventId": int(o[1]),
            "seats": json.loads(str(o[2])),
            "amountCents": int(o[3]),
            "createdAt": iso(int(o[4])),
        },
    );
}

impl claim_payment(user_id: int, hold_id: str, any_user: bool, lead_before: int) -> Reply {
    def work(c: sqlite3.Connection) -> Reply {
        r = c.execute(
            "SELECT user_id, status, pay_state, pay_until, expires_at, amount_cents, order_id FROM "
            "holds WHERE id = ?",
            (hold_id,),
        ).fetchone();
        if r is None or (not any_user and int(r[0]) != user_id) {
            return err(404, "hold_not_found");
        }
        status = str(r[1]);
        pay_state = int(r[2]);
        now = now_ms();
        if status == "purchased" {
            return order_reply(c, str(r[6]));
        }
        if status != "active" {
            return err(410, "hold_expired");
        }
        if pay_state == 1 and int(r[3]) > now {
            return Reply(-1, "");
        }
        if pay_state == 0 and int(r[4]) <= now {
            return err(410, "hold_expired");
        }
        if now > lead_before {
            return err(503, "payment_unavailable");
        }
        c.execute(
            "UPDATE holds SET pay_state = 1, pay_until = ? WHERE id = ?",
            (now + PAY_LOCK_MS, hold_id),
        );
        c.execute(
            "UPDATE claims SET expires_at = ? WHERE hold_id = ? AND sold = 0", (FAR, hold_id)
        );
        return Reply(0, str(int(r[5])));
    }
    return run_tx(work);
}

impl charge(hold_id: str, amount: int) -> tuple[str, str] {
    if len(pay_url) == 0 {
        pay_url.append(read_setting("DROP_PAYMENT_URL", "/work/PAYMENT_URL").rstrip("/"));
    }
    payload = json.dumps({"amountCents": amount, "reference": hold_id}).encode();
    req = urllib.request.Request(
        pay_url[0] + "/charges",
        data=payload,
        headers={"Content-Type": "application/json", "Idempotency-Key": hold_id},
        method="POST",
    );
    try {
        with urllib.request.urlopen(req, timeout=PAY_TIMEOUT_S) as resp {
            code = int(resp.status);
            text = resp.read().decode();
            if code == 201 or code == 200 {
                parsed: any = json.loads(text);
                if isinstance(parsed, dict) and parsed.get("status") == "succeeded" {
                    return ("ok", str(parsed.get("id")));
                }
                return ("unknown", "");
            }
            return ("down", "");
        }
    } except urllib.error.HTTPError as he {
        if he.code == 402 {
            return ("declined", "");
        }
        if he.code >= 400 and he.code < 600 {
            return ("down", "");
        }
        return ("unknown", "");
    } except Exception as ex {
        log("payment call failed: " + str(ex));
        return ("unknown", "");
    }
}

impl finalize(hold_id: str, charge_id: str) -> Reply {
    def work(c: sqlite3.Connection) -> Reply {
        r = c.execute(
            "SELECT user_id, event_id, seats, amount_cents, status, order_id FROM holds WHERE id = "
            "?",
            (hold_id,),
        ).fetchone();
        if str(r[4]) == "purchased" {
            return order_reply(c, str(r[5]));
        }
        order_id = new_id("o_");
        now = now_ms();
        c.execute(
            "INSERT INTO orders (id, hold_id, user_id, event_id, seats, amount_cents, charge_id, "
            "created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (order_id, hold_id, int(r[0]), int(r[1]), str(r[2]), int(r[3]), charge_id, now),
        );
        event_id = int(r[1]);
        user_id = int(r[0]);
        seats: list[any] = json.loads(str(r[2]));
        for s in seats {
            c.execute(
                "INSERT INTO claims (event_id, seat, hold_id, user_id, sold, expires_at) VALUES "
                "(?, ?, ?, ?, 1, ?) ON CONFLICT (event_id, seat) DO UPDATE SET hold_id = "
                "excluded.hold_id, user_id = excluded.user_id, sold = 1, expires_at = "
                "excluded.expires_at",
                (event_id, str(s), hold_id, user_id, FAR),
            );
        }
        c.execute(
            "UPDATE holds SET status = 'purchased', pay_state = 0, pay_until = 0, order_id = ? "
            "WHERE id = ?",
            (order_id, hold_id),
        );
        return order_reply(c, order_id);
    }
    return run_tx(work);
}

impl settle_failed(hold_id: str, pay_state: int, retry_at: int) -> Reply {
    def work(c: sqlite3.Connection) -> Reply {
        c.execute(
            "UPDATE holds SET pay_state = ?, pay_until = ? WHERE id = ? AND status = 'active'",
            (pay_state, retry_at, hold_id),
        );
        if pay_state == 0 {
            c.execute(
                "UPDATE claims SET expires_at = (SELECT expires_at FROM holds WHERE id = ?) WHERE "
                "hold_id = ? AND sold = 0",
                (hold_id, hold_id),
            );
        }
        return Reply(0, "");
    }
    return run_tx(work);
}

impl pay_and_settle(hold_id: str, amount: int) -> Reply {
    (outcome, charge_id) = charge(hold_id, amount);
    if outcome == "ok" {
        return finalize(hold_id, charge_id);
    }
    if outcome == "declined" {
        settle_failed(hold_id, 0, 0);
        return err(402, "payment_declined");
    }
    if outcome == "down" {
        settle_failed(hold_id, 0, 0);
        return err(503, "payment_unavailable");
    }
    settle_failed(hold_id, 2, now_ms() + 3000);
    return err(503, "payment_unavailable");
}

impl checkout(user: User, hold_id: str) -> Reply {
    started = now_ms();
    while True {
        r = claim_payment(user.id, hold_id, False, started + 2000);
        if r.status == 0 {
            return pay_and_settle(hold_id, int(r.body));
        }
        if r.status != -1 {
            return r;
        }
        if now_ms() > started + 13000 {
            return err(503, "payment_unavailable");
        }
        time.sleep(0.1);
    }
}

impl my_orders(user: User) -> Reply {
    rows = query(
        "SELECT id, event_id, seats, amount_cents, created_at FROM orders WHERE user_id = ? ORDER "
        "BY created_at, id",
        (user.id,),
    );
    out: list[dict[str, any]] = [];
    for r in rows {
        out.append({
            "orderId": str(r[0]),
            "eventId": int(r[1]),
            "seats": json.loads(str(r[2])),
            "amountCents": int(r[3]),
            "createdAt": iso(int(r[4])),
        });
    }
    return ok(200, {"orders": out});
}

impl expire_due -> int {
    def work(c: sqlite3.Connection) -> Reply {
        now = now_ms();
        rows = c.execute(
            "SELECT id FROM holds WHERE status = 'active' AND expires_at <= ? AND pay_state = 0 "
            "LIMIT 500",
            (now,),
        ).fetchall();
        for r in rows {
            hid = str(r[0]);
            c.execute("DELETE FROM claims WHERE hold_id = ? AND sold = 0", (hid,));
            c.execute("UPDATE holds SET status = 'expired' WHERE id = ?", (hid,));
        }
        return Reply(len(rows), "");
    }
    if len(
        query(
            "SELECT 1 FROM holds WHERE status = 'active' AND expires_at <= ? AND pay_state = 0 "
            "LIMIT 1",
            (now_ms(),),
        ),
    )
        == 0
    {
        return 0;
    }
    return run_tx(work).status;
}

impl recover_one(hold_id: str, expires_at: int) {
    try {
        if now_ms() > expires_at + 120000 {
            settle_failed(hold_id, 0, 0);
        } else {
            r = claim_payment(0, hold_id, True, FAR);
            if r.status == 0 {
                pay_and_settle(hold_id, int(r.body));
            }
        }
    } except Exception as ex {
        log("recovery of " + hold_id + " failed: " + str(ex));
    } finally {
        if hold_id in recovering {
            recovering.pop(hold_id);
        }
    }
}

impl recover_due {
    rows = query(
        "SELECT id, expires_at FROM holds WHERE pay_state <> 0 AND pay_until <= ? AND status = "
        "'active' LIMIT 16",
        (now_ms(),),
    );
    for r in rows {
        hid = str(r[0]);
        if hid in recovering or len(recovering) >= 16 {
            continue;
        }
        recovering[hid] = True;
        threading.Thread(target=recover_one, args=(hid, int(r[1])), daemon=True).start();
    }
}

impl sweep_loop {
    while True {
        try {
            while expire_due() >= 500 {
                time.sleep(0.01);
            }
            recover_due();
        } except Exception as ex {
            log("sweep failed: " + str(ex));
        }
        time.sleep(1.0);
    }
}

impl ensure_sweeper {
    with db_lock {
        if len(sweeper_started) > 0 {
            return;
        }
        sweeper_started.append(True);
    }
    db();
    threading.Thread(target=sweep_loop, daemon=True).start();
}
