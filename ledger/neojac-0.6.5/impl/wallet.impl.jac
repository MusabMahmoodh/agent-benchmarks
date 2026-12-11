impl api_call(method: str, path: str, token: str, body: dict[str, any] | None) -> Reply {
    headers: dict[str, str] = {"Content-Type": "application/json"};
    if token != "" {
        headers["Authorization"] = "Bearer " + token;
    }
    if method == "POST" and path == "/api/transfers" {
        headers["X-Device-Id"] = device_id();
    }
    options: dict[str, any] = {"method": method, "headers": headers, "cache": "no-store"};
    if body is not None {
        options["body"] = JSON.stringify(body);
    }
    try {
        r: any = await fetch(path, options);
        status: int = r.status;
        text: str = await r.text();
        data: dict[str, any] = {};
        try {
            data = JSON.parse(text);
        } except Exception {
            data = {};
        }
        return Reply(status=status, body=data);
    } except Exception {
        return Reply(status=0, body={});
    }
}

impl device_id -> str {
    saved: any = localStorage.getItem("ledger_device");
    if saved {
        return str(saved);
    }
    made = "web-" + str(Math.floor(Math.random() * 1000000000000)) + "-"
        + str(Math.floor(Math.random() * 1000000000000));
    localStorage.setItem("ledger_device", made);
    return made;
}

impl to_cents(text: str) -> int {
    t = text.strip();
    if t.startswith("$") {
        t = t[1:];
    }
    t = t.replace(",", "");
    parts = t.split(".");
    if len(parts) > 2 or len(parts[0]) == 0 or len(parts[0]) > 10 or not parts[0].isdigit() {
        return -1;
    }
    cents = int(parts[0]) * 100;
    if len(parts) == 2 {
        frac = parts[1];
        if len(frac) == 0 or len(frac) > 2 or not frac.isdigit() {
            return -1;
        }
        if len(frac) == 1 {
            frac = frac + "0";
        }
        cents = cents + int(frac);
    }
    return cents;
}

impl dollars(cents: int) -> str {
    sign = "-" if cents < 0 else "";
    n = abs(cents);
    whole = str(n // 100);
    rest = str(n % 100);
    if len(rest) == 1 {
        rest = "0" + rest;
    }
    return sign + whole + "." + rest;
}

impl new_key -> str {
    a = str(Math.floor(Math.random() * 1000000000000));
    b = str(Math.floor(Math.random() * 1000000000000));
    return "ui-" + a + "-" + b;
}

impl digits_of(currency: str) -> int {
    if currency == "JPY" {
        return 0;
    }
    return 2;
}

impl to_minor(text: str, digits: int) -> int {
    t = text.strip();
    for sym in ["$", "€", "£", "¥"] {
        if t.startswith(sym) {
            t = t[1:];
        }
    }
    t = t.replace(",", "");
    parts = t.split(".");
    if len(parts) > 2 or len(parts[0]) == 0 or len(parts[0]) > 13 or not parts[0].isdigit() {
        return -1;
    }
    scale = 1;
    for i in range(digits) {
        scale = scale * 10;
    }
    n = int(parts[0]) * scale;
    if len(parts) == 2 {
        frac = parts[1];
        if len(frac) == 0 or len(frac) > digits or not frac.isdigit() {
            return -1;
        }
        while len(frac) < digits {
            frac = frac + "0";
        }
        n = n + int(frac);
    }
    return n;
}

impl fmt_minor(n: int, digits: int) -> str {
    if digits == 0 {
        return str(n);
    }
    sign = "-" if n < 0 else "";
    a = abs(n);
    scale = 1;
    for i in range(digits) {
        scale = scale * 10;
    }
    whole = str(a // scale);
    rest = str(a % scale);
    while len(rest) < digits {
        rest = "0" + rest;
    }
    return sign + whole + "." + rest;
}
