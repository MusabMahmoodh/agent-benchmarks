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

impl parse_body(raw: bytes) -> any {
    if len(raw) == 0 {
        return None;
    }
    try {
        return json.loads(raw.decode());
    } except Exception {
        raise Abort(reply=err(400, "bad_json"));
    }
}

impl route(method: str, path: str, token: str, raw: bytes) -> Reply {
    parts = [p for p in path.split("/") if p != ""];
    n = len(parts);
    if n == 1 and parts[0] == "signup" and method == "POST" {
        return signup(parse_body(raw));
    }
    if n == 1 and parts[0] == "login" and method == "POST" {
        return login(parse_body(raw));
    }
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
            return create_buyers(parse_body(raw));
        }
        if parts[1] == "venues" {
            return create_venue(parse_body(raw));
        }
        return create_event(parse_body(raw));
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
        return create_hold(user, parts[1], parse_body(raw));
    }
    if n == 3 and parts[0] == "events" and parts[2] == "queue" and method == "POST" {
        return queue_join(user, parts[1]);
    }
    if n == 3 and parts[0] == "events" and parts[2] == "queue" and method == "GET" {
        return queue_state(user, parts[1]);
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
    if n == 2 and parts[0] == "me" and parts[1] == "tickets" and method == "GET" {
        return my_tickets(user);
    }
    if n == 3 and parts[0] == "tickets" and parts[2] == "listings" and method == "POST" {
        return create_listing(user, parts[1], parse_body(raw));
    }
    if n == 2 and parts[0] == "listings" and method == "DELETE" {
        return withdraw_listing(user, parts[1]);
    }
    if n == 3 and parts[0] == "events" and parts[2] == "listings" and method == "GET" {
        return event_listings(parts[1]);
    }
    if n == 3 and parts[0] == "listings" and parts[2] == "buy" and method == "POST" {
        return buy_listing(user, parts[1]);
    }
    return err(404, "not_found");
}

impl answer(method: str, path: str, token: str, raw: bytes) -> Reply {
    try {
        ensure_sweeper();
        return route(method, path, token, raw);
    } except Abort as a {
        return a.reply;
    } except Exception as ex {
        log(method + " /api/" + path + " failed: " + str(ex));
        return err(503, "busy");
    }
}

impl handle(method: str, path: str, asked: Request) -> Response {
    return respond(answer(method, path, bearer(asked), asked.body));
}

impl ensure_front {
    if len(front_started) > 0 {
        return;
    }
    front_started.append(True);
    port_text = os.environ.get("DROP_PORT", "");
    inner_text = os.environ.get("DROP_INNER_PORT", "");
    if not port_text.isdigit() or not inner_text.isdigit() {
        return;
    }
    inner_port[0] = int(inner_text);
    helper_text = os.environ.get("DROP_HELPER_PORT", "");
    role = os.environ.get("DROP_ROLE", "");
    if role == "helper" {
        is_helper[0] = True;
        checkpoint_early();
    } elif helper_text.isdigit() {
        helper_port[0] = int(helper_text);
    }
    if role != "" {
        threading.Thread(target=watch_parent, args=(os.getppid(),), daemon=True).start();
    }
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM);
    tries = 0;
    while True {
        try {
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1);
            if not is_helper[0] {
                srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1);
            }
            srv.bind((os.environ.get("DROP_BIND", "0.0.0.0"), int(port_text)));
            srv.listen(4096);
            srv.setblocking(False);
            break;
        } except Exception as ex {
            tries += 1;
            if role == "" or tries > 20 {
                log("can't listen on port " + port_text + ": " + str(ex));
                os._exit(1);
            }
            time.sleep(0.5);
        }
    }
    threading.Thread(target=front_loop, args=(srv,), daemon=True).start();
    log("serving on port " + port_text);
}

impl front_loop(srv: socket.socket) {
    mark_loop_thread();
    sel = selectors.DefaultSelector();
    polls.append(sel);
    (wake_r, wake_w) = socket.socketpair();
    wake_r.setblocking(False);
    wake_w.setblocking(False);
    wakers.append(wake_w);
    sel.register(srv, selectors.EVENT_READ, None);
    sel.register(wake_r, selectors.EVENT_READ, None);
    last_scan = time.time();
    while True {
        try {
            for (key, ev) in sel.select(1.0) {
                if key.fileobj is srv {
                    accept_some(srv);
                } elif key.fileobj is wake_r {
                    try {
                        wake_r.recv(4096);
                    } except Exception {}
                    finish_jobs();
                } else {
                    cn: Conn = key.data;
                    try {
                        on_event(cn, ev);
                    } except Exception as ex {
                        log("connection failed: " + str(ex));
                        drop(cn);
                    }
                }
            }
            now = time.time();
            if now - last_scan > 5.0 {
                last_scan = now;
                idle = [
                    cn
                    for cn in links.values()
                    if not cn.busy and len(cn.out) == 0 and now - cn.seen > IDLE_S
                ];
                for cn in idle {
                    drop(cn);
                }
            }
        } except Exception as ex {
            log("front loop failed: " + str(ex));
            time.sleep(0.01);
        }
    }
}

impl accept_some(srv: socket.socket) {
    for i in range(256) {
        try {
            (s, peer) = srv.accept();
        } except BlockingIOError {
            return;
        } except OSError as ex {
            log("accept failed: " + str(ex));
            return;
        }
        if len(links) >= MAX_CONNS {
            s.close();
            continue;
        }
        s.setblocking(False);
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
        cn = Conn(sock=s, fd=s.fileno(), chunks=[], seen=time.time());
        links[cn.fd] = cn;
        polls[0].register(s, selectors.EVENT_READ, cn);
    }
}

impl drop(cn: Conn) {
    if cn.listed {
        cn.listed = False;
        try {
            polls[0].unregister(cn.sock);
        } except Exception {}
    }
    cn.dead = True;
    if not cn.busy {
        if cn.fd in links and links[cn.fd] is cn {
            links.pop(cn.fd);
        }
        try {
            cn.sock.close();
        } except Exception {}
    }
}

impl on_event(cn: Conn, ev: int) {
    if cn.dead {
        return;
    }
    if (ev & selectors.EVENT_WRITE) != 0 {
        flush(cn);
        if cn.dead {
            return;
        }
    }
    if (ev & selectors.EVENT_READ) != 0 {
        chunk = b"";
        try {
            chunk = cn.sock.recv(262144);
        } except BlockingIOError {
            return;
        } except OSError {
            chunk = b"";
        }
        if len(chunk) == 0 {
            drop(cn);
            return;
        }
        cn.chunks.append(chunk);
        cn.size += len(chunk);
        cn.seen = time.time();
        if cn.busy {
            if cn.size > 2 * MAX_BODY {
                drop(cn);
            }
            return;
        }
        feed(cn);
    }
}

impl send(cn: Conn, data: bytes, close: bool) {
    if cn.dead {
        return;
    }
    if close {
        cn.close_after = True;
    }
    if len(cn.out) > 0 {
        cn.out = cn.out + data;
        return;
    }
    sent = 0;
    try {
        sent = cn.sock.send(data);
    } except BlockingIOError {
        sent = 0;
    } except OSError {
        drop(cn);
        return;
    }
    if sent < len(data) {
        cn.out = data[sent:];
        if not cn.writing {
            cn.writing = True;
            polls[0].modify(cn.sock, selectors.EVENT_READ | selectors.EVENT_WRITE, cn);
        }
        return;
    }
    if cn.close_after {
        drop(cn);
    }
}

impl flush(cn: Conn) {
    if len(cn.out) > 0 {
        sent = 0;
        try {
            sent = cn.sock.send(cn.out);
        } except BlockingIOError {
            return;
        } except OSError {
            drop(cn);
            return;
        }
        cn.out = cn.out[sent:];
    }
    if len(cn.out) == 0 {
        if cn.close_after {
            drop(cn);
            return;
        }
        if cn.writing {
            cn.writing = False;
            polls[0].modify(cn.sock, selectors.EVENT_READ, cn);
        }
    }
}

impl render(r: Reply, keep: bool, head_only: bool) -> bytes {
    body = r.body.encode();
    head = "HTTP/1.1 " + str(r.status) + " " + reasons.get(r.status, "OK") + "\r\n";
    if r.status != 204 {
        head += "Content-Type: application/json\r\nContent-Length: " + str(len(body)) + "\r\n";
    }
    head += "Cache-Control: no-store\r\n";
    if not keep {
        head += "Connection: close\r\n";
    }
    head += "\r\n";
    if head_only or r.status == 204 {
        return head.encode("latin-1");
    }
    return head.encode("latin-1") + body;
}

impl reject(cn: Conn, r: Reply) {
    cn.chunks = [];
    cn.size = 0;
    send(cn, render(r, False, False), True);
    if not cn.dead {
        drop(cn);
    }
}

impl dechunk(buf: bytes, start: int) -> Chunked {
    parts: list[bytes] = [];
    total = 0;
    pos = start;
    while True {
        eol = buf.find(b"\r\n", pos);
        if eol < 0 {
            if len(buf) - pos > 1024 {
                raise Abort(reply=err(400, "bad_request"));
            }
            return Chunked(False);
        }
        size = 0;
        try {
            size = int(buf[pos:eol].decode("latin-1").split(";")[0].strip(), 16);
        } except Exception {
            raise Abort(reply=err(400, "bad_request"));
        }
        pos = eol + 2;
        if size < 0 or total + size > MAX_BODY {
            raise Abort(reply=err(413, "too_large"));
        }
        if size == 0 {
            while True {
                eol = buf.find(b"\r\n", pos);
                if eol < 0 {
                    if len(buf) - pos > MAX_HEAD {
                        raise Abort(reply=err(400, "bad_request"));
                    }
                    return Chunked(False);
                }
                if eol == pos {
                    return Chunked(True, b"".join(parts), eol + 2);
                }
                pos = eol + 2;
            }
        }
        if len(buf) < pos + size + 2 {
            return Chunked(False);
        }
        parts.append(buf[pos:pos + size]);
        total += size;
        pos += size + 2;
    }
}

impl feed(cn: Conn) {
    while not cn.busy and not cn.dead {
        if cn.size == 0 or cn.size < cn.need {
            return;
        }
        buf = cn.chunks[0] if len(cn.chunks) == 1 else b"".join(cn.chunks);
        cn.chunks = [buf];
        end = buf.find(b"\r\n\r\n");
        if end < 0 {
            if len(buf) > MAX_HEAD {
                reject(cn, err(431, "bad_request"));
                return;
            }
            cn.need = cn.size + 1;
            return;
        }
        if end > MAX_HEAD {
            reject(cn, err(431, "bad_request"));
            return;
        }
        lines = buf[:end].decode("latin-1").split("\r\n");
        first = lines[0].split(" ");
        if len(first) != 3 or not first[2].startswith("HTTP/1.") {
            reject(cn, err(400, "bad_request"));
            return;
        }
        headers: dict[str, str] = {};
        for ln in lines[1:] {
            cut = ln.find(":");
            if cut > 0 {
                headers[ln[:cut].strip().lower()] = ln[cut + 1:].strip();
            }
        }
        body = b"";
        total = end + 4;
        if "chunked" in headers.get("transfer-encoding", "").lower() {
            try {
                got = dechunk(buf, end + 4);
            } except Abort as a {
                reject(cn, a.reply);
                return;
            }
            if not got.ready {
                cn.need = cn.size + 1;
                return;
            }
            body = got.body;
            total = got.end;
        } else {
            size_text = headers.get("content-length", "0");
            if not size_text.isdigit() or len(size_text) > 12 {
                reject(cn, err(400, "bad_request"));
                return;
            }
            size = int(size_text);
            if size > MAX_BODY {
                reject(cn, err(413, "too_large"));
                return;
            }
            total = end + 4 + size;
            if len(buf) < total {
                cn.need = total;
                if not cn.continued and headers.get("expect", "").lower() == "100-continue" {
                    cn.continued = True;
                    send(cn, b"HTTP/1.1 100 Continue\r\n\r\n", False);
                }
                return;
            }
            body = buf[end + 4:total];
        }
        if len(buf) > total {
            cn.chunks = [buf[total:]];
            cn.size = len(buf) - total;
        } else {
            cn.chunks = [];
            cn.size = 0;
        }
        cn.need = 0;
        cn.continued = False;
        keep = first[2] == "HTTP/1.1" and "close" not in headers.get("connection", "").lower();
        serve(cn, first[0], first[1], headers, body, keep);
    }
}

impl quick(method: str, path: str) -> bool {
    parts = path.split("/");
    n = len(parts);
    if parts[0] == "events" {
        if n == 2 {
            return method == "GET";
        }
        return n == 3 and (parts[2] == "holds" or parts[2] == "queue");
    }
    if parts[0] == "holds" {
        return n == 2;
    }
    return parts[0] == "me" and method == "GET";
}

impl serve(cn: Conn, method: str, target: str, headers: dict[str, str], body: bytes, keep: bool) {
    path = target;
    mark = path.find("?");
    if mark >= 0 {
        path = path[:mark];
    }
    head_only = method == "HEAD";
    if path == "/healthz" {
        send(cn, render(Reply(200, "{\"ok\": true}"), keep, head_only), not keep);
        return;
    }
    if not path.startswith("/api/") {
        dispatch(Job(cn, True, method, target, "", headers, body, False));
        return;
    }
    token = "";
    auth = headers.get("authorization", "");
    if len(auth) > 7 and auth[:7].lower() == "bearer " {
        token = auth[7:].strip();
    }
    rest = path[5:];
    if helper_port[0] != 0 and method == "GET" and rest.startswith("events/") {
        bits = rest.split("/");
        if (len(bits) == 2 or (len(bits) == 3 and bits[2] == "seats")) and big_seat_map(bits[1]) {
            dispatch(Job(cn, False, method, rest, token, headers, body, keep, False, True));
            return;
        }
    }
    if not quick(method, rest) {
        dispatch(Job(cn, False, method, rest, token, headers, body, keep));
        return;
    }
    r = err(503, "busy");
    try {
        ensure_sweeper();
        r = route(method, rest, token, body);
    } except WouldWait {
        dispatch(Job(cn, False, method, rest, token, headers, body, keep));
        return;
    } except Abort as a {
        r = a.reply;
    } except Exception as ex {
        log(method + " " + path + " failed: " + str(ex));
    }
    send(cn, render(r, keep, head_only), not keep);
}

impl dispatch(job: Job) {
    job.cn.busy = True;
    if not job.relay
        and job.method == "POST"
        and (job.target.endswith("/checkout") or job.target.endswith("/buy"))
    {
        job.pay = True;
        pay_pending[0] += 1;
        if pay_pending[0] > pay_workers[0] and pay_workers[0] < MAX_PAY_WORKERS {
            pay_workers[0] += 1;
            threading.Thread(target=worker_loop, args=(pay_jobs,), daemon=True).start();
        }
        pay_jobs.put(job);
        return;
    }
    pending[0] += 1;
    if pending[0] > workers[0] and workers[0] < MAX_WORKERS {
        workers[0] += 1;
        threading.Thread(target=worker_loop, args=(jobs,), daemon=True).start();
    }
    jobs.put(job);
}

impl worker_loop(source: queue.Queue[Job]) {
    while True {
        job = source.get();
        data = b"";
        close = not job.keep;
        try {
            if job.relay {
                data = relay(job);
                close = True;
            } elif job.heavy {
                data = ask_helper(job);
            } else {
                data = render(
                    answer(job.method, job.target, job.token, job.body),
                    job.keep,
                    job.method == "HEAD",
                );
            }
        } except Exception as ex {
            log(job.method + " " + job.target + " failed: " + str(ex));
            data = render(err(503, "busy"), False, job.method == "HEAD");
            close = True;
        }
        with finished_lock {
            finished.append(Done(job.cn, data, close, job.pay));
        }
        try {
            wakers[0].send(b"x");
        } except Exception {}
    }
}

impl finish_jobs {
    ready: list[Done] = [];
    with finished_lock {
        ready = finished[:];
        finished.clear();
    }
    for d in ready {
        if d.pay {
            pay_pending[0] -= 1;
        } else {
            pending[0] -= 1;
        }
        cn = d.cn;
        cn.busy = False;
        if cn.dead {
            drop(cn);
            continue;
        }
        cn.seen = time.time();
        send(cn, d.data, d.close);
        if not cn.dead {
            feed(cn);
        }
    }
}

impl relay(job: Job) -> bytes {
    dropped = [
        "connection",
        "keep-alive",
        "proxy-connection",
        "transfer-encoding",
        "content-length",
        "expect",
        "upgrade",
    ];
    lines: list[str] = [job.method + " " + job.target + " HTTP/1.1"];
    for (k, v) in job.headers.items() {
        if k not in dropped {
            lines.append(k + ": " + v);
        }
    }
    lines.append("Content-Length: " + str(len(job.body)));
    lines.append("Connection: close");
    up = socket.create_connection(("127.0.0.1", inner_port[0]), timeout=30.0);
    parts: list[bytes] = [];
    try {
        up.sendall(("\r\n".join(lines) + "\r\n\r\n").encode("latin-1") + job.body);
        while True {
            chunk = up.recv(262144);
            if len(chunk) == 0 {
                break;
            }
            parts.append(chunk);
        }
    } finally {
        up.close();
    }
    return b"".join(parts);
}

impl keep_sweeping {
    ensure_front();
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

impl ask_helper(job: Job) -> bytes {
    raw = b"";
    try {
        up = socket.create_connection(("127.0.0.1", helper_port[0]), timeout=10.0);
        parts: list[bytes] = [];
        try {
            up.sendall(
                (
                    job.method
                    + " /api/"
                    + job.target
                    + " HTTP/1.1\r\nHost: helper\r\nAuthorization: Bearer "
                    + job.token
                    + "\r\nConnection: close\r\n\r\n"
                ).encode("latin-1"),
            );
            while True {
                chunk = up.recv(262144);
                if len(chunk) == 0 {
                    break;
                }
                parts.append(chunk);
            }
        } finally {
            up.close();
        }
        raw = b"".join(parts);
    } except Exception {
        raw = b"";
    }
    cut = raw.find(b"\r\n\r\n");
    if cut > 12 and raw[:9] == b"HTTP/1.1 " and raw[9:12].isdigit() {
        status = int(raw[9:12].decode("latin-1"));
        if status < 500 {
            body = raw[cut + 4:];
            head = "HTTP/1.1 "
                + str(status)
                + " "
                + reasons.get(status, "OK")
                + "\r\nContent-Type: application/json\r\nContent-Length: "
                + str(len(body))
                + "\r\nCache-Control: no-store\r\n";
            if not job.keep {
                head += "Connection: close\r\n";
            }
            head += "\r\n";
            if job.method == "HEAD" {
                return head.encode("latin-1");
            }
            return head.encode("latin-1") + body;
        }
    }
    return render(
        answer(job.method, job.target, job.token, job.body), job.keep, job.method == "HEAD"
    );
}

impl watch_parent(parent: int) {
    while True {
        time.sleep(1.0);
        if os.getppid() != parent {
            os._exit(0);
        }
    }
}
