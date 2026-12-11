impl reply(status: int, payload: any, cookie: str = "") -> Response {
    headers: dict[str, str] = {"Cache-Control": "no-store"};
    if cookie != "" {
        headers["Set-Cookie"] = cookie;
    }
    return Response(
        status=status, ctype="application/json", headers=headers, body=json.dumps(payload).encode()
    );
}

impl fail(status: int, msg: str) -> Response {
    return reply(status, {"ok": False, "error": msg});
}

impl hash_password(password: str, salt: str, rounds: int) -> str {
    return hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), rounds).hex();
}

impl token_digest(token: str) -> str {
    return hashlib.sha256(token.encode()).hexdigest();
}

impl read_body(asked: Request) -> dict[str, any] | None {
    try {
        data: any = json.loads(asked.body.decode());
        if isinstance(data, dict) {
            return data;
        }
    } except Exception {
        return None;
    }
    return None;
}

impl find_account(username: str) -> Account | None {
    key = username.lower();
    for a in [root.shared --> [?:Account]] {
        if a.key == key {
            return a;
        }
    }
    return None;
}

impl session_token(asked: Request) -> str {
    raw = asked.headers.get("cookie", "");
    for part in raw.split(";") {
        piece = part.strip();
        if piece.startswith(COOKIE + "=") {
            return piece[len(COOKIE) + 1:];
        }
    }
    return "";
}

impl current_account(asked: Request) -> Account | None {
    token = session_token(asked);
    if token == "" {
        return None;
    }
    digest = token_digest(token);
    for s in [root.shared --> [?:Session]] {
        if hmac.compare_digest(s.token_hash, digest) {
            return find_account(s.username);
        }
    }
    return None;
}

impl open_session(account: Account) -> str {
    token = os.urandom(32).hex();
    root.shared ++> Session(
        token_hash=token_digest(token), username=account.username, created=time.time()
    );
    return f"{COOKIE}={token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000";
}

impl best_of(account: Account) -> int | None {
    if account.best < 0 {
        return None;
    }
    return account.best;
}

impl account_view(account: Account) -> dict[str, any] {
    shown = "none" if account.best < 0 else str(account.best);
    return {"ok": True, "username": account.username, "best": best_of(account), "best_text": shown};
}

impl credentials(asked: Request) -> tuple[str, str] | None {
    data = read_body(asked);
    if data is None {
        return None;
    }
    u: any = data.get("username");
    p: any = data.get("password");
    if not isinstance(u, str) or not isinstance(p, str) {
        return None;
    }
    return (u, p);
}

impl healthz -> str {
    return "ok";
}

impl signup(asked: Request) -> Response {
    creds = credentials(asked);
    if creds is None {
        return fail(400, "Send a username and a password.");
    }
    (username, password) = creds;
    if re.fullmatch(r"[A-Za-z0-9_]{3,20}", username) is None {
        return fail(400, "A username is 3 to 20 letters, digits or _.");
    }
    if len(password) < 8 {
        return fail(400, "A password has at least 8 characters.");
    }
    salt = os.urandom(16).hex();
    pwhash = hash_password(password, salt, ROUNDS);
    with guard {
        if find_account(username) is not None {
            return fail(409, "That username is taken.");
        }
        account = Account(
            username=username, key=username.lower(), salt=salt, pwhash=pwhash, rounds=ROUNDS
        );
        root.shared ++> account;
        cookie = open_session(account);
    }
    return reply(200, account_view(account), cookie);
}

impl login(asked: Request) -> Response {
    creds = credentials(asked);
    if creds is None {
        return fail(400, "Send a username and a password.");
    }
    (username, password) = creds;
    account = find_account(username);
    if account is None {
        hash_password(password, "00" * 16, ROUNDS);
        return fail(401, "Wrong username or password.");
    }
    if not hmac.compare_digest(
        hash_password(password, account.salt, account.rounds), account.pwhash
    ) {
        return fail(401, "Wrong username or password.");
    }
    with guard {
        cookie = open_session(account);
    }
    return reply(200, account_view(account), cookie);
}

impl logout(asked: Request) -> Response {
    token = session_token(asked);
    if token != "" {
        digest = token_digest(token);
        with guard {
            for s in [root.shared --> [?:Session]] {
                if s.token_hash == digest {
                    del s;
                }
            }
        }
    }
    return reply(200, {"ok": True}, f"{COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0");
}

impl me(asked: Request) -> Response {
    account = current_account(asked);
    if account is None {
        return reply(200, {"ok": True, "username": "", "best": None, "best_text": "none"});
    }
    return reply(200, account_view(account));
}

impl score(asked: Request) -> Response {
    account = current_account(asked);
    if account is None {
        return fail(401, "Sign in to save a score.");
    }
    data = read_body(asked);
    if data is None or "score" not in data {
        return fail(400, "Send a score.");
    }
    value: any = data["score"];
    if isinstance(value, bool) or not isinstance(value, int) {
        return fail(400, "A score is a whole number.");
    }
    points: int = value;
    if points < 0 {
        return fail(400, "A score is not negative.");
    }
    if points > MAX_SCORE {
        return fail(400, f"A score is at most {MAX_SCORE}.");
    }
    with guard {
        if points > account.best {
            counters = [root.shared --> [?:Counter]];
            if len(counters) == 0 {
                root.shared ++> Counter();
                counters = [root.shared --> [?:Counter]];
            }
            c = counters[0];
            c.seq = c.seq + 1;
            account.best = points;
            account.best_at = time.time();
            account.best_seq = c.seq;
        }
    }
    return reply(200, account_view(account));
}

impl leaderboard -> Response {
    ranked = [a for a in [root.shared --> [?:Account]] if a.best >= 0];
    ranked = sorted(ranked, key=lambda (a: Account) -> tuple[int, int] { (-a.best, a.best_seq) });
    rows = [{"username": a.username, "score": a.best} for a in ranked[:10]];
    return reply(200, {"ok": True, "rows": rows});
}
