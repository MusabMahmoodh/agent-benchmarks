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
    c = sqlite3.connect(path, timeout=30.0, check_same_thread=False, isolation_level=None);
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=FULL");
    c.execute("PRAGMA foreign_keys=ON");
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
    c.execute(
        "CREATE INDEX IF NOT EXISTS entries_by_month ON entries(account_id, currency, at)"
    );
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
    have: list[str] = [str(r[1]) for r in c.execute("PRAGMA table_info(transfers)").fetchall()];
    for col in [
        "reverses TEXT",
        "quote_id TEXT",
        "to_currency TEXT",
        "receive INTEGER",
        "rate TEXT"
    ] {
        name = col.split(" ")[0];
        if name not in have {
            c.execute("ALTER TABLE transfers ADD COLUMN " + col);
        }
    }
    c.execute("BEGIN IMMEDIATE");
    try {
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
    }
    made: sqlite3.Connection = conn;
    return made;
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
    with guard {
        row: any = db().execute(
            "SELECT id, username, system FROM accounts WHERE username = ?", (username,)
        ).fetchone();
    }
    return row;
}

impl remembered(owner: str, key: str, shape: str) -> Answer | None {
    row: any = db().execute(
        "SELECT shape, answer FROM request_keys WHERE owner = ? AND key = ?", (owner, key)
    ).fetchone();
    if row is None {
        return None;
    }
    if row[0] != shape {
        raise ApiError(status=409, code="key_reused");
    }
    data: dict[str, any] = json.loads(row[1]);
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
    with guard {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        try {
            prior = remembered(owner, key, shape);
            if prior is not None {
                c.execute("ROLLBACK");
                found: Answer = prior;
                return found;
            }
            src: any = c.execute(
                "SELECT username, system FROM accounts WHERE id = ?", (from_id,)
            ).fetchone();
            dst: any = c.execute(
                "SELECT username, system FROM accounts WHERE id = ?", (to_id,)
            ).fetchone();
            if src is None or dst is None {
                raise ApiError(status=404, code="unknown_user");
            }
            tid = "tr_" + secrets.token_hex(12);
            when = now_iso() if at is None else str(at);
            c.execute(
                "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at) "
                    + "VALUES (?, ?, ?, ?, ?, 'done', ?)",
                (tid, from_id, to_id, amount, currency, when),
            );
            src_after = apply_leg(c, tid, from_id, currency, -amount, to_id, when);
            dst_after = apply_leg(c, tid, to_id, currency, amount, from_id, when);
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
            c.execute("COMMIT");
            return Answer(status=201, data=data);
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
        }
    }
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
        c.execute("BEGIN IMMEDIATE");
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
        made = exchange_money(caller_, key, xshape, to, amount, currency, quote_id);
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
    done = move_money(
        f"u{caller_.account_id}", key, shape, caller_.account_id, target[0], amount, currency, None
    );
    return reply(done.status, done.data);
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
        c.execute("BEGIN IMMEDIATE");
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
    return fail(404, "not_found");
}

impl answer(asked: Request, rest: str) -> Response {
    try {
        return route(asked, rest);
    } except ApiError as e {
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

impl apply_leg(
    c: sqlite3.Connection,
    tid: str,
    account_id: int,
    currency: str,
    amount: int,
    counterparty_id: int,
    at: str
) -> int {
    acct: any = c.execute("SELECT system FROM accounts WHERE id = ?", (account_id,)).fetchone();
    if acct is None {
        raise ApiError(status=404, code="unknown_user");
    }
    c.execute(
        "INSERT OR IGNORE INTO balances (account_id, currency, system, balance) VALUES (?, ?, ?, 0)",
        (account_id, currency, acct[0]),
    );
    moved = c.execute(
        "UPDATE balances SET balance = balance + ? "
            + "WHERE account_id = ? AND currency = ? AND (system = 1 OR balance + ? >= 0)",
        (amount, account_id, currency, amount),
    );
    if moved.rowcount != 1 {
        raise ApiError(status=422, code="insufficient_funds");
    }
    after: int = c.execute(
        "SELECT balance FROM balances WHERE account_id = ? AND currency = ?",
        (account_id, currency),
    ).fetchone()[0];
    if acct[0] == 0 and after < 0 {
        raise ApiError(status=422, code="insufficient_funds");
    }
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
    caller_: Caller, key: str, shape: str, to: str, amount: int, currency: str, quote_id: str
) -> Answer {
    owner = f"u{caller_.account_id}";
    with guard {
        c = db();
        c.execute("BEGIN IMMEDIATE");
        try {
            prior = remembered(owner, key, shape);
            if prior is not None {
                c.execute("ROLLBACK");
                found: Answer = prior;
                return found;
            }
            q: any = c.execute(
                "SELECT owner_id, from_cur, to_cur, amount, rate, receive, expires_ms, used_by "
                    + "FROM quotes WHERE id = ?",
                (quote_id,),
            ).fetchone();
            if q is None or q[0] != caller_.account_id {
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
            from_id = caller_.account_id;
            to_cur: str = q[2];
            receive: int = q[5];
            rate: str = q[4];
            tid = "tr_" + secrets.token_hex(12);
            when = now_iso();
            c.execute(
                "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, "
                    + "quote_id, to_currency, receive, rate) "
                    + "VALUES (?, ?, ?, ?, ?, 'done', ?, ?, ?, ?, ?)",
                (tid, from_id, to_id, amount, currency, when, quote_id, to_cur, receive, rate),
            );
            src_after = apply_leg(c, tid, from_id, currency, -amount, fx_id, when);
            apply_leg(c, tid, fx_id, currency, amount, from_id, when);
            apply_leg(c, tid, fx_id, to_cur, -receive, to_id, when);
            apply_leg(c, tid, to_id, to_cur, receive, fx_id, when);
            c.execute("UPDATE quotes SET used_by = ? WHERE id = ?", (tid, quote_id));
            data: dict[str, any] = {
                "transfer": {
                    "id": tid,
                    "from": caller_.username,
                    "to": dst[1],
                    "amount": amount,
                    "currency": currency,
                    "status": "done",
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
                "INSERT INTO request_keys (owner, key, shape, answer) VALUES (?, ?, ?, ?)",
                (owner, key, shape, json.dumps(data)),
            );
            c.execute("COMMIT");
            return Answer(status=201, data=data);
        } except Exception as e {
            if c.in_transaction {
                c.execute("ROLLBACK");
            }
            raise e;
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
        c.execute("BEGIN IMMEDIATE");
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
    with guard {
        db().execute(
            "INSERT INTO quotes (id, owner_id, from_cur, to_cur, amount, rate, receive, "
                + "expires_ms, expires_at, used_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)",
            (qid, caller_.account_id, from_cur, to_cur, amount, rate, receive, expires_ms, expires_at),
        );
    }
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
        c.execute("BEGIN IMMEDIATE");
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
            legs: list[any] = c.execute(
                "SELECT account_id, currency, amount, counterparty_id FROM entries "
                    + "WHERE transfer_id = ? ORDER BY id DESC",
                (id,),
            ).fetchall();
            tid = "tr_" + secrets.token_hex(12);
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
                "SELECT t.id, COUNT(e.id) FROM transfers t LEFT JOIN entries e "
                    + "ON e.transfer_id = t.id GROUP BY t.id HAVING COUNT(e.id) < 2"
            ).fetchall() {
                problems.append({"kind": "transfer", "transfer": r[0], "entries": r[1]});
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
        last_recon = result;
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
    if len(last_recon) > 0 {
        return reply(200, last_recon);
    }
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
