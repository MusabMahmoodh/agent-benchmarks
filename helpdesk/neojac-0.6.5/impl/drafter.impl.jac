impl read_setting(path: str) -> str {
    try {
        with open(path) as f {
            return f.read().strip();
        }
    } except OSError {
        return "";
    }
}

impl enqueue(ticket_id: str) {
    with inbox_mu {
        inbox.append(ticket_id);
    }
    w = wake_w;
    if w is not None {
        try {
            w.send(b"x");
        } except OSError {}
    }
}

impl start(llm_url_file: str, llm_key_file: str) {
    url_file = llm_url_file;
    key_file = llm_key_file;
    (a, b) = socket.socketpair();
    a.setblocking(False);
    b.setblocking(False);
    wake_r = a;
    wake_w = b;
    for tid in store.pending_drafts() {
        inbox.append(tid);
    }
    threading.Thread(target=run_loop, daemon=True).start();
}

impl build_payload(ticket_id: str) -> bytes | None {
    t = store.get_ticket(ticket_id);
    if t is None {
        return None;
    }
    picked = store.pick_articles(t.subject, t.body);
    store.set_draft_articles(t, [a.id for a in picked]);
    parts: list[str] = [];
    if picked {
        parts.append("Help articles that may fit this ticket:");
        n = 0;
        for a in picked {
            n += 1;
            parts.append(f"--- Article {n} ---\nTitle: {a.title}\n{a.body}");
        }
        parts.append("--- End of the articles ---");
    } else {
        parts.append("No help article fits this ticket.");
    }
    parts.append("The customer's ticket:");
    parts.append("Subject: " + t.subject);
    parts.append("Message:\n" + t.body);
    return json.dumps({
        "model": "helpdesk-mock",
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": "\n\n".join(parts)},
        ],
    }).encode();
}

impl resolve(host: str, port: int) -> tuple[int, any] {
    key = f"{host}:{port}";
    now = time.time();
    held = hosts.get(key);
    if held is not None and held[0] > now {
        return held[1];
    }
    info = socket.getaddrinfo(host, port, 0, socket.SOCK_STREAM);
    found: tuple[int, any] = (int(info[0][0]), info[0][4]);
    hosts[key] = (now + 30.0, found);
    return found;
}

impl close_job(sel: selectors.BaseSelector, job: Job) {
    s = job.sock;
    if s is not None {
        try {
            sel.unregister(s);
        } except Exception {}
        try {
            s.close();
        } except OSError {}
        job.sock = None;
    }
}

impl parse_reply(data: bytes, at_end: bool) -> Reply | None {
    cut = data.find(b"\r\n\r\n");
    if cut < 0 {
        return None;
    }
    lines = data[:cut].decode("latin-1").split("\r\n");
    first = lines[0].split(" ");
    if len(first) < 2 or not first[1].isdigit() {
        return Reply(status=0, headers={}, body=b"", whole=True);
    }
    headers: dict[str, str] = {};
    for line in lines[1:] {
        colon = line.find(":");
        if colon > 0 {
            headers[line[:colon].strip().lower()] = line[colon + 1:].strip();
        }
    }
    rest = data[cut + 4:];
    if "chunked" in headers.get("transfer-encoding", "").lower() {
        pieces: list[bytes] = [];
        pos = 0;
        forever {
            eol = rest.find(b"\r\n", pos);
            if eol < 0 {
                break;
            }
            size_text = rest[pos:eol].decode("latin-1").split(";")[0].strip();
            try {
                size = int(size_text, 16);
            } except ValueError {
                return Reply(status=0, headers=headers, body=b"", whole=True);
            }
            if size == 0 {
                return Reply(
                    status=int(first[1]), headers=headers, body=b"".join(pieces), whole=True
                );
            }
            if eol + 2 + size > len(rest) {
                break;
            }
            pieces.append(rest[eol + 2:eol + 2 + size]);
            pos = eol + 2 + size + 2;
        }
        return Reply(status=int(first[1]), headers=headers, body=b"".join(pieces), whole=False);
    }
    length_text = headers.get("content-length", "");
    if length_text.isdigit() {
        length = int(length_text);
        return Reply(
            status=int(first[1]), headers=headers, body=rest[:length], whole=len(rest) >= length
        );
    }
    return Reply(status=int(first[1]), headers=headers, body=rest, whole=at_end);
}

impl answer_of(body: bytes) -> tuple[str, float | None] {
    outer: any = json.loads(body.decode());
    content: any = outer["choices"][0]["message"]["content"];
    if not isinstance(content, str) {
        raise ValueError("the model's answer has no text");
    }
    text: str = content.strip();
    if not text.startswith("{") {
        a = text.find("{");
        b = text.rfind("}");
        if a < 0 or b < a {
            raise ValueError("the model's answer is not the JSON asked for");
        }
        text = text[a:b + 1];
    }
    inner: any = json.loads(text);
    answer: any = inner["answer"];
    if not isinstance(answer, str) {
        raise ValueError("the model's answer has no answer text");
    }
    said: str = answer;
    sure: any = inner.get("confidence") if isinstance(inner, dict) else None;
    confidence: float | None = None;
    if isinstance(sure, (int, float)) and not isinstance(sure, bool) {
        confidence = float(sure);
        if confidence != confidence {
            confidence = None;
        }
    }
    return (said, confidence);
}

impl retry_wait(headers: dict[str, str]) -> float {
    text = headers.get("retry-after", "");
    try {
        wanted = float(text);
        if wanted != wanted {
            return RETRY_SECONDS;
        }
        return min(max(wanted, RETRY_SECONDS), 3600.0);
    } except ValueError {
        return RETRY_SECONDS;
    }
}

impl settle(job: Job, status: int, headers: dict[str, str], body: bytes) -> float {
    if status == 200 {
        try {
            (said, confidence) = answer_of(body);
        } except Exception as e {
            job.last_error = f"model error: its answer could not be read ({e})";
            return RETRY_SECONDS;
        }
        store.finish_draft(job.ticket_id, True, said, confidence, "");
        return -1.0;
    }
    if status == 429 {
        job.last_error = "rate limited: the model answered 429";
        return retry_wait(headers);
    }
    job.last_error = f"model error: the model answered {status}";
    if status >= 500 or status == 408 or status == 0 {
        return RETRY_SECONDS;
    }
    job.attempt = MAX_ATTEMPTS;
    return 0.0;
}

impl after_attempt(job: Job, wait_for: float, waiting: list[Job]) {
    if wait_for < 0 {
        return;
    }
    if job.attempt >= MAX_ATTEMPTS {
        store.finish_draft(job.ticket_id, False, "", None, job.last_error or "model error");
        return;
    }
    job.phase = "waiting";
    job.start_at = time.time() + wait_for;
    waiting.append(job);
}

impl call_blocking(job: Job, url: str, key: str) {
    forever {
        job.attempt += 1;
        wait_for = 0.0;
        try {
            req = urllib.request.Request(
                url,
                data=job.payload,
                headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
            );
            with urllib.request.urlopen(req, timeout=store.call_seconds()) as r {
                wait_for = settle(job, int(r.status), {}, r.read());
            }
        } except urllib.error.HTTPError as e {
            told: dict[str, str] = {};
            after = e.headers.get("Retry-After") if e.headers is not None else None;
            if isinstance(after, str) {
                told["retry-after"] = after;
            }
            wait_for = settle(job, int(e.code), told, b"");
        } except TimeoutError {
            job.last_error = "timed out: the model did not answer in time";
            wait_for = RETRY_SECONDS;
        } except Exception as e {
            job.last_error = f"model error: the model could not be reached ({e})";
            wait_for = RETRY_SECONDS;
        }
        if wait_for < 0 {
            return;
        }
        if job.attempt >= MAX_ATTEMPTS {
            store.finish_draft(job.ticket_id, False, "", None, job.last_error or "model error");
            return;
        }
        time.sleep(wait_for);
    }
}

impl begin(sel: selectors.BaseSelector, job: Job, waiting: list[Job]) -> bool {
    if not job.payload {
        made = build_payload(job.ticket_id);
        if made is None {
            return False;
        }
        job.payload = made;
    }
    base = read_setting(url_file).rstrip("/");
    key = read_setting(key_file);
    url = urlsplit(base + "/chat/completions");
    if url.scheme != "http" {
        threading.Thread(
            target=call_blocking, args=(job, base + "/chat/completions", key), daemon=True
        ).start();
        return False;
    }
    job.attempt += 1;
    job.chunks = [];
    job.sent = 0;
    job.limit = store.call_seconds();
    job.deadline = time.time() + job.limit;
    try {
        host = url.hostname or "localhost";
        port = url.port or 80;
        (family, address) = resolve(host, port);
        target = url.path or "/";
        if url.query {
            target += "?" + url.query;
        }
        head = f"POST {target} HTTP/1.1\r\n"
            f"Host: {url.netloc}\r\n"
            f"Authorization: Bearer {key}\r\n"
            f"Content-Type: application/json\r\n"
            f"Accept: application/json\r\n"
            f"Content-Length: {len(job.payload)}\r\n"
            f"Connection: close\r\n"
            f"\r\n";
        job.out = head.encode() + job.payload;
        low = socket.socket(family, socket.SOCK_STREAM);
        try {
            s = socket.socket(fileno=fcntl.fcntl(low.fileno(), fcntl.F_DUPFD_CLOEXEC, HIGH_FD));
        } finally {
            low.close();
        }
        s.setblocking(False);
        job.sock = s;
        s.connect_ex(address);
        sel.register(s, selectors.EVENT_WRITE, job);
        job.phase = "sending";
        return True;
    } except Exception as e {
        close_job(sel, job);
        job.last_error = f"model error: the model could not be reached ({e})";
        after_attempt(job, RETRY_SECONDS, waiting);
        return False;
    }
}

impl finish_read(sel: selectors.BaseSelector, job: Job, at_end: bool, waiting: list[Job]) -> bool {
    reply = parse_reply(b"".join(job.chunks), at_end);
    if reply is None or not reply.whole {
        if not at_end {
            return False;
        }
        close_job(sel, job);
        job.last_error = "model error: the model closed the connection before it answered";
        after_attempt(job, RETRY_SECONDS, waiting);
        return True;
    }
    close_job(sel, job);
    after_attempt(job, settle(job, reply.status, reply.headers, reply.body), waiting);
    return True;
}

impl on_event(sel: selectors.BaseSelector, job: Job, mask: int, waiting: list[Job]) -> bool {
    s = job.sock;
    if s is None {
        return True;
    }
    try {
        if job.phase == "sending" {
            fault = s.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR);
            if fault != 0 {
                raise OSError(fault, "the connection failed");
            }
            job.sent += s.send(job.out[job.sent:]);
            if job.sent >= len(job.out) {
                job.phase = "reading";
                job.out = b"";
                sel.modify(s, selectors.EVENT_READ, job);
            }
            return False;
        }
        got = s.recv(65536);
        if got {
            job.chunks.append(got);
            return finish_read(sel, job, False, waiting);
        }
        return finish_read(sel, job, True, waiting);
    } except BlockingIOError {
        return False;
    } except Exception as e {
        close_job(sel, job);
        job.last_error = f"model error: the call failed ({e})";
        after_attempt(job, RETRY_SECONDS, waiting);
        return True;
    }
}

impl run_loop {
    sel = selectors.DefaultSelector();
    wr = wake_r;
    if wr is not None {
        sel.register(wr, selectors.EVENT_READ, None);
    }
    flying: dict[int, Job] = {};
    waiting: list[Job] = [];
    serial = 0;
    forever {
        try {
            fresh: list[Job] = [];
            with inbox_mu {
                while inbox {
                    fresh.append(Job(ticket_id=inbox.popleft()));
                }
            }
            now = time.time();
            if waiting {
                due = [j for j in waiting if j.start_at <= now];
                if due {
                    still = [j for j in waiting if j.start_at > now];
                    waiting.clear();
                    waiting.extend(still);
                    fresh.extend(due);
                }
            }
            for job in fresh {
                if begin(sel, job, waiting) {
                    serial += 1;
                    flying[serial] = job;
                }
            }
            pause = 1.0;
            for j in waiting {
                pause = min(pause, max(j.start_at - now, 0.01));
            }
            for (key, mask) in sel.select(pause) {
                held: any = key.data;
                if held is None {
                    if wr is not None {
                        try {
                            wr.recv(4096);
                        } except OSError {}
                    }
                    continue;
                }
                if isinstance(held, Job) {
                    on_event(sel, held, mask, waiting);
                }
            }
            now = time.time();
            done: list[int] = [];
            for (n, job) in flying.items() {
                if job.sock is None {
                    done.append(n);
                } elif job.deadline <= now {
                    close_job(sel, job);
                    job.last_error = f"timed out: the model did not answer within {int(job.limit)} "
                        f"seconds";
                    after_attempt(job, RETRY_SECONDS, waiting);
                    done.append(n);
                }
            }
            for n in done {
                del flying[n];
            }
        } except Exception as e {
            print("drafter:", type(e).__name__, e, flush=True);
            time.sleep(0.5);
        }
    }
}
