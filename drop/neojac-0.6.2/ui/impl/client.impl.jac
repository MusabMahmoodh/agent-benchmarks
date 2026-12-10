impl saved_user -> str {
    name: any = __getLocalStorage("drop_user");
    token: any = __getLocalStorage("drop_token");
    if isinstance(name, str) and isinstance(token, str) and token != "" {
        return name;
    }
    return "";
}

impl saved_token -> str {
    token: any = __getLocalStorage("drop_token");
    if isinstance(token, str) {
        return token;
    }
    return "";
}

impl save_session(token: str, username: str) {
    __setLocalStorage("drop_token", token);
    __setLocalStorage("drop_user", username);
}

impl clear_session {
    __removeLocalStorage("drop_token");
    __removeLocalStorage("drop_user");
}

impl money(cents: int) -> str {
    return f"${cents / 100:.2f}";
}

impl explain(r: ApiResult) -> str {
    messages: dict[str, str] = {
        "invalid_username": "A username is 3 to 32 characters: lowercase letters, digits and "
            "underscores.",
        "invalid_password": "A password needs at least 8 characters.",
        "username_taken": "That username is taken.",
        "invalid_credentials": "Wrong username or password.",
        "unavailable": "Those were just taken by another buyer. Pick again.",
        "invalid_seat_count": "Pick between 1 and 8 seats.",
        "invalid_quantity": "Pick between 1 and 8 tickets.",
        "sold_out": "This event is sold out.",
        "limit_exceeded": "That is more tickets than one buyer may have for this event.",
        "not_admitted": "It is not your turn yet: wait in the waiting room.",
        "payment_declined": "The payment was declined. You can try again until the hold expires.",
        "payment_unavailable": "The payment provider did not answer. Try again in a moment.",
        "hold_expired": "The hold expired, and its seats were released.",
        "above_cap": "That price is above the resale price cap for this event.",
        "already_listed": "This ticket is already listed for resale.",
        "sold": "That ticket was just bought by someone else, or is no longer for sale.",
        "own_listing": "That is your own ticket.",
        "invalid_price": "Type a price of at least $0.01.",
        "payment_in_progress": "A buyer is paying for it right now. Try again in a moment.",
        "ticket_not_found": "That ticket is not yours any more.",
        "busy": "The server is busy. Try again in a moment.",
        "unauthorized": "Your session ended. Log in again.",
    };
    code: any = r.data["error"];
    if isinstance(code, str) and code in messages {
        return messages[code];
    }
    if isinstance(code, str) and code != "" {
        return "Request failed: " + code;
    }
    return "Request failed (" + str(r.status) + ").";
}

impl call_api(method: str, path: str, body: any = None) -> ApiResult {
    headers: dict[str, str] = {"Content-Type": "application/json"};
    token = saved_token();
    if token != "" {
        headers["Authorization"] = "Bearer " + token;
    }
    opts: dict[str, any] = {"method": method, "headers": headers, "cache": "no-store"};
    if body is not None {
        opts["body"] = globalThis.JSON.stringify(body);
    }
    try {
        resp: any = await fetch(path, opts);
        text: str = await resp.text();
        data: any = globalThis.JSON.parse(text if text != "" else "{}");
        status: int = resp.status;
        return ApiResult(status, data);
    } except Exception {
        return ApiResult(0, globalThis.JSON.parse("{\"error\": \"busy\"}"));
    }
}
