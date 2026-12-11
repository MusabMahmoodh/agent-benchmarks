impl now_iso -> str {
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z");
}

impl reply(status: int, data: dict[str, any]) -> Response {
    return Response(
        status=status, body=json.dumps(data).encode(), headers={"Cache-Control": "no-store"}
    );
}

impl fail(status: int, code: str) -> Response {
    return reply(status, {"error": code});
}

impl open_db -> sqlite3.Connection {
    path = os.environ.get("LEDGER_DB", "/work/app/data/ledger.db");
    folder = os.path.dirname(path);
    if folder != "" {
        os.makedirs(folder, exist_ok=True);
    }
    c = sqlite3.connect(path, timeout=60.0, check_same_thread=False, isolation_level=None);
    c.execute("PRAGMA busy_timeout=60000");
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=NORMAL");
    c.execute("PRAGMA foreign_keys=ON");
    c.execute("PRAGMA journal_size_limit=67108864");
    c.execute("PRAGMA cache_size=-65536");
    c.execute("PRAGMA mmap_size=4294967296");
    if os.environ.get("LEDGER_ROLE", "") == "maintenance" {
        c.execute("PRAGMA wal_autocheckpoint=1000");
    } elif os.environ.get("LEDGER_ROLE", "") == "writer" {
        c.execute("PRAGMA synchronous=OFF");
        c.execute("PRAGMA wal_autocheckpoint=20000");
    } else {
        c.execute("PRAGMA wal_autocheckpoint=20000");
    }
    c.execute("BEGIN IMMEDIATE");
    try {
        c.execute(
            "CREATE TABLE IF NOT EXISTS accounts ("
                + "id INTEGER PRIMARY KEY, username TEXT NOT NULL UNIQUE, pw TEXT, "
                + "system INTEGER NOT NULL DEFAULT 0, balance INTEGER NOT NULL DEFAULT 0, "
                + "created_at TEXT NOT NULL, CHECK (system = 1 OR balance >= 0))",
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS sessions ("
                + "digest TEXT PRIMARY KEY, account_id INTEGER NOT NULL REFERENCES accounts(id))",
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS transfers ("
                + "seq INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, "
                + "from_id INTEGER NOT NULL REFERENCES accounts(id), "
                + "to_id INTEGER NOT NULL REFERENCES accounts(id), "
                + "amount INTEGER NOT NULL CHECK (amount > 0), currency TEXT NOT NULL, "
                + "status TEXT NOT NULL, created_at TEXT NOT NULL)",
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS entries ("
                + "id INTEGER PRIMARY KEY, transfer_id TEXT NOT NULL REFERENCES transfers(id), "
                + "account_id INTEGER NOT NULL REFERENCES accounts(id), amount INTEGER NOT NULL, "
                + "currency TEXT NOT NULL, balance_after INTEGER NOT NULL, "
                + "counterparty_id INTEGER NOT NULL REFERENCES accounts(id), at TEXT NOT NULL)",
        );
        c.execute("CREATE INDEX IF NOT EXISTS entries_by_account ON entries(account_id, id)");
        c.execute("DROP INDEX IF EXISTS entries_by_month");
        c.execute("CREATE INDEX IF NOT EXISTS entries_by_transfer ON entries(transfer_id)");
        c.execute(
            "CREATE TABLE IF NOT EXISTS request_keys ("
                + "owner TEXT NOT NULL, key TEXT NOT NULL, shape TEXT NOT NULL, "
                + "answer TEXT NOT NULL, PRIMARY KEY (owner, key))",
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS balances ("
                + "account_id INTEGER NOT NULL REFERENCES accounts(id), currency TEXT NOT NULL, "
                + "system INTEGER NOT NULL DEFAULT 0, balance INTEGER NOT NULL DEFAULT 0, "
                + "PRIMARY KEY (account_id, currency), CHECK (system = 1 OR balance >= 0))",
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS rates (pair TEXT PRIMARY KEY, rate TEXT NOT NULL)"
        );
        c.execute(
            "CREATE TABLE IF NOT EXISTS quotes ("
                + "id TEXT PRIMARY KEY, owner_id INTEGER NOT NULL, from_cur TEXT NOT NULL, "
                + "to_cur TEXT NOT NULL, amount INTEGER NOT NULL, rate TEXT NOT NULL, "
                + "receive INTEGER NOT NULL, expires_ms INTEGER NOT NULL, expires_at TEXT NOT NULL, "
                + "used_by TEXT)",
        );
        c.execute("CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)");
        c.execute(
            "CREATE TABLE IF NOT EXISTS known_devices ("
                + "account_id INTEGER NOT NULL, device TEXT NOT NULL, "
                + "PRIMARY KEY (account_id, device)) WITHOUT ROWID",
        );
        have: list[str] = [
            str(r[1]) for r in c.execute("PRAGMA table_info(transfers)").fetchall()
        ];
        for col in [
            "reverses TEXT",
            "quote_id TEXT",
            "to_currency TEXT",
            "receive INTEGER",
            "rate TEXT",
            "device TEXT"
        ] {
            name = col.split(" ")[0];
            if name not in have {
                c.execute("ALTER TABLE transfers ADD COLUMN " + col);
            }
        }
        have_keys: list[str] = [
            str(r[1]) for r in c.execute("PRAGMA table_info(request_keys)").fetchall()
        ];
        if "code" not in have_keys {
            c.execute("ALTER TABLE request_keys ADD COLUMN code INTEGER");
        }
        c.execute(
            "CREATE INDEX IF NOT EXISTS transfers_by_sender ON transfers(from_id, created_at)"
        );
        c.execute(
            "CREATE INDEX IF NOT EXISTS transfers_held ON transfers(seq) WHERE status = 'held'"
        );
        at = now_iso();
        c.execute(
            "INSERT OR IGNORE INTO accounts (username, pw, system, balance, created_at) "
                + "VALUES ('external', NULL, 1, 0, ?)",
            (at,),
        );
        c.execute(
            "INSERT OR IGNORE INTO accounts (username, pw, system, balance, created_at) "
                + "VALUES ('fx', NULL, 1, 0, ?)",
            (at,),
        );
        done: any = c.execute("SELECT v FROM meta WHERE k = 'balances_v2'").fetchone();
        if done is None {
            c.execute(
                "INSERT OR REPLACE INTO balances (account_id, currency, system, balance) "
                    + "SELECT id, 'USD', system, balance FROM accounts WHERE balance != 0",
            );
            c.execute("UPDATE accounts SET balance = 0");
            c.execute("INSERT INTO meta (k, v) VALUES ('balances_v2', ?)", (at,));
        }
        for r in c.execute("SELECT id FROM accounts WHERE system = 1").fetchall() {
            system_ids.add(r[0]);
        }
        c.execute("COMMIT");
    } except Exception as e {
        if c.in_transaction {
            c.execute("ROLLBACK");
        }
        raise e;
    }
    return c;
}

impl db -> sqlite3.Connection {
    if conn is None {
        conn = open_db();
        if os.environ.get("LEDGER_ROLE", "") == "maintenance" {
            threading.Thread(target=checkpoint_loop, name="checkpoint").start();
        }
        if os.environ.get("LEDGER_ROLE", "") == "writer" {
            start_writer();
        }
    }
    made: sqlite3.Connection = conn;
    return made;
}

impl new_tid -> str {
    return "tr_" + format(now_ms(), "012x") + secrets.token_hex(6);
}

impl batch_when -> str {
    if batch_clock[0] == "" {
        batch_clock[0] = now_iso();
    }
    return batch_clock[0];
}

impl batch_tid -> str {
    if batch_clock[1] == "" {
        batch_clock[1] = "tr_" + format(now_ms(), "012x") + secrets.token_hex(3);
        batch_seq[0] = 0;
    }
    batch_seq[0] += 1;
    return batch_clock[1] + format(batch_seq[0], "06x");
}

impl begin_write(c: sqlite3.Connection) {
    c.execute("PRAGMA busy_timeout=0");
    tries = 0;
    while True {
        try {
            c.execute("BEGIN IMMEDIATE");
            break;
        } except sqlite3.OperationalError as e {
            tries += 1;
            if tries > 200000 {
                c.execute("PRAGMA busy_timeout=60000");
                raise e;
            }
            time.sleep(0.0001 if tries < 20 else 0.0005);
        }
    }
    c.execute("PRAGMA busy_timeout=60000");
}

impl checkpoint_loop {
    path = os.environ.get("LEDGER_DB", "/work/app/data/ledger.db");
    ckc = sqlite3.connect(path, timeout=60.0, isolation_level=None);
    ckc.execute("PRAGMA busy_timeout=60000");
    while True {
        time.sleep(0.5);
        try {
            ckc.execute("PRAGMA wal_checkpoint(PASSIVE)").fetchall();
        } except Exception as e {
            print("ledger: checkpoint failed:", type(e).__name__, str(e));
        }
    }
}

impl admin_token -> str {
    if admin_secret == "" {
        path = os.environ.get("LEDGER_ADMIN_TOKEN_FILE", "/work/ADMIN_TOKEN");
        try {
            with open(path) as f {
                admin_secret = f.read().strip();
            }
        } except OSError {
            admin_secret = "";
        }
    }
    return admin_secret;
}

impl token_digest(token: str) -> str {
    return hashlib.sha256(token.encode()).hexdigest();
}

impl hash_password(password: str) -> str {
    salt = secrets.token_bytes(16);
    made = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, hash_rounds);
    return f"pbkdf2_sha256${hash_rounds}${salt.hex()}${made.hex()}";
}

impl password_matches(password: str, stored: str) -> bool {
    parts = stored.split("$");
    if len(parts) != 4 or parts[0] != "pbkdf2_sha256" {
        return False;
    }
    made = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(parts[2]), int(parts[1]));
    return hmac.compare_digest(made.hex(), parts[3]);
}

impl read_body(asked: Request) -> dict[str, any] {
    if len(asked.body) == 0 {
        return {};
    }
    try {
        found: any = json.loads(asked.body.decode("utf-8"));
    } except Exception {
        raise ApiError(status=400, code="invalid_json");
    }
    if not isinstance(found, dict) {
        raise ApiError(status=400, code="invalid_json");
    }
    body: dict[str, any] = found;
    return body;
}

impl read_query(asked: Request) -> dict[str, str] {
    out: dict[str, str] = {};
    for (name, values) in parse_qs(asked.query).items() {
        if len(values) > 0 {
            out[name] = values[-1];
        }
    }
    return out;
}

impl need_str(body: dict[str, any], field: str) -> str {
    value: any = body.get(field);
    if not isinstance(value, str) {
        raise ApiError(status=400, code=f"invalid_{field}");
    }
    text: str = value;
    return text;
}

impl need_amount(body: dict[str, any]) -> int {
    value: any = body.get("amount");
    if isinstance(value, bool) or not isinstance(value, int) {
        raise ApiError(status=400, code="invalid_amount");
    }
    amount: int = value;
    if amount < 1 or amount > max_amount {
        raise ApiError(status=400, code="invalid_amount");
    }
    return amount;
}

impl need_currency(body: dict[str, any]) -> str {
    value: any = body.get("currency");
    if not isinstance(value, str) or value not in currencies {
        raise ApiError(status=400, code="invalid_currency");
    }
    cur: str = value;
    return cur;
}

impl need_key(body: dict[str, any]) -> str {
    value: any = body.get("key");
    if not isinstance(value, str) or re.match(key_rule, value) is None {
        raise ApiError(status=400, code="invalid_key");
    }
    key: str = value;
    if key.endswith("\n") {
        raise ApiError(status=400, code="invalid_key");
    }
    return key;
}

impl page_limit(query: dict[str, str], fallback: int, most: int) -> int {
    if "limit" not in query {
        return fallback;
    }
    text = query["limit"];
    if re.match("^[0-9]{1,9}$", text) is None {
        raise ApiError(status=400, code="invalid_limit");
    }
    n = int(text);
    if n < 1 {
        raise ApiError(status=400, code="invalid_limit");
    }
    return min(n, most);
}

impl page_cursor(query: dict[str, str], name: str) -> int | None {
    if name not in query or query[name] == "" {
        return None;
    }
    text = query[name];
    if re.match("^[0-9]{1,18}$", text) is None {
        raise ApiError(status=400, code="invalid_cursor");
    }
    return int(text);
}

impl who(asked: Request) -> Caller | None {
    header = asked.headers.get("authorization", "");
    if not header.startswith("Bearer ") {
        return None;
    }
    token = header[7:].strip();
    if token == "" {
        return None;
    }
    secret = admin_token();
    if secret != "" and hmac.compare_digest(token.encode(), secret.encode()) {
        return Caller(admin=True, account_id=0, username="admin");
    }
    digest = token_digest(token);
    if digest in callers {
        known = callers[digest];
        return Caller(admin=False, account_id=known[0], username=known[1]);
    }
    with guard {
        row: any = db().execute(
            "SELECT a.id, a.username FROM sessions s JOIN accounts a ON a.id = s.account_id "
                + "WHERE s.digest = ?",
            (digest,),
        ).fetchone();
    }
    if row is None {
        return None;
    }
    callers[digest] = (row[0], str(row[1]));
    return Caller(admin=False, account_id=row[0], username=row[1]);
}

impl need_caller(asked: Request) -> Caller {
    found = who(asked);
    if found is None {
        raise ApiError(status=401, code="unauthorized");
    }
    caller_: Caller = found;
    return caller_;
}

impl need_admin(asked: Request) -> Caller {
    caller_ = need_caller(asked);
    if not caller_.admin {
        raise ApiError(status=403, code="forbidden");
    }
    return caller_;
}

impl new_session(account_id: int) -> str {
    token = secrets.token_urlsafe(32);
    with guard {
        db().execute(
            "INSERT INTO sessions (digest, account_id) VALUES (?, ?)",
            (token_digest(token), account_id),
        );
    }
    return token;
}

impl user_view(account_id: int, username: str) -> dict[str, any] {
    return {"id": account_id, "username": username};
}

impl balance_of(account_id: int) -> int {
    return balances_of(account_id)["USD"];
}

impl transfer_view(row: any) -> dict[str, any] {
    out: dict[str, any] = {
        "id": row[0],
        "from": row[1],
        "to": row[2],
        "amount": row[3],
        "currency": row[4],
        "status": row[5],
        "createdAt": row[6],
    };
    if row[9] is not None {
        out["reverses"] = row[9];
    }
    if row[11] is not None {
        out["exchange"] = {
            "quoteId": row[10],
            "rate": row[13],
            "receive": row[12],
            "toCurrency": row[11],
        };
    }
    return out;
}

impl entry_view(row: any) -> dict[str, any] {
    return {
        "id": row[0],
        "transferId": row[1],
        "account": row[2],
        "amount": row[3],
        "currency": row[4],
        "balanceAfter": row[5],
        "counterparty": row[6],
        "at": row[7],
    };
}

impl account_by_name(username: str) -> any {
    if username in named {
        return named[username];
    }
    with guard {
        row: any = db().execute(
            "SELECT id, username, system FROM accounts WHERE username = ?", (username,)
        ).fetchone();
    }
    if row is not None {
        named[username] = (row[0], str(row[1]), row[2]);
    }
    return row;
}

impl remembered(owner: str, key: str, shape: str) -> Answer | None {
    row: any = db().execute(
        "SELECT shape, answer, code FROM request_keys WHERE owner = ? AND key = ?", (owner, key)
    ).fetchone();
    if row is None {
        return None;
    }
    if row[0] != shape {
        raise ApiError(status=409, code="key_reused");
    }
    data: dict[str, any] = json.loads(row[1]);
    if row[2] == 202 {
        return Answer(status=202, data=data);
    }
    return Answer(status=200, data=data);
}

impl move_money(
    owner: str,
    key: str,
    shape: str,
    from_id: int,
    to_id: int,
    amount: int,
    currency: str,
    at: str | None
) -> Answer {
    return submit(
        {
            "kind": "deposit",
            "owner": owner,
            "key": key,
            "shape": shape,
            "from_id": from_id,
            "to_id": to_id,
            "amount": amount,
            "currency": currency,
            "at": at,
        }
    );
}

impl op_deposit(c: sqlite3.Connection, op: dict[str, any]) -> Answer {
    owner: str = op["owner"];
    key: str = op["key"];
    shape: str = op["shape"];
    from_id: int = op["from_id"];
    to_id: int = op["to_id"];
    amount: int = op["amount"];
    currency: str = op["currency"];
    at: any = op.get("at");
    prior = remembered(owner, key, shape);
    if prior is not None {
        found: Answer = prior;
        return found;
    }
    src: any = c.execute("SELECT username, system FROM accounts WHERE id = ?", (from_id,)).fetchone();
    dst: any = c.execute("SELECT username, system FROM accounts WHERE id = ?", (to_id,)).fetchone();
    if src is None or dst is None {
        raise ApiError(status=404, code="unknown_user");
    }
    tid = batch_tid();
    when = batch_when() if at is None else str(at);
    c.execute(
        "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at) "
            + "VALUES (?, ?, ?, ?, ?, 'done', ?)",
        (tid, from_id, to_id, amount, currency, when),
    );
    src_after = bump(c, from_id, currency, -amount);
    dst_after = bump(c, to_id, currency, amount);
    two_entries(c, tid, from_id, to_id, currency, amount, src_after, dst_after, when);
    shown = src_after;
    if src[1] == 1 {
        shown = dst_after;
    }
    data: dict[str, any] = {
        "transfer": {
            "id": tid,
            "from": src[0],
            "to": dst[0],
            "amount": amount,
            "currency": currency,
            "status": "done",
            "createdAt": when,
        },
        "balance": shown,
    };
    c.execute(
        "INSERT INTO request_keys (owner, key, shape, answer) VALUES (?, ?, ?, ?)",
        (owner, key, shape, json.dumps(data)),
    );
    return Answer(status=201, data=data);
}

impl do_signup(asked: Request) -> Response {
    body = read_body(asked);
    username = need_str(body, "username");
    password = need_str(body, "password");
    if re.match(name_rule, username) is None
        or username.endswith("\n")
        or username in reserved_names
    {
        raise ApiError(status=400, code="invalid_username");
    }
    if len(password) < 8 {
        raise ApiError(status=400, code="invalid_password");
    }
    if account_by_name(username) is not None {
        raise ApiError(status=409, code="username_taken");
    }
    stored = hash_password(password);
    token = secrets.token_urlsafe(32);
    with guard {
        c = db();
        begin_write(c);
        try {
            made = c.execute(
                "INSERT INTO accounts (username, pw, system, balance, created_at) "
                    + "VALUES (?, ?, 0, 0, ?)",
                (username, stored, now_iso()),
            );
            account_id: int = made.lastrowid;
            c.execute(
                "INSERT INTO sessions (digest, account_id) VALUES (?, ?)",
                (token_digest(token), account_id),
            );
            c.execute("COMMIT");
        } except sqlite3.IntegrityError {
            c.execute("ROLLBACK");
            raise ApiError(status=409, code="username_taken");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(201, {"token": token, "user": user_view(account_id, username)});
}

impl do_login(asked: Request) -> Response {
    body = read_body(asked);
    username = need_str(body, "username");
    password = need_str(body, "password");
    with guard {
        row: any = db().execute(
            "SELECT id, username, pw FROM accounts WHERE username = ? AND system = 0", (username,)
        ).fetchone();
    }
    if row is None or row[2] is None or not password_matches(password, row[2]) {
        raise ApiError(status=401, code="invalid_credentials");
    }
    token = new_session(row[0]);
    return reply(200, {"token": token, "user": user_view(row[0], row[1])});
}

impl do_me(asked: Request) -> Response {
    caller_ = need_caller(asked);
    if caller_.admin {
        return reply(
            200, {"user": {"id": 0, "username": "admin"}, "balances": zero_balances(), "admin": True}
        );
    }
    return reply(
        200,
        {
            "user": user_view(caller_.account_id, caller_.username),
            "balances": balances_of(caller_.account_id),
        },
    );
}

impl do_my_entries(asked: Request) -> Response {
    caller_ = need_caller(asked);
    query = read_query(asked);
    limit = page_limit(query, 50, 500);
    before = page_cursor(query, "before");
    if caller_.admin {
        return reply(200, {"entries": [], "next": None});
    }
    sql = "SELECT e.id, e.transfer_id, a.username, e.amount, e.currency, e.balance_after, "
        + "c.username, e.at FROM entries e JOIN accounts a ON a.id = e.account_id "
        + "JOIN accounts c ON c.id = e.counterparty_id WHERE e.account_id = ? ";
    args: list[int] = [caller_.account_id];
    if before is not None {
        sql = sql + "AND e.id < ? ";
        args.append(before);
    }
    sql = sql + "ORDER BY e.id DESC LIMIT ?";
    args.append(limit + 1);
    with guard {
        rows: list[any] = db().execute(sql, tuple(args)).fetchall();
    }
    more = len(rows) > limit;
    rows = rows[:limit];
    next: str | None = None;
    if more and len(rows) > 0 {
        next = str(rows[-1][0]);
    }
    return reply(200, {"entries": [entry_view(r) for r in rows], "next": next});
}

impl do_transfer(asked: Request) -> Response {
    caller_ = need_caller(asked);
    body = read_body(asked);
    to = need_str(body, "to");
    amount = need_amount(body);
    currency = need_currency(body);
    key = need_key(body);
    device = need_device(asked);
    if caller_.admin {
        raise ApiError(status=403, code="admin_has_no_wallet");
    }
    quote_raw: any = body.get("quoteId");
    if quote_raw is not None {
        if not isinstance(quote_raw, str) or quote_raw == "" or len(quote_raw) > 100 {
            raise ApiError(status=400, code="invalid_quoteId");
        }
        quote_id: str = quote_raw;
        xshape = json.dumps(["exchange", to, amount, currency, quote_id]);
        made = exchange_money(caller_, key, xshape, to, amount, currency, quote_id, device);
        return reply(made.status, made.data);
    }
    if to == caller_.username {
        raise ApiError(status=400, code="cannot_send_to_yourself");
    }
    shape = json.dumps(["transfer", to, amount, currency]);
    target = account_by_name(to);
    if target is None or target[2] == 1 {
        with guard {
            prior = remembered(f"u{caller_.account_id}", key, shape);
        }
        if prior is not None {
            seen: Answer = prior;
            return reply(seen.status, seen.data);
        }
        raise ApiError(status=404, code="unknown_user");
    }
    done = send_money(caller_, key, shape, target[0], str(target[1]), amount, currency, device);
    return reply(done.status, done.data);
}

impl need_device(asked: Request) -> str | None {
    raw = asked.headers.get("x-device-id", None);
    if raw is None {
        return None;
    }
    text = str(raw).strip();
    if text == "" {
        return None;
    }
    if len(text) > 64 {
        raise ApiError(status=400, code="invalid_device");
    }
    return text;
}

impl fraud_rules(c: sqlite3.Connection) -> dict[str, any] {
    row: any = c.execute("SELECT v FROM meta WHERE k = 'fraud'").fetchone();
    if row is None {
        return {"velocityPerMinute": None, "newDeviceLimit": None};
    }
    rules: dict[str, any] = json.loads(row[0]);
    return rules;
}

impl screen(c: sqlite3.Connection, from_id: int, amount: int, device: str | None) -> bool {
    if len(rules_cache) == 0 {
        for (k, v) in fraud_rules(c).items() {
            rules_cache[k] = v;
        }
    }
    rules = rules_cache;
    per_minute: any = rules.get("velocityPerMinute");
    if per_minute is not None {
        since = to_utc_iso(datetime.now(timezone.utc) - timedelta(seconds=60));
        n: int = c.execute(
            "SELECT COUNT(*) FROM transfers WHERE from_id = ? AND created_at > ? "
                + "AND reverses IS NULL",
            (from_id, since),
        ).fetchone()[0];
        if n >= per_minute {
            raise ApiError(status=429, code="fraud", rule="velocity");
        }
    }
    limit: any = rules.get("newDeviceLimit");
    if limit is None or device is None or amount <= limit {
        return False;
    }
    known: any = c.execute(
        "SELECT 1 FROM known_devices WHERE account_id = ? AND device = ?", (from_id, device)
    ).fetchone();
    return known is None;
}

impl balance_in(c: sqlite3.Connection, account_id: int, currency: str) -> int {
    row: any = c.execute(
        "SELECT balance FROM balances WHERE account_id = ? AND currency = ?",
        (account_id, currency),
    ).fetchone();
    if row is None {
        return 0;
    }
    n: int = row[0];
    return n;
}

impl know_device(c: sqlite3.Connection, account_id: int, device: str | None) {
    if device is not None {
        c.execute(
            "INSERT OR IGNORE INTO known_devices (account_id, device) VALUES (?, ?)",
            (account_id, device),
        );
    }
}

impl send_money(
    caller_: Caller,
    key: str,
    shape: str,
    to_id: int,
    to_name: str,
    amount: int,
    currency: str,
    device: str | None
) -> Answer {
    return submit(
        {
            "kind": "transfer",
            "from_id": caller_.account_id,
            "from_name": caller_.username,
            "key": key,
            "shape": shape,
            "to_id": to_id,
            "to_name": to_name,
            "amount": amount,
            "currency": currency,
            "device": device,
        }
    );
}

impl op_transfer(c: sqlite3.Connection, op: dict[str, any]) -> Answer {
    from_id: int = op["from_id"];
    from_name: str = op["from_name"];
    key: str = op["key"];
    shape: str = op["shape"];
    to_id: int = op["to_id"];
    to_name: str = op["to_name"];
    amount: int = op["amount"];
    currency: str = op["currency"];
    device: str | None = op.get("device");
    owner = f"u{from_id}";
    prior = remembered(owner, key, shape);
    if prior is not None {
        found: Answer = prior;
        return found;
    }
    hold = screen(c, from_id, amount, device);
    tid = batch_tid();
    when = batch_when();
    status = "held" if hold else "done";
    c.execute(
        "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, "
            + "device) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        (tid, from_id, to_id, amount, currency, status, when, device),
    );
    shown = 0;
    if hold {
        shown = balance_in(c, from_id, currency);
    } else {
        shown = bump(c, from_id, currency, -amount);
        got = bump(c, to_id, currency, amount);
        two_entries(c, tid, from_id, to_id, currency, amount, shown, got, when);
        know_device(c, from_id, device);
    }
    data: dict[str, any] = {
        "transfer": {
            "id": tid,
            "from": from_name,
            "to": to_name,
            "amount": amount,
            "currency": currency,
            "status": status,
            "createdAt": when,
        },
        "balance": shown,
    };
    c.execute(
        "INSERT INTO request_keys (owner, key, shape, answer, code) VALUES (?, ?, ?, ?, ?)",
        (owner, key, shape, json.dumps(data), 202 if hold else None),
    );
    return Answer(status=202 if hold else 201, data=data);
}

impl do_get_transfer(asked: Request, id: str) -> Response {
    caller_ = need_caller(asked);
    with guard {
        row: any = load_transfer(db(), id);
    }
    if row is None {
        raise ApiError(status=404, code="not_found");
    }
    if not caller_.admin and row[7] != caller_.account_id and row[8] != caller_.account_id {
        raise ApiError(status=404, code="not_found");
    }
    return reply(200, transfer_view(row));
}

impl do_admin_users(asked: Request) -> Response {
    need_admin(asked);
    body = read_body(asked);
    found: any = body.get("users");
    if not isinstance(found, list) {
        raise ApiError(status=400, code="invalid_users");
    }
    users: list[any] = found;
    if len(users) > 1000 {
        raise ApiError(status=400, code="too_many_users");
    }
    wanted: list[tuple[str, str]] = [];
    for u in users {
        if not isinstance(u, dict) {
            raise ApiError(status=400, code="invalid_users");
        }
        name: any = u.get("username");
        token: any = u.get("token");
        if not isinstance(name, str)
            or re.match(name_rule, name) is None
            or name.endswith("\n")
            or name in reserved_names
        {
            raise ApiError(status=400, code="invalid_username");
        }
        if not isinstance(token, str) or len(token) < 8 or len(token) > 512 {
            raise ApiError(status=400, code="invalid_token");
        }
        wanted.append((name, token));
    }
    created = 0;
    with guard {
        c = db();
        begin_write(c);
        try {
            at = now_iso();
            for (name, token) in wanted {
                made = c.execute(
                    "INSERT OR IGNORE INTO accounts (username, pw, system, balance, created_at) "
                        + "VALUES (?, NULL, 0, 0, ?)",
                    (name, at),
                );
                if made.rowcount == 1 {
                    created += 1;
                    c.execute(
                        "INSERT OR IGNORE INTO sessions (digest, account_id) VALUES (?, ?)",
                        (token_digest(token), made.lastrowid),
                    );
                }
            }
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(201, {"created": created});
}

impl do_deposit(asked: Request) -> Response {
    need_admin(asked);
    body = read_body(asked);
    username = need_str(body, "username");
    amount = need_amount(body);
    currency = need_currency(body);
    key = need_key(body);
    at = need_at(body);
    shape = json.dumps(["deposit", username, amount, currency]);
    if at is not None {
        shape = json.dumps(["deposit", username, amount, currency, body.get("at")]);
    }
    target = account_by_name(username);
    external = account_by_name("external");
    if target is None or target[2] == 1 or external is None {
        with guard {
            prior = remembered("admin", key, shape);
        }
        if prior is not None {
            seen: Answer = prior;
            return reply(seen.status, seen.data);
        }
        raise ApiError(status=404, code="unknown_user");
    }
    done = move_money("admin", key, shape, external[0], target[0], amount, currency, at);
    return reply(done.status, done.data);
}

impl do_admin_accounts(asked: Request) -> Response {
    need_admin(asked);
    query = read_query(asked);
    limit = page_limit(query, 100, 1000);
    after = page_cursor(query, "after");
    start = after if after is not None else 0;
    with guard {
        rows: list[any] = db().execute(
            "SELECT id, username FROM accounts WHERE id > ? ORDER BY id LIMIT ?",
            (start, limit + 1),
        ).fetchall();
        more = len(rows) > limit;
        rows = rows[:limit];
        held: list[any] = [];
        if len(rows) > 0 {
            held = db().execute(
                "SELECT account_id, currency, balance FROM balances "
                    + "WHERE account_id > ? AND account_id <= ?",
                (start, rows[-1][0]),
            ).fetchall();
        }
    }
    by_id: dict[int, dict[str, int]] = {};
    for r in rows {
        by_id[r[0]] = zero_balances();
    }
    for h in held {
        if h[0] in by_id {
            by_id[h[0]][str(h[1])] = h[2];
        }
    }
    next: str | None = None;
    if more and len(rows) > 0 {
        next = str(rows[-1][0]);
    }
    return reply(
        200,
        {"accounts": [{"account": r[1], "balances": by_id[r[0]]} for r in rows], "next": next},
    );
}

impl do_admin_entries(asked: Request) -> Response {
    need_admin(asked);
    query = read_query(asked);
    limit = page_limit(query, 100, 1000);
    after = page_cursor(query, "after");
    with guard {
        rows: list[any] = db().execute(
            "SELECT e.id, e.transfer_id, a.username, e.amount, e.currency, e.balance_after, "
                + "c.username, e.at FROM entries e JOIN accounts a ON a.id = e.account_id "
                + "JOIN accounts c ON c.id = e.counterparty_id WHERE e.id > ? ORDER BY e.id LIMIT ?",
            (after if after is not None else 0, limit + 1),
        ).fetchall();
    }
    more = len(rows) > limit;
    rows = rows[:limit];
    next: str | None = None;
    if more and len(rows) > 0 {
        next = str(rows[-1][0]);
    }
    return reply(200, {"entries": [entry_view(r) for r in rows], "next": next});
}

impl route(asked: Request, rest: str) -> Response {
    m = asked.method;
    path = rest.strip("/");
    parts = path.split("/");
    if m == "POST" and path == "signup" {
        return do_signup(asked);
    }
    if m == "POST" and path == "login" {
        return do_login(asked);
    }
    if m == "GET" and path == "me" {
        return do_me(asked);
    }
    if m == "GET" and path == "me/entries" {
        return do_my_entries(asked);
    }
    if m == "POST" and path == "transfers" {
        return do_transfer(asked);
    }
    if m == "GET" and len(parts) == 2 and parts[0] == "transfers" and parts[1] != "" {
        return do_get_transfer(asked, parts[1]);
    }
    if m == "POST" and path == "fx/quotes" {
        return do_quote(asked);
    }
    if m == "GET" and len(parts) == 2 and parts[0] == "statements" and parts[1] != "" {
        return do_statement(asked, parts[1]);
    }
    if m == "POST" and path == "admin/users" {
        return do_admin_users(asked);
    }
    if m == "POST" and path == "admin/deposits" {
        return do_deposit(asked);
    }
    if m == "GET" and path == "admin/accounts" {
        return do_admin_accounts(asked);
    }
    if m == "GET" and path == "admin/entries" {
        return do_admin_entries(asked);
    }
    if m == "PUT" and path == "admin/rates" {
        return do_rates(asked);
    }
    if m == "POST" and path == "admin/reconciliation" {
        return do_recon_run(asked);
    }
    if m == "GET" and path == "admin/reconciliation" {
        return do_recon_get(asked);
    }
    if m == "POST"
        and len(parts) == 4
        and parts[0] == "admin"
        and parts[1] == "transfers"
        and parts[2] != ""
        and parts[3] == "reverse"
    {
        return do_reverse(asked, parts[2]);
    }
    if m == "PUT" and path == "admin/fraud" {
        return do_fraud_put(asked);
    }
    if m == "GET" and path == "admin/fraud" {
        return do_fraud_get(asked);
    }
    if m == "GET" and path == "admin/held" {
        return do_held(asked);
    }
    if m == "GET" and path == "me/held" {
        return do_my_held(asked);
    }
    if m == "POST"
        and len(parts) == 4
        and parts[0] == "admin"
        and parts[1] == "transfers"
        and parts[2] != ""
        and parts[3] == "approve"
    {
        return do_approve(asked, parts[2]);
    }
    if m == "POST"
        and len(parts) == 4
        and parts[0] == "admin"
        and parts[1] == "transfers"
        and parts[2] != ""
        and parts[3] == "reject"
    {
        return do_reject(asked, parts[2]);
    }
    return fail(404, "not_found");
}

impl answer(asked: Request, rest: str) -> Response {
    try {
        return route(asked, rest);
    } except ApiError as e {
        if e.rule != "" {
            return reply(e.status, {"error": e.code, "rule": e.rule});
        }
        return fail(e.status, e.code);
    } except Exception as e {
        print("ledger: request failed:", asked.method, asked.path, type(e).__name__, str(e));
        return fail(503, "unavailable");
    }
}

impl healthz(asked: Request) -> Response {
    db();
    return reply(200, {"ok": True});
}

impl api_get(asked: Request, rest: str) -> Response {
    return answer(asked, rest);
}

impl api_post(asked: Request, rest: str) -> Response {
    return answer(asked, rest);
}

impl api_put(asked: Request, rest: str) -> Response {
    return answer(asked, rest);
}

impl api_patch(asked: Request, rest: str) -> Response {
    return answer(asked, rest);
}

impl api_delete(asked: Request, rest: str) -> Response {
    return answer(asked, rest);
}

impl zero_balances -> dict[str, int] {
    out: dict[str, int] = {};
    for cur in currencies {
        out[cur] = 0;
    }
    return out;
}

impl balances_of(account_id: int) -> dict[str, int] {
    out = zero_balances();
    with guard {
        rows: list[any] = db().execute(
            "SELECT currency, balance FROM balances WHERE account_id = ?", (account_id,)
        ).fetchall();
    }
    for r in rows {
        out[str(r[0])] = r[1];
    }
    return out;
}

impl bump(c: sqlite3.Connection, account_id: int, currency: str, amount: int) -> int {
    sys = 1 if account_id in system_ids else 0;
    rows: list[any] = [];
    try {
        if amount < 0 and sys == 0 {
            rows = c.execute(
                "UPDATE balances SET balance = balance + ? "
                    + "WHERE account_id = ? AND currency = ? AND balance + ? >= 0 RETURNING balance",
                (amount, account_id, currency, amount),
            ).fetchall();
        } else {
            rows = c.execute(
                "INSERT INTO balances (account_id, currency, system, balance) VALUES (?, ?, ?, ?) "
                    + "ON CONFLICT (account_id, currency) DO UPDATE "
                    + "SET balance = balance + excluded.balance RETURNING balance",
                (account_id, currency, sys, amount),
            ).fetchall();
        }
    } except sqlite3.IntegrityError {
        raise ApiError(status=422, code="insufficient_funds");
    }
    if len(rows) != 1 {
        raise ApiError(status=422, code="insufficient_funds");
    }
    after: int = rows[0][0];
    if sys == 0 and after < 0 {
        raise ApiError(status=422, code="insufficient_funds");
    }
    return after;
}

impl two_entries(
    c: sqlite3.Connection,
    tid: str,
    a_id: int,
    b_id: int,
    currency: str,
    amount: int,
    a_after: int,
    b_after: int,
    at: str
) {
    c.execute(
        "INSERT INTO entries (transfer_id, account_id, amount, currency, balance_after, "
            + "counterparty_id, at) VALUES (?, ?, ?, ?, ?, ?, ?), (?, ?, ?, ?, ?, ?, ?)",
        (tid, a_id, -amount, currency, a_after, b_id, at, tid, b_id, amount, currency, b_after, a_id, at),
    );
}

impl apply_leg(
    c: sqlite3.Connection,
    tid: str,
    account_id: int,
    currency: str,
    amount: int,
    counterparty_id: int,
    at: str
) -> int {
    after = bump(c, account_id, currency, amount);
    c.execute(
        "INSERT INTO entries (transfer_id, account_id, amount, currency, balance_after, "
            + "counterparty_id, at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        (tid, account_id, amount, currency, after, counterparty_id, at),
    );
    return after;
}

impl transfer_sql -> str {
    return "SELECT t.id, f.username, d.username, t.amount, t.currency, t.status, t.created_at, "
        + "t.from_id, t.to_id, t.reverses, t.quote_id, t.to_currency, t.receive, t.rate "
        + "FROM transfers t JOIN accounts f ON f.id = t.from_id "
        + "JOIN accounts d ON d.id = t.to_id WHERE t.id = ?";
}

impl load_transfer(c: sqlite3.Connection, id: str) -> any {
    return c.execute(transfer_sql(), (id,)).fetchone();
}

impl to_utc_iso(moment: datetime) -> str {
    return moment.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace(
        "+00:00", "Z"
    );
}

impl now_ms -> int {
    return int(time.time() * 1000);
}

impl need_at(body: dict[str, any]) -> str | None {
    value: any = body.get("at");
    if value is None {
        return None;
    }
    if not isinstance(value, str) or len(value) < 10 or len(value) > 40 {
        raise ApiError(status=400, code="invalid_at");
    }
    text: str = value;
    try {
        if text.endswith("Z") or text.endswith("z") {
            text = text[:-1] + "+00:00";
        }
        moment = datetime.fromisoformat(text);
    } except Exception {
        raise ApiError(status=400, code="invalid_at");
    }
    if moment.tzinfo is None {
        moment = moment.replace(tzinfo=timezone.utc);
    }
    if moment > datetime.now(timezone.utc) {
        raise ApiError(status=400, code="at_in_future");
    }
    if moment.astimezone(timezone.utc).year < 1970 {
        raise ApiError(status=400, code="invalid_at");
    }
    return to_utc_iso(moment);
}

impl exchange_receive(amount: int, rate: str, from_cur: str, to_cur: str) -> int {
    shift = minor_digits[to_cur] - minor_digits[from_cur];
    with localcontext() as ctx {
        ctx.prec = 100;
        exact = Decimal(amount) * Decimal(rate) * Decimal(10) ** shift;
        floored = exact.to_integral_value(rounding=ROUND_FLOOR);
        if floored > Decimal(max_amount) {
            raise ApiError(status=400, code="amount_too_large");
        }
        got = int(floored);
    }
    if got < 1 {
        raise ApiError(status=400, code="amount_too_small");
    }
    return got;
}

impl exchange_money(
    caller_: Caller,
    key: str,
    shape: str,
    to: str,
    amount: int,
    currency: str,
    quote_id: str,
    device: str | None
) -> Answer {
    return submit(
        {
            "kind": "exchange",
            "from_id": caller_.account_id,
            "from_name": caller_.username,
            "key": key,
            "shape": shape,
            "to": to,
            "amount": amount,
            "currency": currency,
            "quote_id": quote_id,
            "device": device,
        }
    );
}

impl op_exchange(c: sqlite3.Connection, op: dict[str, any]) -> Answer {
    from_id: int = op["from_id"];
    from_name: str = op["from_name"];
    key: str = op["key"];
    shape: str = op["shape"];
    to: str = op["to"];
    amount: int = op["amount"];
    currency: str = op["currency"];
    quote_id: str = op["quote_id"];
    device: str | None = op.get("device");
    owner = f"u{from_id}";
    prior = remembered(owner, key, shape);
    if prior is not None {
        found: Answer = prior;
        return found;
    }
    q: any = c.execute(
        "SELECT owner_id, from_cur, to_cur, amount, rate, receive, expires_ms, used_by "
            + "FROM quotes WHERE id = ?",
        (quote_id,),
    ).fetchone();
    if q is None or q[0] != from_id {
        raise ApiError(status=404, code="unknown_quote");
    }
    if q[3] != amount or q[1] != currency {
        raise ApiError(status=400, code="quote_mismatch");
    }
    dst: any = c.execute(
        "SELECT id, username, system FROM accounts WHERE username = ?", (to,)
    ).fetchone();
    if dst is None or dst[2] == 1 {
        raise ApiError(status=404, code="unknown_user");
    }
    if q[7] is not None {
        raise ApiError(status=409, code="quote_used");
    }
    if now_ms() > q[6] {
        raise ApiError(status=410, code="quote_expired");
    }
    fx: any = c.execute("SELECT id FROM accounts WHERE username = 'fx'").fetchone();
    fx_id: int = fx[0];
    to_id: int = dst[0];
    to_cur: str = q[2];
    receive: int = q[5];
    rate: str = q[4];
    hold = screen(c, from_id, amount, device);
    status = "held" if hold else "done";
    tid = batch_tid();
    when = batch_when();
    c.execute(
        "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, "
            + "quote_id, to_currency, receive, rate, device) "
            + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        (tid, from_id, to_id, amount, currency, status, when, quote_id, to_cur, receive, rate, device),
    );
    src_after = 0;
    if hold {
        src_after = balance_in(c, from_id, currency);
    } else {
        src_after = apply_leg(c, tid, from_id, currency, -amount, fx_id, when);
        apply_leg(c, tid, fx_id, currency, amount, from_id, when);
        apply_leg(c, tid, fx_id, to_cur, -receive, to_id, when);
        apply_leg(c, tid, to_id, to_cur, receive, fx_id, when);
        know_device(c, from_id, device);
    }
    c.execute("UPDATE quotes SET used_by = ? WHERE id = ?", (tid, quote_id));
    data: dict[str, any] = {
        "transfer": {
            "id": tid,
            "from": from_name,
            "to": dst[1],
            "amount": amount,
            "currency": currency,
            "status": status,
            "createdAt": when,
            "exchange": {
                "quoteId": quote_id,
                "rate": rate,
                "receive": receive,
                "toCurrency": to_cur,
            },
        },
        "balance": src_after,
    };
    c.execute(
        "INSERT INTO request_keys (owner, key, shape, answer, code) VALUES (?, ?, ?, ?, ?)",
        (owner, key, shape, json.dumps(data), 202 if hold else None),
    );
    return Answer(status=202 if hold else 201, data=data);
}

impl op_quote(c: sqlite3.Connection, op: dict[str, any]) -> Answer {
    c.execute(
        "INSERT INTO quotes (id, owner_id, from_cur, to_cur, amount, rate, receive, "
            + "expires_ms, expires_at, used_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)",
        (
            op["id"],
            op["owner_id"],
            op["from"],
            op["to"],
            op["amount"],
            op["rate"],
            op["receive"],
            op["expires_ms"],
            op["expires_at"]
        ),
    );
    return Answer(status=201, data={});
}

impl run_op(c: sqlite3.Connection, op: dict[str, any]) -> Answer {
    kind = op.get("kind", "");
    if kind == "transfer" {
        return op_transfer(c, op);
    }
    if kind == "exchange" {
        return op_exchange(c, op);
    }
    if kind == "deposit" {
        return op_deposit(c, op);
    }
    if kind == "quote" {
        return op_quote(c, op);
    }
    raise ApiError(status=400, code="unknown_op");
}

impl run_ops(ops: list[dict[str, any]]) -> list[dict[str, any]] {
    out: list[dict[str, any]] = [];
    with guard {
        c = db();
        rules_cache.clear();
        batch_clock[0] = "";
        batch_clock[1] = "";
        try {
            begin_write(c);
            for op in ops {
                c.execute("SAVEPOINT op");
                try {
                    done = run_op(c, op);
                    c.execute("RELEASE op");
                    out.append({"status": done.status, "data": done.data});
                } except ApiError as e {
                    c.execute("ROLLBACK TO op");
                    c.execute("RELEASE op");
                    out.append({"status": e.status, "error": e.code, "rule": e.rule});
                }
            }
            c.execute("COMMIT");
        } except Exception as e {
            print("ledger: batch failed:", type(e).__name__, str(e));
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            return [{"status": 503, "error": "unavailable", "rule": ""} for o in ops];
        }
    }
    return out;
}

impl internal_secret -> str {
    return hashlib.sha256(("ledger-internal:" + admin_token()).encode()).hexdigest();
}

impl outcome(result: dict[str, any]) -> Answer {
    status: int = result.get("status", 503);
    if "error" in result {
        raise ApiError(status=status, code=str(result["error"]), rule=str(result.get("rule", "")));
    }
    data: dict[str, any] = result.get("data", {});
    return Answer(status=status, data=data);
}

impl submit(op: dict[str, any]) -> Answer {
    target = os.environ.get("LEDGER_WRITER", "");
    if target == "" {
        return outcome(run_ops([op])[0]);
    }
    slot = Slot(op=op, done=threading.Event());
    with batch_cond {
        batch_queue.append(slot);
        if batchers < 1 {
            batchers += 1;
            threading.Thread(target=batch_loop, name="batch").start();
        }
        batch_cond.notify();
    }
    if not slot.done.wait(90.0) {
        raise ApiError(status=503, code="unavailable");
    }
    return outcome(slot.result);
}

impl recv_exact(sock: socket.socket, n: int) -> bytes {
    got = b"";
    while len(got) < n {
        chunk = sock.recv(min(1048576, n - len(got)));
        if len(chunk) == 0 {
            raise ConnectionError("the writer closed the connection");
        }
        got = got + chunk;
    }
    return got;
}

impl frame(data: dict[str, any]) -> bytes {
    payload = json.dumps(data).encode();
    return len(payload).to_bytes(4, "big") + payload;
}

impl send_batch(sock: socket.socket, body: bytes) -> list[dict[str, any]] {
    sock.sendall(body);
    n = int.from_bytes(recv_exact(sock, 4), "big");
    parsed: dict[str, any] = json.loads(recv_exact(sock, n).decode("utf-8"));
    results: list[dict[str, any]] = parsed["results"];
    return results;
}

impl batch_loop {
    target = os.environ.get("LEDGER_WRITER", "");
    host = target.split(":")[0];
    port = int(target.split(":")[1]);
    link: socket.socket | None = None;
    while True {
        taken: list[Slot] = [];
        with batch_cond {
            while len(batch_queue) == 0 {
                batch_cond.wait();
            }
            while len(batch_queue) > 0 and len(taken) < 500 {
                taken.append(batch_queue.pop(0));
            }
        }
        body = frame({"secret": internal_secret(), "ops": [t.op for t in taken]});
        results: list[dict[str, any]] = [];
        for attempt in range(2) {
            try {
                if link is None {
                    made = socket.create_connection((host, port), timeout=60.0);
                    made.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
                    link = made;
                }
                live: socket.socket = link;
                results = send_batch(live, body);
                break;
            } except Exception as e {
                if link is not None {
                    try {
                        link.close();
                    } except Exception { }
                }
                link = None;
                results = [];
            }
        }
        for (i, t) in enumerate(taken) {
            if len(results) == len(taken) {
                t.result = results[i];
            } else {
                t.result = {"status": 503, "error": "unavailable", "rule": ""};
            }
            t.done.set();
        }
    }
}

impl start_writer {
    target = os.environ.get("LEDGER_WRITER_LISTEN", "127.0.0.1:8098");
    host = target.split(":")[0];
    port = int(target.split(":")[1]);
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM);
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1);
    srv.bind((host, port));
    srv.listen(128);
    threading.Thread(target=writer_loop, args=(srv,), name="writer").start();
}

impl writer_loop(srv: socket.socket) {
    sel = selectors.DefaultSelector();
    sel.register(srv, selectors.EVENT_READ, "accept");
    bufs: dict[int, bytes] = {};
    socks: dict[int, socket.socket] = {};
    secret = internal_secret();
    while True {
        events: list[any] = [];
        try {
            events = sel.select(1.0);
        } except Exception as e {
            print("ledger: writer select failed:", type(e).__name__, str(e));
            time.sleep(0.01);
        }
        ready: list[tuple[int, list[dict[str, any]]]] = [];
        for (key, mask) in events {
            if key.data == "accept" {
                try {
                    (peer, addr) = srv.accept();
                    peer.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
                    fd = peer.fileno();
                    socks[fd] = peer;
                    bufs[fd] = b"";
                    sel.register(peer, selectors.EVENT_READ, "peer");
                } except Exception as e {
                    print("ledger: writer accept failed:", type(e).__name__, str(e));
                }
                continue;
            }
            sock: socket.socket = key.fileobj;
            fd = sock.fileno();
            chunk = b"";
            try {
                chunk = sock.recv(1048576);
            } except Exception {
                chunk = b"";
            }
            if len(chunk) == 0 {
                try {
                    sel.unregister(sock);
                } except Exception { }
                sock.close();
                socks.pop(fd, None);
                bufs.pop(fd, None);
                continue;
            }
            buf = bufs.get(fd, b"") + chunk;
            while len(buf) >= 4 {
                n = int.from_bytes(buf[0:4], "big");
                if len(buf) < 4 + n {
                    break;
                }
                msg: dict[str, any] = {};
                try {
                    msg = json.loads(buf[4:4 + n].decode("utf-8"));
                } except Exception {
                    msg = {};
                }
                buf = buf[4 + n:];
                given = str(msg.get("secret", ""));
                if hmac.compare_digest(given.encode(), secret.encode()) {
                    ops: list[dict[str, any]] = msg.get("ops", []);
                    ready.append((fd, ops));
                } else {
                    ready.append((fd, []));
                }
            }
            bufs[fd] = buf;
        }
        if len(ready) == 0 {
            continue;
        }
        every: list[dict[str, any]] = [];
        for (fd2, ops2) in ready {
            every.extend(ops2);
        }
        results: list[dict[str, any]] = [];
        if len(every) > 0 {
            results = run_ops(every);
        }
        at = 0;
        for (fd3, ops3) in ready {
            part = results[at:at + len(ops3)];
            at += len(ops3);
            if fd3 not in socks {
                continue;
            }
            peer2 = socks[fd3];
            try {
                peer2.sendall(frame({"results": part}));
            } except Exception {
                try {
                    sel.unregister(peer2);
                } except Exception { }
                peer2.close();
                socks.pop(fd3, None);
                bufs.pop(fd3, None);
            }
        }
    }
}

impl do_rates(asked: Request) -> Response {
    need_admin(asked);
    body = read_body(asked);
    given: any = body.get("rates");
    if not isinstance(given, dict) {
        raise ApiError(status=400, code="invalid_rates");
    }
    wanted: list[tuple[str, str]] = [];
    for (pair, value) in given.items() {
        if not isinstance(pair, str) or re.match("^[A-Z]{3}/[A-Z]{3}$", pair) is None {
            raise ApiError(status=400, code="invalid_pair");
        }
        p: str = pair;
        left = p[0:3];
        right = p[4:7];
        if left not in currencies or right not in currencies or left == right {
            raise ApiError(status=400, code="invalid_pair");
        }
        if not isinstance(value, str) or re.match(rate_rule, value) is None {
            raise ApiError(status=400, code="invalid_rate");
        }
        text: str = value;
        if text.endswith("\n") or Decimal(text) <= Decimal(0) {
            raise ApiError(status=400, code="invalid_rate");
        }
        wanted.append((p, text));
    }
    with guard {
        c = db();
        begin_write(c);
        try {
            for (p2, t2) in wanted {
                c.execute("INSERT OR REPLACE INTO rates (pair, rate) VALUES (?, ?)", (p2, t2));
            }
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
        rows: list[any] = c.execute("SELECT pair, rate FROM rates ORDER BY pair").fetchall();
    }
    out: dict[str, str] = {};
    for r in rows {
        out[str(r[0])] = str(r[1]);
    }
    return reply(200, {"rates": out});
}

impl do_quote(asked: Request) -> Response {
    caller_ = need_caller(asked);
    body = read_body(asked);
    from_raw: any = body.get("from");
    to_raw: any = body.get("to");
    if not isinstance(from_raw, str) or from_raw not in currencies {
        raise ApiError(status=400, code="invalid_from");
    }
    if not isinstance(to_raw, str) or to_raw not in currencies {
        raise ApiError(status=400, code="invalid_to");
    }
    from_cur: str = from_raw;
    to_cur: str = to_raw;
    if from_cur == to_cur {
        raise ApiError(status=400, code="same_currency");
    }
    amount = need_amount(body);
    if caller_.admin {
        raise ApiError(status=403, code="admin_has_no_wallet");
    }
    with guard {
        row: any = db().execute(
            "SELECT rate FROM rates WHERE pair = ?", (from_cur + "/" + to_cur,)
        ).fetchone();
    }
    if row is None {
        raise ApiError(status=404, code="no_rate");
    }
    rate: str = row[0];
    receive = exchange_receive(amount, rate, from_cur, to_cur);
    qid = "q_" + secrets.token_hex(12);
    made_ms = now_ms();
    expires_ms = made_ms + quote_ttl_ms;
    expires_at = to_utc_iso(datetime.fromtimestamp(expires_ms / 1000.0, timezone.utc));
    submit(
        {
            "kind": "quote",
            "id": qid,
            "owner_id": caller_.account_id,
            "from": from_cur,
            "to": to_cur,
            "amount": amount,
            "rate": rate,
            "receive": receive,
            "expires_ms": expires_ms,
            "expires_at": expires_at,
        }
    );
    return reply(
        201,
        {
            "id": qid,
            "from": from_cur,
            "to": to_cur,
            "amount": amount,
            "rate": rate,
            "receive": receive,
            "expiresAt": expires_at,
        },
    );
}

impl do_statement(asked: Request, month: str) -> Response {
    caller_ = need_caller(asked);
    query = read_query(asked);
    if re.match("^[0-9]{4}-(0[1-9]|1[0-2])$", month) is None or month.endswith("\n") {
        raise ApiError(status=400, code="invalid_month");
    }
    currency = query.get("currency", "USD");
    if currency not in currencies {
        raise ApiError(status=400, code="invalid_currency");
    }
    year = int(month[0:4]);
    mon = int(month[5:7]);
    if year < 1970 {
        raise ApiError(status=400, code="invalid_month");
    }
    now = datetime.now(timezone.utc);
    if year > now.year or (year == now.year and mon > now.month) {
        raise ApiError(status=404, code="future_month");
    }
    if caller_.admin {
        raise ApiError(status=403, code="admin_has_no_wallet");
    }
    start = f"{month}-01T00:00:00.000Z";
    ny = year + 1 if mon == 12 else year;
    nm = 1 if mon == 12 else mon + 1;
    end = f"{ny:04d}-{nm:02d}-01T00:00:00.000Z";
    with guard {
        c = db();
        opening_row: any = c.execute(
            "SELECT COALESCE(SUM(amount), 0) FROM entries "
                + "WHERE account_id = ? AND currency = ? AND at < ?",
            (caller_.account_id, currency, start),
        ).fetchone();
        rows: list[any] = c.execute(
            "SELECT e.id, e.transfer_id, a.username, e.amount, e.currency, e.balance_after, "
                + "c.username, e.at FROM entries e JOIN accounts a ON a.id = e.account_id "
                + "JOIN accounts c ON c.id = e.counterparty_id "
                + "WHERE e.account_id = ? AND e.currency = ? AND e.at >= ? AND e.at < ? "
                + "ORDER BY e.at, e.id",
            (caller_.account_id, currency, start, end),
        ).fetchall();
    }
    opening: int = opening_row[0];
    credits = 0;
    debits = 0;
    for r in rows {
        n: int = r[3];
        if n > 0 {
            credits += n;
        } else {
            debits += n;
        }
    }
    return reply(
        200,
        {
            "month": month,
            "currency": currency,
            "opening": opening,
            "closing": opening + credits + debits,
            "credits": credits,
            "debits": debits,
            "entries": [entry_view(r) for r in rows],
        },
    );
}

impl do_reverse(asked: Request, id: str) -> Response {
    need_admin(asked);
    body = read_body(asked);
    key = need_key(body);
    shape = json.dumps(["reverse", id]);
    with guard {
        c = db();
        begin_write(c);
        try {
            prior = remembered("admin", key, shape);
            if prior is not None {
                c.execute("ROLLBACK");
                seen: Answer = prior;
                return reply(seen.status, seen.data);
            }
            orig: any = load_transfer(c, id);
            if orig is None {
                raise ApiError(status=404, code="not_found");
            }
            if orig[9] is not None {
                raise ApiError(status=400, code="cannot_reverse_a_reversal");
            }
            if orig[5] == "reversed" {
                raise ApiError(status=409, code="already_reversed");
            }
            if orig[5] != "done" {
                raise ApiError(status=409, code="not_done");
            }
            legs: list[any] = c.execute(
                "SELECT account_id, currency, amount, counterparty_id FROM entries "
                    + "WHERE transfer_id = ? ORDER BY id DESC",
                (id,),
            ).fetchall();
            tid = new_tid();
            when = now_iso();
            c.execute(
                "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, "
                    + "reverses, quote_id, to_currency, receive, rate) "
                    + "VALUES (?, ?, ?, ?, ?, 'done', ?, ?, ?, ?, ?, ?)",
                (
                    tid,
                    orig[8],
                    orig[7],
                    orig[3],
                    orig[4],
                    when,
                    id,
                    orig[10],
                    orig[11],
                    orig[12],
                    orig[13]
                ),
            );
            for leg in legs {
                apply_leg(c, tid, leg[0], str(leg[1]), -leg[2], leg[3], when);
            }
            c.execute("UPDATE transfers SET status = 'reversed' WHERE id = ?", (id,));
            data: dict[str, any] = {
                "transfer": transfer_view(load_transfer(c, id)),
                "reversal": transfer_view(load_transfer(c, tid)),
            };
            c.execute(
                "INSERT INTO request_keys (owner, key, shape, answer) VALUES (?, ?, ?, ?)",
                ("admin", key, shape, json.dumps(data)),
            );
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(201, data);
}

impl run_reconciliation -> dict[str, any] {
    problems: list[dict[str, any]] = [];
    drift = zero_balances();
    with guard {
        c = db();
        c.execute("BEGIN");
        try {
            at = now_iso();
            n_accounts: int = c.execute("SELECT COUNT(*) FROM accounts").fetchone()[0];
            n_transfers: int = c.execute("SELECT COUNT(*) FROM transfers").fetchone()[0];
            names: dict[int, str] = {};
            for r in c.execute("SELECT id, username FROM accounts").fetchall() {
                names[r[0]] = str(r[1]);
            }
            held: dict[str, int] = {};
            for r in c.execute("SELECT account_id, currency, balance FROM balances").fetchall() {
                held[str(r[0]) + "|" + str(r[1])] = r[2];
                cur = str(r[1]);
                drift[cur] = drift.get(cur, 0) + r[2];
            }
            summed: dict[str, int] = {};
            for r in c.execute(
                "SELECT account_id, currency, SUM(amount) FROM entries GROUP BY account_id, currency"
            ).fetchall() {
                summed[str(r[0]) + "|" + str(r[1])] = r[2];
            }
            for k in sorted(set(list(held.keys()) + list(summed.keys()))) {
                b = held.get(k, 0);
                s = summed.get(k, 0);
                if b != s {
                    parts = k.split("|");
                    problems.append(
                        {
                            "kind": "account",
                            "account": names.get(int(parts[0]), parts[0]),
                            "currency": parts[1],
                            "balance": b,
                            "entries": s,
                        }
                    );
                }
            }
            for r in c.execute(
                "SELECT transfer_id, currency, SUM(amount) FROM entries "
                    + "GROUP BY transfer_id, currency HAVING SUM(amount) != 0"
            ).fetchall() {
                problems.append(
                    {"kind": "transfer", "transfer": r[0], "currency": r[1], "sum": r[2]}
                );
            }
            for r in c.execute(
                "SELECT t.id, t.status, COUNT(e.id) FROM transfers t LEFT JOIN entries e "
                    + "ON e.transfer_id = t.id GROUP BY t.id "
                    + "HAVING (t.status IN ('done', 'reversed') AND COUNT(e.id) < 2) "
                    + "OR (t.status NOT IN ('done', 'reversed') AND COUNT(e.id) > 0)"
            ).fetchall() {
                problems.append(
                    {"kind": "transfer", "transfer": r[0], "status": r[1], "entries": r[2]}
                );
            }
            for (cur2, v) in drift.items() {
                if v != 0 {
                    problems.append({"kind": "drift", "currency": cur2, "sum": v});
                }
            }
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
        result: dict[str, any] = {
            "at": at,
            "accounts": n_accounts,
            "transfers": n_transfers,
            "drift": drift,
            "problems": problems,
        };
        c.execute(
            "INSERT OR REPLACE INTO meta (k, v) VALUES ('last_reconciliation', ?)",
            (json.dumps(result),),
        );
        c.execute("DELETE FROM quotes WHERE expires_ms < ?", (now_ms() - 86400000,));
    }
    if len(problems) > 0 {
        print("ledger: reconciliation found problems:", json.dumps(problems[:10]));
    }
    return result;
}

impl do_recon_run(asked: Request) -> Response {
    need_admin(asked);
    return reply(200, run_reconciliation());
}

impl do_recon_get(asked: Request) -> Response {
    need_admin(asked);
    with guard {
        row: any = db().execute(
            "SELECT v FROM meta WHERE k = 'last_reconciliation'"
        ).fetchone();
    }
    if row is not None {
        saved: dict[str, any] = json.loads(row[0]);
        return reply(200, saved);
    }
    return reply(200, run_reconciliation());
}

impl reconcile_tick {
    try {
        run_reconciliation();
    } except Exception as e {
        print("ledger: scheduled reconciliation failed:", type(e).__name__, str(e));
    }
}

impl do_fraud_get(asked: Request) -> Response {
    need_admin(asked);
    with guard {
        rules = fraud_rules(db());
    }
    return reply(200, rules);
}

impl do_fraud_put(asked: Request) -> Response {
    need_admin(asked);
    body = read_body(asked);
    wanted: dict[str, any] = {};
    for field in ["velocityPerMinute", "newDeviceLimit"] {
        if field not in body {
            continue;
        }
        value: any = body[field];
        if value is None {
            wanted[field] = None;
            continue;
        }
        if isinstance(value, bool) or not isinstance(value, int) {
            raise ApiError(status=400, code=f"invalid_{field}");
        }
        n: int = value;
        if n < 0 or n > max_amount {
            raise ApiError(status=400, code=f"invalid_{field}");
        }
        wanted[field] = n;
    }
    with guard {
        c = db();
        begin_write(c);
        try {
            rules = fraud_rules(c);
            for (k, v) in wanted.items() {
                rules[k] = v;
            }
            c.execute(
                "INSERT OR REPLACE INTO meta (k, v) VALUES ('fraud', ?)", (json.dumps(rules),)
            );
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(200, rules);
}

impl held_list(sender_id: int) -> list[dict[str, any]] {
    sql = transfer_sql().replace("WHERE t.id = ?", "WHERE t.status = 'held'");
    args: list[int] = [];
    if sender_id > 0 {
        sql = sql + " AND t.from_id = ?";
        args.append(sender_id);
    }
    sql = sql + " ORDER BY t.seq";
    with guard {
        rows: list[any] = db().execute(sql, tuple(args)).fetchall();
    }
    return [transfer_view(r) for r in rows];
}

impl do_held(asked: Request) -> Response {
    need_admin(asked);
    return reply(200, {"transfers": held_list(0)});
}

impl do_my_held(asked: Request) -> Response {
    caller_ = need_caller(asked);
    if caller_.admin {
        return reply(200, {"transfers": []});
    }
    return reply(200, {"transfers": held_list(caller_.account_id)});
}

impl do_approve(asked: Request, id: str) -> Response {
    need_admin(asked);
    with guard {
        c = db();
        begin_write(c);
        try {
            t: any = load_transfer(c, id);
            if t is None {
                raise ApiError(status=404, code="not_found");
            }
            if t[5] != "held" {
                raise ApiError(status=409, code="not_held");
            }
            from_id: int = t[7];
            to_id: int = t[8];
            amount: int = t[3];
            currency: str = t[4];
            when = now_iso();
            status = "done";
            c.execute("SAVEPOINT approve");
            try {
                if t[11] is not None {
                    fx: any = c.execute("SELECT id FROM accounts WHERE username = 'fx'").fetchone();
                    fx_id: int = fx[0];
                    to_cur: str = t[11];
                    receive: int = t[12];
                    apply_leg(c, id, from_id, currency, -amount, fx_id, when);
                    apply_leg(c, id, fx_id, currency, amount, from_id, when);
                    apply_leg(c, id, fx_id, to_cur, -receive, to_id, when);
                    apply_leg(c, id, to_id, to_cur, receive, fx_id, when);
                } else {
                    apply_leg(c, id, from_id, currency, -amount, to_id, when);
                    apply_leg(c, id, to_id, currency, amount, from_id, when);
                }
                c.execute("RELEASE approve");
            } except ApiError as e {
                if e.status != 422 {
                    raise e;
                }
                c.execute("ROLLBACK TO approve");
                c.execute("RELEASE approve");
                status = "failed";
            }
            c.execute("UPDATE transfers SET status = ? WHERE id = ?", (status, id));
            if status == "done" {
                dev: any = c.execute("SELECT device FROM transfers WHERE id = ?", (id,)).fetchone();
                if dev is not None and dev[0] is not None {
                    know_device(c, from_id, str(dev[0]));
                }
            }
            data = transfer_view(load_transfer(c, id));
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(200, data);
}

impl do_reject(asked: Request, id: str) -> Response {
    need_admin(asked);
    with guard {
        c = db();
        begin_write(c);
        try {
            t: any = load_transfer(c, id);
            if t is None {
                raise ApiError(status=404, code="not_found");
            }
            if t[5] != "held" {
                raise ApiError(status=409, code="not_held");
            }
            c.execute("UPDATE transfers SET status = 'rejected' WHERE id = ?", (id,));
            data = transfer_view(load_transfer(c, id));
            c.execute("COMMIT");
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
    return reply(200, data);
}
