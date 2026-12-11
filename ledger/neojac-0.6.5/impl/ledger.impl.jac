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
        "CREATE TABLE IF NOT EXISTS request_keys ("
            + "owner TEXT NOT NULL, key TEXT NOT NULL, shape TEXT NOT NULL, "
            + "answer TEXT NOT NULL, PRIMARY KEY (owner, key))",
    );
    c.execute(
        "INSERT OR IGNORE INTO accounts (username, pw, system, balance, created_at) "
            + "VALUES ('external', NULL, 1, 0, ?)",
        (now_iso(),),
    );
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
    if value != "USD" {
        raise ApiError(status=400, code="invalid_currency");
    }
    return "USD";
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
    with guard {
        row: any = db().execute(
            "SELECT balance FROM accounts WHERE id = ?", (account_id,)
        ).fetchone();
    }
    if row is None {
        return 0;
    }
    return row[0];
}

impl transfer_view(row: any) -> dict[str, any] {
    return {
        "id": row[0],
        "from": row[1],
        "to": row[2],
        "amount": row[3],
        "currency": row[4],
        "status": row[5],
        "createdAt": row[6],
    };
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
    owner: str, key: str, shape: str, from_id: int, to_id: int, amount: int, currency: str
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
                "SELECT username, system, balance FROM accounts WHERE id = ?", (from_id,)
            ).fetchone();
            dst: any = c.execute(
                "SELECT username, system, balance FROM accounts WHERE id = ?", (to_id,)
            ).fetchone();
            if src is None or dst is None {
                raise ApiError(status=404, code="unknown_user");
            }
            taken = c.execute(
                "UPDATE accounts SET balance = balance - ? "
                    + "WHERE id = ? AND (system = 1 OR balance >= ?)",
                (amount, from_id, amount),
            );
            if taken.rowcount != 1 {
                raise ApiError(status=422, code="insufficient_funds");
            }
            c.execute("UPDATE accounts SET balance = balance + ? WHERE id = ?", (amount, to_id));
            src_after: int = c.execute(
                "SELECT balance FROM accounts WHERE id = ?", (from_id,)
            ).fetchone()[0];
            dst_after: int = c.execute(
                "SELECT balance FROM accounts WHERE id = ?", (to_id,)
            ).fetchone()[0];
            if src[1] == 0 and src_after < 0 {
                raise ApiError(status=422, code="insufficient_funds");
            }
            tid = "tr_" + secrets.token_hex(12);
            at = now_iso();
            c.execute(
                "INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at) "
                    + "VALUES (?, ?, ?, ?, ?, 'done', ?)",
                (tid, from_id, to_id, amount, currency, at),
            );
            c.execute(
                "INSERT INTO entries (transfer_id, account_id, amount, currency, balance_after, "
                    + "counterparty_id, at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                (tid, from_id, -amount, currency, src_after, to_id, at),
            );
            c.execute(
                "INSERT INTO entries (transfer_id, account_id, amount, currency, balance_after, "
                    + "counterparty_id, at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                (tid, to_id, amount, currency, dst_after, from_id, at),
            );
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
                    "createdAt": at,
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
            200, {"user": {"id": 0, "username": "admin"}, "balances": {"USD": 0}, "admin": True}
        );
    }
    return reply(
        200,
        {
            "user": user_view(caller_.account_id, caller_.username),
            "balances": {"USD": balance_of(caller_.account_id)},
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
        f"u{caller_.account_id}", key, shape, caller_.account_id, target[0], amount, currency
    );
    return reply(done.status, done.data);
}

impl do_get_transfer(asked: Request, id: str) -> Response {
    caller_ = need_caller(asked);
    with guard {
        row: any = db().execute(
            "SELECT t.id, f.username, d.username, t.amount, t.currency, t.status, t.created_at, "
                + "t.from_id, t.to_id FROM transfers t JOIN accounts f ON f.id = t.from_id "
                + "JOIN accounts d ON d.id = t.to_id WHERE t.id = ?",
            (id,),
        ).fetchone();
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
    shape = json.dumps(["deposit", username, amount, currency]);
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
    done = move_money("admin", key, shape, external[0], target[0], amount, currency);
    return reply(done.status, done.data);
}

impl do_admin_accounts(asked: Request) -> Response {
    need_admin(asked);
    query = read_query(asked);
    limit = page_limit(query, 100, 1000);
    after = page_cursor(query, "after");
    with guard {
        rows: list[any] = db().execute(
            "SELECT id, username, balance FROM accounts WHERE id > ? ORDER BY id LIMIT ?",
            (after if after is not None else 0, limit + 1),
        ).fetchall();
    }
    more = len(rows) > limit;
    rows = rows[:limit];
    next: str | None = None;
    if more and len(rows) > 0 {
        next = str(rows[-1][0]);
    }
    return reply(
        200,
        {"accounts": [{"account": r[1], "balances": {"USD": r[2]}} for r in rows], "next": next},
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
