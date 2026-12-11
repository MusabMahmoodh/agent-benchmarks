impl reply(status: int, data: dict[str, any]) -> Response {
    return Response(
        status=status,
        ctype="application/json",
        headers={"Cache-Control": "no-store"},
        body=json.dumps(data).encode(),
    );
}

impl self_address -> str {
    listen = os.environ.get("JAC_WEB_LISTEN", "127.0.0.1:8000");
    (host, colon, port) = listen.rpartition(":");
    if host == "" or host == "0.0.0.0" or host == "[::]" {
        host = "127.0.0.1";
    }
    return f"http://{host}:{port}";
}

impl caller_name(authorization: str) -> str {
    if authorization in names {
        return names[authorization];
    }
    req = urllib.request.Request(
        self_address() + "/__jac/auth/me", headers={"Authorization": authorization}
    );
    try {
        with urllib.request.urlopen(req, timeout=10) as resp {
            got = json.loads(resp.read().decode());
            user = str(got["data"]["user"]);
            if user != "" {
                names[authorization] = user;
            }
            return user;
        }
    } except Exception as e {
        print("could not tell who is calling:", e);
        return "";
    }
}

impl counter -> Counter {
    found = [root.shared --> [?:Counter]];
    if found {
        return found[0];
    }
    c = Counter();
    root.shared ++> c;
    return c;
}

impl ranked -> list[Entry] {
    entries = [root.shared --> [?:Entry]];
    return sorted(entries, key=lambda (e: Entry) -> tuple[int, int] { (-e.best, e.seq) });
}

impl post_score(asked: Request) -> Response {
    given: any = None;
    try {
        given = json.loads(asked.body.decode());
    } except Exception {
        return reply(400, {"ok": False, "kind": "rejected", "detail": "the request is not JSON"});
    }
    if not isinstance(given, dict) or "score" not in given {
        return reply(
            400, {"ok": False, "kind": "rejected", "detail": "send {\"score\": <whole number>}"}
        );
    }
    value = given["score"];
    if isinstance(value, bool) or not isinstance(value, int) {
        return reply(400, {"ok": False, "kind": "rejected", "detail": "a score is a whole number"});
    }
    score = int(value);
    if score < 0 {
        return reply(400, {"ok": False, "kind": "rejected", "detail": "a score is not negative"});
    }
    if score > MAX_SCORE {
        return reply(
            400, {"ok": False, "kind": "rejected", "detail": f"a score is at most {MAX_SCORE}"}
        );
    }
    who = caller_name(asked.headers.get("authorization", ""));
    if who == "" {
        return reply(
            401, {"ok": False, "kind": "rejected", "detail": "This needs a signed-in caller."}
        );
    }
    with scoring {
        mine = [root --> [?:Mine]];
        me: Mine | None = mine[0] if mine else None;
        if me is None {
            me = Mine(username=who);
            root ++> me;
        }
        rec: Entry | None = None;
        for e in [root.shared --> [?:Entry]] {
            if e.username == who {
                rec = e;
            }
        }
        if rec is None {
            rec = Entry(username=who, best=-1);
            root.shared ++> rec;
        }
        improved = score > rec.best;
        if improved {
            c = counter();
            rec.best = score;
            rec.seq = c.next;
            c.next = c.next + 1;
        }
        if score > me.best {
            me.best = score;
        }
        best = rec.best;
    }
    return reply(200, {"ok": True, "data": {"best": best, "improved": improved}});
}

impl my_best -> int {
    mine = [root --> [?:Mine]];
    if mine {
        return mine[0].best;
    }
    return -1;
}

impl leaderboard -> list[Row] {
    return [Row(username=e.username, score=e.best) for e in ranked()[:10] if e.best >= 0];
}

impl healthz -> str {
    return "ok";
}
