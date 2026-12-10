impl small_pages {
    if os.environ.get("CANVAS_SMALL_PAGES", "") != "" {
        return;
    }
    if prctl(41, 1, 0, 0, 0) != 0 {
        return;
    }
    env: dict[str, str] = {};
    for (k, v) in os.environ.items() {
        env[k] = v;
    }
    env["CANVAS_SMALL_PAGES"] = "1";
    try {
        os.execve(os.readlink("/proc/self/exe"), sys.argv, env);
    } except OSError {
        return;
    }
}

impl on_stop(sig: int, frame: any) {
    stopping = True;
}

impl sha(text: str) -> str {
    return hashlib.sha256(text.encode("utf-8")).hexdigest();
}

impl send(c: Conn, status: int, body: bytes, ctype: str, extra: str = "") {
    head = "HTTP/1.1 " + str(status) + " " + reasons.get(status, "OK") + "\r\n";
    if status != 204 {
        head += "Content-Type: " + ctype + "\r\nContent-Length: " + str(len(body)) + "\r\n";
    }
    if c.close_after {
        head += "Connection: close\r\n";
    }
    head += extra + "\r\n";
    r = c.req;
    if status == 204 or (r is not None and r.method == "HEAD") {
        push(c, head.encode("latin-1"));
    } else {
        push(c, head.encode("latin-1") + body);
    }
}

impl send_json(c: Conn, status: int, text: str) {
    send(c, status, text.encode("utf-8"), "application/json", "Cache-Control: no-store\r\n");
}

impl fail(c: Conn, status: int, message: str) {
    send_json(c, status, '{"error":' + json.dumps(message) + "}");
}

impl close_conn(c: Conn) {
    if c.closed {
        return;
    }
    c.closed = True;
    try {
        ep.unregister(c.fd);
    } except Exception {}
    try {
        c.sock.close();
    } except Exception {}
    if conns.get(c.fd) is c {
        del conns[c.fd];
    }
    b = c.board;
    if b is not None {
        if c in b.subs {
            b.subs.remove(c);
        }
        c.board = None;
    }
    c.out = [];
    c.inbuf = bytearray();
}

impl flush_out(c: Conn) {
    c.dirty = False;
    if c.closed {
        return;
    }
    pending = False;
    if c.out {
        buf = c.out[0] if len(c.out) == 1 else b"".join(c.out);
        sent = 0;
        try {
            sent = c.sock.send(buf);
        } except BlockingIOError {
            sent = 0;
        } except OSError {
            close_conn(c);
            return;
        }
        c.sent = now;
        if sent < len(buf) {
            rest = buf[sent:];
            if c.board is not None and len(rest) > 32 * 1024 * 1024 {
                close_conn(c);
                return;
            }
            c.out = [rest];
            pending = True;
        } else {
            c.out = [];
        }
    }
    if pending and not c.wr {
        ep.modify(c.fd, select.EPOLLIN | select.EPOLLOUT);
        c.wr = True;
    } elif not pending and c.wr {
        ep.modify(c.fd, select.EPOLLIN);
        c.wr = False;
    }
    if not pending and c.close_after and c.drain <= 0 {
        close_conn(c);
    }
}

impl accept_all(srv: socket.socket) {
    while True {
        try {
            (sock, addr) = srv.accept();
        } except BlockingIOError {
            return;
        } except OSError {
            return;
        }
        sock.setblocking(False);
        try {
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
        } except OSError {}
        c = Conn(sock=sock, fd=sock.fileno(), seen=now, sent=now);
        conns[c.fd] = c;
        ep.register(c.fd, select.EPOLLIN);
    }
}

impl on_read(c: Conn) {
    data = b"";
    try {
        data = c.sock.recv(262144);
    } except BlockingIOError {
        return;
    } except OSError {
        close_conn(c);
        return;
    }
    if len(data) == 0 {
        close_conn(c);
        return;
    }
    c.seen = now;
    if c.drain > 0 {
        c.drain -= len(data);
        if c.drain <= 0 and not c.out {
            close_conn(c);
        }
        return;
    }
    if c.board is not None or (c.close_after and c.need == 0) {
        return;
    }
    c.inbuf.extend(data);
    process(c);
}

impl reject(c: Conn, status: int, message: str) {
    c.close_after = True;
    fail(c, status, message);
}

impl read_head(c: Conn, end: int) -> bool {
    lines = bytes(c.inbuf[:end]).decode("latin-1").split("\r\n");
    first = lines[0].split(" ");
    if len(first) != 3 or not first[2].startswith("HTTP/1.") {
        reject(c, 400, "not an HTTP request");
        return False;
    }
    headers: dict[str, str] = {};
    for line in lines[1:] {
        at = line.find(":");
        if at > 0 {
            headers[line[:at].strip().lower()] = line[at + 1:].strip();
        }
    }
    target = first[1];
    query = "";
    mark = target.find("?");
    if mark >= 0 {
        query = target[mark + 1:];
        target = target[:mark];
    }
    c.req = Req(method=first[0].upper(), path=target, query=query, headers=headers);
    if "chunked" in headers.get("transfer-encoding", "").lower() {
        reject(c, 411, "send a Content-Length");
        return False;
    }
    size = 0;
    given = headers.get("content-length", "0");
    if not given.isdigit() {
        reject(c, 400, "bad Content-Length");
        return False;
    }
    size = int(given);
    if size > max_body {
        if size <= 64 * 1024 * 1024 {
            c.drain = end + 4 + size - len(c.inbuf);
        }
        reject(c, 413, "the request is too large");
        return False;
    }
    if first[2] == "HTTP/1.0" or headers.get("connection", "").lower() == "close" {
        c.close_after = True;
    }
    c.head = end + 4;
    c.need = end + 4 + size;
    if headers.get("expect", "").lower() == "100-continue" and len(c.inbuf) < c.need {
        push(c, b"HTTP/1.1 100 Continue\r\n\r\n");
    }
    return True;
}

impl process(c: Conn) {
    while not c.closed and c.board is None {
        if c.need == 0 {
            if c.close_after {
                return;
            }
            end = c.inbuf.find(b"\r\n\r\n");
            if end < 0 {
                if len(c.inbuf) > 65536 {
                    reject(c, 431, "the request's head is too large");
                }
                return;
            }
            if not read_head(c, end) {
                return;
            }
        }
        if len(c.inbuf) < c.need {
            return;
        }
        r = c.req;
        if r is None {
            return;
        }
        r.body = bytes(c.inbuf[c.head:c.need]);
        c.inbuf = c.inbuf[c.need:];
        c.need = 0;
        try {
            route(c, r);
        } except Bad as e {
            fail(c, 400, str(e));
        } except Exception as e {
            print("error in", r.method, r.path, type(e).__name__, str(e), flush=True);
            fail(c, 500, "internal error");
        }
    }
}

impl bearer(r: Req, cookie: bool = False) -> User | None {
    tok = "";
    h = r.headers.get("authorization", "");
    if h[:7].lower() == "bearer " {
        tok = h[7:].strip();
    } elif cookie {
        for part in r.headers.get("cookie", "").split(";") {
            kv = part.strip();
            if kv.startswith("canvas_token=") {
                tok = kv[13:];
            }
        }
    }
    if tok == "" {
        return None;
    }
    if admin_token != "" and hmac.compare_digest(tok, admin_token) {
        return admin;
    }
    u = quick.get(tok);
    if u is not None {
        return u;
    }
    u = tokens.get(sha(tok));
    if u is not None {
        if len(quick) > 200000 {
            quick.clear();
        }
        quick[tok] = u;
    }
    return u;
}

impl body_of(r: Req) -> dict[str, any] {
    v: any = None;
    try {
        v = json.loads(r.body.decode("utf-8"), parse_int=float);
    } except Exception {
        raise Bad("the body is not JSON");
    }
    if isinstance(v, dict) {
        return v;
    }
    raise Bad("the body must be a JSON object");
}

impl user_json(u: User) -> str {
    return '{"id":' + json.dumps(u.id) + ',"username":' + json.dumps(u.name) + "}";
}

impl new_session(u: User) -> str {
    tok = secrets.token_hex(32);
    h = sha(tok);
    tokens[h] = u;
    add_token(h, u.id);
    return tok;
}

impl keep_user(u: User) {
    users_by_name[u.name] = u;
    users_by_id[u.id] = u;
}

impl signup(c: Conn, r: Req) {
    d = body_of(r);
    name: any = d.get("username");
    pw: any = d.get("password");
    if not isinstance(name, str) or name_re.fullmatch(name) is None {
        raise Bad("username must be 3 to 32 characters of a-z, 0-9 and _");
    }
    if not isinstance(pw, str) or len(pw) < 8 {
        raise Bad("password must have at least 8 characters");
    }
    if name in users_by_name {
        fail(c, 409, "that username is taken");
        return;
    }
    salt = secrets.token_bytes(16);
    u = User(
        id="u" + secrets.token_hex(8),
        name=name,
        salt=salt,
        pwhash=hashlib.pbkdf2_hmac("sha256", pw.encode("utf-8"), salt, rounds),
    );
    keep_user(u);
    add_user(u);
    send_json(c, 201, '{"token":"' + new_session(u) + '","user":' + user_json(u) + "}");
}

impl login(c: Conn, r: Req) {
    d = body_of(r);
    name: any = d.get("username");
    pw: any = d.get("password");
    if not isinstance(name, str) or not isinstance(pw, str) {
        raise Bad("username and password must be strings");
    }
    u = users_by_name.get(name);
    if u is None
        or len(u.pwhash) == 0
        or not hmac.compare_digest(
            hashlib.pbkdf2_hmac("sha256", pw.encode("utf-8"), u.salt, rounds), u.pwhash
        )
    {
        fail(c, 401, "wrong username or password");
        return;
    }
    send_json(c, 200, '{"token":"' + new_session(u) + '","user":' + user_json(u) + "}");
}

impl logout(c: Conn, r: Req) {
    h = r.headers.get("authorization", "");
    if h[:7].lower() == "bearer " {
        tok = h[7:].strip();
        key = sha(tok);
        if key in tokens {
            del tokens[key];
            drop_token(key);
        }
        if tok in quick {
            del quick[tok];
        }
    }
    send(c, 204, b"", "");
}

impl admin_users(c: Conn, r: Req, u: User) {
    if u is not admin {
        fail(c, 403, "only the admin may do that");
        return;
    }
    d = body_of(r);
    items: any = d.get("users");
    if not isinstance(items, list) or len(items) > 1000 {
        raise Bad("users must be a list of at most 1000 accounts");
    }
    wanted: list[tuple[str, str]] = [];
    for item in items {
        if not isinstance(item, dict) {
            raise Bad("each account must be an object");
        }
        name: any = item.get("username");
        tok: any = item.get("token");
        if not isinstance(name, str) or name_re.fullmatch(name) is None {
            raise Bad("username must be 3 to 32 characters of a-z, 0-9 and _");
        }
        if not isinstance(tok, str) or len(tok) < 8 or len(tok) > 256 {
            raise Bad("token must be a string of 8 to 256 characters");
        }
        wanted.append((name, tok));
    }
    created = 0;
    for (name, tok) in wanted {
        if name in users_by_name {
            continue;
        }
        key = sha(tok);
        if key in tokens or tok == admin_token {
            continue;
        }
        nu = User(id="u" + secrets.token_hex(8), name=name);
        keep_user(nu);
        add_user(nu);
        tokens[key] = nu;
        add_token(key, nu.id);
        created += 1;
    }
    send_json(c, 201, '{"created":' + str(created) + "}");
}

impl find_board(bid: str) -> Board | None {
    b = boards.get(bid);
    if b is None {
        if len(bid) > 64 {
            return None;
        }
        b = load_board(bid);
        if b is None {
            return None;
        }
        boards[bid] = b;
    }
    b.used = now;
    return b;
}

impl create_board(c: Conn, r: Req, u: User) {
    d = body_of(r);
    name: any = d.get("name");
    if not isinstance(name, str) or len(name) < 1 or len(name) > 100 {
        raise Bad("name must be 1 to 100 characters");
    }
    bid = secrets.token_hex(6);
    while find_board(bid) is not None {
        bid = secrets.token_hex(6);
    }
    b = Board(id=bid, name=name, owner=u.id, used=now);
    boards[bid] = b;
    add_board(b);
    send_json(c, 201, '{"id":"' + bid + '","name":' + json.dumps(name) + "}");
}

impl my_boards(c: Conn, u: User) {
    parts = [
        '{"id":"' + bid + '","name":' + json.dumps(name) + "}"
        for (bid, name) in list_boards(u.id)
    ];
    send_json(c, 200, '{"boards":[' + ",".join(parts) + "]}");
}

impl whole_board(c: Conn, b: Board) {
    snap = b.snap;
    if snap is None {
        text = '{"id":"'
            + b.id
            + '","name":'
            + json.dumps(b.name)
            + ',"seq":'
            + str(b.seq)
            + ',"shapes":['
            + ",".join([s.js for s in b.shapes.values()])
            + "]}";
        snap = text.encode("utf-8");
        b.snap = snap;
    }
    send(c, 200, snap, "application/json", "Cache-Control: no-store\r\n");
}

impl query_int(query: str, key: str) -> int | None {
    given = query_value(query, key);
    if given is None {
        return None;
    }
    if not given.isdigit() or len(given) > 15 {
        raise Bad(key + " must be a whole number");
    }
    return int(given);
}

impl board_at(c: Conn, b: Board, seq: int) {
    if seq > b.seq {
        fail(c, 404, "the board has not reached that change");
        return;
    }
    send_json(
        c,
        200,
        '{"id":"'
            + b.id
            + '","name":'
            + json.dumps(b.name)
            + ',"seq":'
            + str(seq)
            + ',"shapes":['
            + ",".join(shapes_at(b.id, seq))
            + "]}",
    );
}

impl board_history(c: Conn, r: Req, b: Board) {
    limit = query_int(r.query, "limit");
    before = query_int(r.query, "before");
    if limit is None {
        limit = 50;
    }
    if limit > 500 {
        limit = 500;
    }
    if before is None {
        before = b.seq + 1;
    }
    parts = [
        '{"seq":'
            + str(seq)
            + ',"kind":"'
            + kind
            + '","shapeId":'
            + json.dumps(sid)
            + ',"by":'
            + json.dumps(who)
            + ',"at":"'
            + iso(at)
            + '"}'
        for (seq, kind, sid, who, at) in history(b.id, limit, before)
    ];
    send_json(c, 200, '{"changes":[' + ",".join(parts) + "]}");
}

impl restore(c: Conn, r: Req, b: Board, u: User, key: str) {
    v: any = body_of(r).get("seq");
    if isinstance(v, bool) or not isinstance(v, float) or v != v or v < 0.0 or v != float(int(v)) {
        raise Bad("seq must be a change number");
    }
    if v > float(b.seq) {
        fail(c, 404, "the board has not reached that change");
        return;
    }
    finish_op(c, restore_board(b, u.id, int(v)), key);
}

impl all_comments(c: Conn, b: Board) {
    send_json(c, 200, '{"comments":[' + ",".join([k.js for k in b.comments]) + "]}");
}

impl upload_image(c: Conn, r: Req, b: Board) {
    ctype = r.headers.get("content-type", "").split(";")[0].strip().lower();
    if ctype != "image/png" and ctype != "image/jpeg" {
        fail(c, 415, "an image must be image/png or image/jpeg");
        return;
    }
    if len(r.body) > 2 * 1024 * 1024 {
        fail(c, 413, "an image has at most 2 MB");
        return;
    }
    if len(r.body) == 0 {
        raise Bad("the image is empty");
    }
    iid = "i" + secrets.token_hex(12);
    add_image(iid, b.id, ctype, r.body);
    images[iid] = True;
    send_json(c, 201, '{"imageId":"' + iid + '","url":"/images/' + iid + '"}');
}

impl serve_image(c: Conn, r: Req) {
    iid = r.path[8:];
    found = load_image(iid) if iid in images else None;
    if found is None {
        fail(c, 404, "no such image");
        return;
    }
    send(
        c,
        200,
        found[1],
        found[0],
        "Cache-Control: public, max-age=31536000, immutable\r\nX-Content-Type-Options: nosniff\r\n",
    );
}

impl query_value(query: str, key: str) -> str | None {
    for part in query.split("&") {
        if part.startswith(key + "=") {
            return part[len(key) + 1:];
        }
    }
    return None;
}

impl open_stream(c: Conn, r: Req, b: Board, u: User) {
    since = -1;
    given = query_value(r.query, "since");
    if given is not None {
        if not given.isdigit() or len(given) > 15 {
            raise Bad("since must be a change number");
        }
        since = int(given);
    }
    push(
        c,
        b"HTTP/1.1 200 OK\r\n"
        b"Content-Type: text/event-stream\r\n"
        b"Cache-Control: no-cache, no-transform\r\n"
        b"X-Accel-Buffering: no\r\n"
        b"Connection: keep-alive\r\n"
        b"Transfer-Encoding: chunked\r\n"
        b"\r\n",
    );
    push(
        c,
        sse_chunk('{"kind":"hello","seq":' + str(b.seq) + ',"build":' + json.dumps(build_id) + "}"),
    );
    if since >= 0 and since < b.seq {
        for data in changes_since(b.id, since) {
            push(c, sse_chunk(data));
        }
    }
    c.board = b;
    c.uid = u.id;
    c.need = 0;
    c.inbuf = bytearray();
    b.subs.append(c);
}

impl move_cursor(c: Conn, r: Req, b: Board, u: User) {
    d = body_of(r);
    x: any = d.get("x");
    y: any = d.get("y");
    if isinstance(x, bool)
        or isinstance(y, bool)
        or not isinstance(x, float)
        or not isinstance(y, float)
        or x != x
        or y != y
        or abs(x) > 1e300
        or abs(y) > 1e300
    {
        raise Bad("x and y must be finite numbers");
    }
    chunk: bytes | None = None;
    for sub in b.subs {
        if sub.uid != u.id {
            if chunk is None {
                chunk = sse_chunk(
                    '{"kind":"cursor","userId":'
                        + json.dumps(u.id)
                        + ',"username":'
                        + json.dumps(u.name)
                        + ',"x":'
                        + fnum(x)
                        + ',"y":'
                        + fnum(y)
                        + "}",
                );
            }
            push(sub, chunk);
        }
    }
    send(c, 204, b"", "");
}

impl finish(c: Conn, o: Outcome) {
    if o.status == 204 {
        send(c, 204, b"", "");
    } else {
        send_json(c, o.status, o.body);
    }
}

impl finish_op(c: Conn, o: Outcome, key: str) {
    if key != "" and o.status < 300 {
        keep_op(key);
    }
    finish(c, o);
}

impl repeated(c: Conn, r: Req, b: Board, seg: list[str]) {
    n = len(seg);
    m = r.method;
    if n == 5 and seg[4] == "restore" {
        send_json(c, 200, '{"seq":' + str(b.seq) + "}");
    } elif n == 7 {
        send_json(c, 200, '{"repeated":true}');
    } elif m == "DELETE" {
        send(c, 204, b"", "");
    } else {
        sid = "";
        if n == 6 {
            sid = seg[5];
        } else {
            given: any = body_of(r).get("id");
            if isinstance(given, str) {
                sid = given;
            }
        }
        s = b.shapes.get(sid);
        if s is None {
            fail(c, 404, "no such shape");
        } else {
            send_json(c, 200, s.js);
        }
    }
}

impl board_route(c: Conn, r: Req, u: User, seg: list[str]) {
    b = find_board(seg[3]);
    if b is None {
        fail(c, 404, "no such board");
        return;
    }
    n = len(seg);
    m = r.method;
    key = "";
    if m != "GET" and m != "HEAD" {
        key = r.headers.get("x-op-key", "");
        if len(key) > 64 {
            key = "";
        }
        if key != "" {
            key = b.id + "/" + key;
        }
        if key != ""
            and seen_op(key)
            and n >= 5
            and (seg[4] == "restore" or (seg[4] == "shapes" and (n != 6 or seg[5] != "bulk")))
        {
            repeated(c, r, b, seg);
            return;
        }
    }
    if n == 4 {
        if m == "GET" or m == "HEAD" {
            at = query_int(r.query, "at");
            if at is None {
                whole_board(c, b);
            } else {
                board_at(c, b, at);
            }
        } else {
            fail(c, 405, "method not allowed");
        }
    } elif n == 5 and seg[4] == "events" and m == "GET" {
        open_stream(c, r, b, u);
    } elif n == 5 and seg[4] == "cursor" and m == "POST" {
        move_cursor(c, r, b, u);
    } elif n == 5 and seg[4] == "shapes" and m == "POST" {
        finish_op(c, create_shape(b, u.id, body_of(r)), key);
    } elif n == 6 and seg[4] == "shapes" and seg[5] == "bulk" and m == "POST" {
        finish(c, bulk_create(b, u.id, body_of(r).get("shapes")));
    } elif n == 6 and seg[4] == "shapes" and m == "PATCH" {
        if seg[5] not in b.shapes {
            fail(c, 404, "no such shape");
        } else {
            finish_op(c, patch_shape(b, u.id, seg[5], body_of(r)), key);
        }
    } elif n == 6 and seg[4] == "shapes" and m == "DELETE" {
        finish_op(c, delete_shape(b, u.id, seg[5]), key);
    } elif n == 7 and seg[4] == "shapes" and seg[6] == "comments" and m == "POST" {
        finish_op(c, add_note(b, seg[5], body_of(r).get("text"), user_json(u)), key);
    } elif n == 5 and seg[4] == "comments" and m == "GET" {
        all_comments(c, b);
    } elif n == 5 and seg[4] == "history" and m == "GET" {
        board_history(c, r, b);
    } elif n == 5 and seg[4] == "restore" and m == "POST" {
        restore(c, r, b, u, key);
    } elif n == 5 and seg[4] == "images" and m == "POST" {
        upload_image(c, r, b);
    } elif n >= 5
        and seg[4] in ["events", "cursor", "shapes", "comments", "history", "restore", "images"]
    {
        fail(c, 405, "method not allowed");
    } else {
        fail(c, 404, "no such endpoint");
    }
}

impl route(c: Conn, r: Req) {
    p = r.path;
    m = r.method;
    if p == "/healthz" {
        send_json(c, 200, '{"ok":true,"build":' + json.dumps(build_id) + "}");
        return;
    }
    if not p.startswith("/api/") {
        static_file(c, r);
        return;
    }
    if p == "/api/signup" and m == "POST" {
        signup(c, r);
        return;
    }
    if p == "/api/login" and m == "POST" {
        login(c, r);
        return;
    }
    seg = p.split("/");
    u = bearer(r, len(seg) == 5 and seg[4] == "events" and m == "GET");
    if u is None {
        fail(c, 401, "a valid bearer token is needed");
        return;
    }
    if p == "/api/admin/users" and m == "POST" {
        admin_users(c, r, u);
    } elif p == "/api/logout" and m == "POST" {
        logout(c, r);
    } elif p == "/api/me" and m == "GET" {
        send_json(c, 200, '{"user":' + user_json(u) + "}");
    } elif p == "/api/boards" {
        if m == "POST" {
            create_board(c, r, u);
        } elif m == "GET" {
            my_boards(c, u);
        } else {
            fail(c, 405, "method not allowed");
        }
    } elif len(seg) >= 4 and seg[2] == "boards" and seg[3] != "" {
        board_route(c, r, u, seg);
    } elif p in ["/api/signup", "/api/login", "/api/admin/users", "/api/logout", "/api/me"] {
        fail(c, 405, "method not allowed");
    } else {
        fail(c, 404, "no such endpoint");
    }
}

impl static_file(c: Conn, r: Req) {
    if r.method != "GET" and r.method != "HEAD" {
        fail(c, 405, "method not allowed");
        return;
    }
    p = r.path;
    if p.startswith("/images/") {
        serve_image(c, r);
        return;
    }
    if p == "/" or p.startswith("/boards/") {
        p = "/index.html";
    }
    f = files.get(p);
    if f is None {
        fail(c, 404, "not found");
        return;
    }
    send(c, 200, f[1], f[0], "Cache-Control: no-cache\r\n");
}

impl load_files(top: str, under: str) {
    if not os.path.isdir(top) {
        return;
    }
    for name in sorted(os.listdir(top)) {
        full = os.path.join(top, name);
        if os.path.isdir(full) {
            load_files(full, under + name + "/");
        } else {
            ext = os.path.splitext(name)[1];
            with open(full, "rb") as fh {
                files[under + name] = (ctypes.get(ext, "application/octet-stream"), fh.read());
            }
        }
    }
}

impl housekeeping {
    ping = b"8\r\n: ping\n\n\r\n";
    for c in list(conns.values()) {
        if c.board is not None {
            if now - c.sent > 15.0 and not c.out {
                push(c, ping);
            }
        } elif now - c.seen > (60.0 if len(c.inbuf) > 0 or c.drain > 0 else 600.0) and not c.out {
            close_conn(c);
        }
    }
    if now - pruned > 3600.0 {
        pruned = now;
        prune_ops();
    }
    for b in list(boards.values()) {
        if not b.subs and now - b.used > 300.0 {
            del boards[b.id];
        }
    }
}

impl serve {
    listen = os.environ.get("CANVAS_LISTEN", "0.0.0.0:8080");
    at = listen.rfind(":");
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM);
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1);
    srv.bind((listen[:at], int(listen[at + 1:])));
    srv.listen(1024);
    srv.setblocking(False);
    lfd = srv.fileno();
    ep.register(lfd, select.EPOLLIN);
    print("canvas listening on " + listen, flush=True);
    swept = time.monotonic();
    while not stopping {
        events: list[tuple[int, int]] = [];
        try {
            events = ep.poll(1.0);
        } except InterruptedError {
            continue;
        }
        now = time.monotonic();
        for (fd, mask) in events {
            if fd == lfd {
                accept_all(srv);
                continue;
            }
            c = conns.get(fd);
            if c is None {
                continue;
            }
            if mask & select.EPOLLIN {
                on_read(c);
            } elif mask & (select.EPOLLHUP | select.EPOLLERR) {
                close_conn(c);
            }
            if mask & select.EPOLLOUT and not c.closed and not c.dirty {
                c.dirty = True;
                dirty.append(c);
            }
        }
        if now - swept > 5.0 {
            swept = now;
            housekeeping();
        }
        flush_store();
        if dirty {
            batch = list(dirty);
            dirty.clear();
            for c in batch {
                flush_out(c);
            }
        }
    }
    flush_store();
    srv.close();
}
