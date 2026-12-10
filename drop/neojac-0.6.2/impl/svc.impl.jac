impl respond(r: Reply) -> Response {
    return Response(
        status=r.status,
        ctype="application/json",
        headers={"Cache-Control": "no-store"},
        body=r.body.encode(),
    );
}

impl bearer(asked: Request) -> str {
    h = asked.headers.get("authorization", "");
    if len(h) > 7 and h[:7].lower() == "bearer " {
        return h[7:].strip();
    }
    return "";
}

impl parse_body(asked: Request) -> any {
    if len(asked.body) == 0 {
        return None;
    }
    try {
        return json.loads(asked.body.decode());
    } except Exception {
        raise Abort(reply=err(400, "bad_json"));
    }
}

impl route(method: str, path: str, asked: Request) -> Reply {
    parts = [p for p in path.split("/") if p != ""];
    n = len(parts);
    if n == 1 and parts[0] == "signup" and method == "POST" {
        return signup(parse_body(asked));
    }
    if n == 1 and parts[0] == "login" and method == "POST" {
        return login(parse_body(asked));
    }
    token = bearer(asked);
    user = authenticate(token);
    if user is None {
        return err(401, "unauthorized");
    }
    if n == 1 and parts[0] == "logout" and method == "POST" {
        if user.admin {
            return Reply(204, "");
        }
        return logout(token);
    }
    if n == 1 and parts[0] == "me" and method == "GET" {
        return ok(200, {"user": {"id": user.id, "username": user.username}, "admin": user.admin});
    }
    if n == 2 and parts[0] == "admin" and method == "POST" {
        if parts[1] != "buyers" and parts[1] != "venues" and parts[1] != "events" {
            return err(404, "not_found");
        }
        if not user.admin {
            return err(403, "forbidden");
        }
        if parts[1] == "buyers" {
            return create_buyers(parse_body(asked));
        }
        if parts[1] == "venues" {
            return create_venue(parse_body(asked));
        }
        return create_event(parse_body(asked));
    }
    if n == 1 and parts[0] == "events" and method == "GET" {
        return list_events();
    }
    if n == 2 and parts[0] == "events" and method == "GET" {
        return event_detail(parts[1]);
    }
    if n == 3 and parts[0] == "events" and parts[2] == "seats" and method == "GET" {
        return event_seats(user, parts[1]);
    }
    if n == 3 and parts[0] == "events" and parts[2] == "holds" and method == "POST" {
        return create_hold(user, parts[1], parse_body(asked));
    }
    if n == 2 and parts[0] == "holds" and method == "GET" {
        return get_hold(user, parts[1]);
    }
    if n == 2 and parts[0] == "holds" and method == "DELETE" {
        return release_hold(user, parts[1]);
    }
    if n == 3 and parts[0] == "holds" and parts[2] == "checkout" and method == "POST" {
        return checkout(user, parts[1]);
    }
    if n == 2 and parts[0] == "me" and parts[1] == "orders" and method == "GET" {
        return my_orders(user);
    }
    return err(404, "not_found");
}

impl handle(method: str, path: str, asked: Request) -> Response {
    try {
        return respond(route(method, path, asked));
    } except Abort as a {
        return respond(a.reply);
    } except Exception as ex {
        log(method + " /api/" + path + " failed: " + str(ex));
        return respond(err(503, "busy"));
    }
}

impl keep_sweeping {
    ensure_sweeper();
}

impl healthz(asked: Request) -> Response {
    return respond(Reply(200, "{\"ok\": true}"));
}

impl api_get(asked: Request, rest: str) -> Response {
    return handle("GET", rest, asked);
}

impl api_post(asked: Request, rest: str) -> Response {
    return handle("POST", rest, asked);
}

impl api_delete(asked: Request, rest: str) -> Response {
    return handle("DELETE", rest, asked);
}

impl api_put(asked: Request, rest: str) -> Response {
    return handle("PUT", rest, asked);
}

impl api_patch(asked: Request, rest: str) -> Response {
    return handle("PATCH", rest, asked);
}
