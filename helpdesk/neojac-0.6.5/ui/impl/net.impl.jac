impl saved_token -> str {
    held: any = window.localStorage.getItem("helpdesk_token");
    return held if isinstance(held, str) else "";
}

impl keep_token(token: str) {
    window.localStorage.setItem("helpdesk_token", token);
}

impl drop_token {
    window.localStorage.removeItem("helpdesk_token");
}

impl text_of(value: any) -> str {
    return value if isinstance(value, str) else "";
}

impl when(stamp: any) -> str {
    if not isinstance(stamp, str) or stamp == "" {
        return "";
    }
    made: any = new(Date, stamp);
    shown: str = made.toLocaleString();
    return shown;
}

impl call(method: str, path: str, body: dict[str, any] | None = None) -> Result {
    headers: dict[str, str] = {"Accept": "application/json"};
    token = saved_token();
    if token != "" {
        headers["Authorization"] = "Bearer " + token;
    }
    options: dict[str, any] = {"method": method, "cache": "no-store"};
    if body is not None {
        headers["Content-Type"] = "application/json";
        options["body"] = JSON.stringify(body);
    }
    options["headers"] = headers;
    try {
        reply: any = await fetch(path, options);
        status: int = reply.status;
        text: str = await reply.text();
        data: dict[str, any] = {};
        if text != "" {
            try {
                taken: dict[str, any] = JSON.parse(text);
                data = taken;
            } except Exception {
                data = {};
            }
        }
        if status >= 200 and status < 300 {
            return Result(ok=True, status=status, data=data, text=text, error="");
        }
        reason = text_of(data.get("error"));
        return Result(
            ok=False,
            status=status,
            data=data,
            text=text,
            error=reason if reason != "" else f"The server answered {status}.",
        );
    } except Exception {
        return Result(
            ok=False, status=0, data={}, text="", error="The server could not be reached."
        );
    }
}

impl whoami -> dict[str, any] {
    if saved_token() == "" {
        return {};
    }
    r = await call("GET", "/api/me");
    if r.ok {
        user: any = r.data.get("user");
        if isinstance(user, dict) {
            found: dict[str, any] = user;
            return found;
        }
    }
    if r.status == 401 {
        drop_token();
    }
    return {};
}
