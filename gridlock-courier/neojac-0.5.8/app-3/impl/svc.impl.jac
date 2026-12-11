impl reply(status: int, data: any) -> Response {
    return Response(
        status=status,
        ctype="application/json",
        headers={"Cache-Control": "no-store"},
        body=json.dumps(data).encode(),
    );
}

impl refuse(status: int, message: str) -> Response {
    return reply(status, {"ok": False, "error": message});
}

impl read_body(asked: Request) -> dict[str, any] | None {
    try {
        data = json.loads(asked.body.decode());
        if isinstance(data, dict) {
            return data;
        }
        return None;
    } except Exception {
        return None;
    }
}

impl valid_name(name: str) -> bool {
    if len(name) < 3 or len(name) > 20 {
        return False;
    }
    for ch in name {
        if not (
            (ch >= "a" and ch <= "z")
            or (ch >= "A" and ch <= "Z")
            or (ch >= "0" and ch <= "9")
            or ch == "_"
        ) {
            return False;
        }
    }
    return True;
}

impl hash_password(password: str, salt: str) -> str {
    return hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), ROUNDS).hex();
}

impl find_account(name: str) -> Account | None {
    for a in [root.shared --> [?:Account]] {
        if a.name == name {
            return a;
        }
    }
    return None;
}

impl caller(asked: Request) -> Account | None {
    token = asked.headers.get("x-session", "");
    if token == "" {
        return None;
    }
    for s in [root.shared --> [?:Session]] {
        if hmac.compare_digest(s.token, token) {
            return find_account(s.name);
        }
    }
    return None;
}

impl open_session(name: str) -> str {
    token = secrets.token_hex(32);
    root.shared ++> Session(token=token, name=name);
    return token;
}

impl next_seq -> int {
    counters = [root.shared --> [?:Counter]];
    c: Counter | None = None;
    if len(counters) == 0 {
        made = Counter();
        root.shared ++> made;
        c = made;
    } else {
        c = counters[0];
    }
    c.seq = c.seq + 1;
    return c.seq;
}

impl me_data(a: Account) -> dict[str, any] {
    return {"ok": True, "username": a.name, "best": a.best if a.best >= 0 else None};
}

impl healthz -> str {
    return "ok";
}

impl signup(asked: Request) -> Response {
    body = read_body(asked);
    if body is None {
        return refuse(400, "The request is not understood.");
    }
    name = body.get("username", "");
    password = body.get("password", "");
    if not isinstance(name, str) or not valid_name(name) {
        return refuse(400, "A username is 3 to 20 letters, digits or _.");
    }
    if not isinstance(password, str) or len(password) < 8 {
        return refuse(400, "A password is at least 8 characters.");
    }
    salt = secrets.token_hex(16);
    digest = hash_password(password, salt);
    with lock {
        if find_account(name) is not None {
            return refuse(409, "That username is taken.");
        }
        root.shared ++> Account(name=name, salt=salt, digest=digest);
        token = open_session(name);
    }
    return reply(200, {"ok": True, "username": name, "token": token, "best": None});
}

impl login(asked: Request) -> Response {
    body = read_body(asked);
    if body is None {
        return refuse(400, "The request is not understood.");
    }
    name = body.get("username", "");
    password = body.get("password", "");
    if not isinstance(name, str) or not isinstance(password, str) {
        return refuse(400, "Wrong username or password.");
    }
    a = find_account(name);
    if a is None {
        return refuse(401, "Wrong username or password.");
    }
    if not hmac.compare_digest(hash_password(password, a.salt), a.digest) {
        return refuse(401, "Wrong username or password.");
    }
    with lock {
        token = open_session(a.name);
    }
    return reply(
        200,
        {"ok": True, "username": a.name, "token": token, "best": a.best if a.best >= 0 else None},
    );
}

impl logout(asked: Request) -> Response {
    token = asked.headers.get("x-session", "");
    with lock {
        for s in [root.shared --> [?:Session]] {
            if token != "" and hmac.compare_digest(s.token, token) {
                root.shared del --> s;
            }
        }
    }
    return reply(200, {"ok": True});
}

impl me(asked: Request) -> Response {
    a = caller(asked);
    if a is None {
        return refuse(401, "Not signed in.");
    }
    return reply(200, me_data(a));
}

impl score(asked: Request) -> Response {
    a = caller(asked);
    if a is None {
        return refuse(401, "Sign in to send a score.");
    }
    body = read_body(asked);
    if body is None or "score" not in body {
        return refuse(400, "No score was sent.");
    }
    value = body["score"];
    points = 0;
    if isinstance(value, bool) {
        return refuse(400, "A score is a whole number.");
    } elif isinstance(value, int) {
        points = value;
    } elif isinstance(value, float) and value.is_integer() {
        points = int(value);
    } else {
        return refuse(400, "A score is a whole number.");
    }
    if points < 0 {
        return refuse(400, "A score is not negative.");
    }
    if points > MAX_SCORE {
        return refuse(400, f"A score is at most {MAX_SCORE}.");
    }
    with lock {
        if points > a.best {
            a.best = points;
            a.best_at = time.time();
            a.best_seq = next_seq();
        }
    }
    return reply(200, me_data(a));
}

impl leaderboard -> Response {
    scored = [a for a in [root.shared --> [?:Account]] if a.best >= 0];
    ranked = sorted(scored, key=lambda (a: Account) -> tuple[int, int] { (-a.best, a.best_seq) });
    rows: list[dict[str, any]] = [];
    for a in ranked[:10] {
        rows.append({"username": a.name, "score": a.best});
    }
    return reply(200, {"ok": True, "rows": rows});
}
