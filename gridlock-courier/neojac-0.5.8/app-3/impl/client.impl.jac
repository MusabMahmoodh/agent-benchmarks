impl get_token -> str {
    t: any = window.localStorage.getItem("gc_token");
    return t if isinstance(t, str) else "";
}

impl set_token(t: str) {
    if t == "" {
        window.localStorage.removeItem("gc_token");
    } else {
        window.localStorage.setItem("gc_token", t);
    }
}

impl call_api(method: str, path: str, payload: any) -> Reply {
    headers: dict[str, str] = {"Content-Type": "application/json"};
    t = get_token();
    if t != "" {
        headers["x-session"] = t;
    }
    opts: dict[str, any] = {"method": method, "headers": headers, "cache": "no-store"};
    if payload is not None {
        opts["body"] = globalThis.JSON.stringify(payload);
        opts["keepalive"] = True;
    }
    w: any = window;
    try {
        resp: any = await w.fetch(path, opts);
        status: int = resp.status;
        data: any = None;
        try {
            data = await resp.json();
        } except Exception {
            data = None;
        }
        return Reply(status=status, data=data);
    } except Exception {
        return Reply(status=0, data=None);
    }
}

impl error_text(r: Reply, fallback: str) -> str {
    if r.data is not None {
        e: any = r.data.error;
        if isinstance(e, str) and e != "" {
            return e;
        }
    }
    return fallback;
}

impl api_signup(name: str, password: str) -> Reply {
    r = await call_api("POST", "/api/signup", {"username": name, "password": password});
    if r.status == 200 {
        set_token(r.data.token);
    }
    return r;
}

impl api_login(name: str, password: str) -> Reply {
    r = await call_api("POST", "/api/login", {"username": name, "password": password});
    if r.status == 200 {
        set_token(r.data.token);
    }
    return r;
}

impl api_logout {
    if get_token() != "" {
        await call_api("POST", "/api/logout", {});
    }
    set_token("");
}

impl api_me -> Reply {
    if get_token() == "" {
        return Reply(status=401, data=None);
    }
    r = await call_api("GET", "/api/me", None);
    if r.status == 401 {
        set_token("");
    }
    return r;
}

impl api_score(n: any) -> int {
    r = await call_api("POST", "/api/score", {"score": n});
    return r.status;
}

impl api_board -> list[Row] {
    r = await call_api("GET", "/api/leaderboard", None);
    rows: list[Row] = [];
    if r.status == 200 and r.data is not None {
        for item in r.data.rows {
            rows.append(Row(username=str(item.username), score=int(item.score)));
        }
    }
    return rows;
}

impl best_text(v: any) -> str {
    if v is None or v is JsNull {
        return "none";
    }
    return str(int(v));
}

impl read_seed -> int {
    q: any = new(URLSearchParams, window.location.search);
    v: any = q.get("seed");
    if isinstance(v, str) {
        try {
            return int(v.strip());
        } except Exception {
            return 1;
        }
    }
    return int(Math.random() * 2000000000.0) + 1;
}
