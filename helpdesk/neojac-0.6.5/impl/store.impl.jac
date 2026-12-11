impl iso(t: float) -> str {
    return datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z";
}

impl now_iso -> str {
    return iso(time.time());
}

impl token_hash(token: str) -> str {
    return hashlib.sha256(token.encode()).hexdigest();
}

impl strong_hash(password: str) -> str {
    salt = secrets.token_bytes(16);
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, PBKDF2_ROUNDS);
    return f"pbkdf2${PBKDF2_ROUNDS}${salt.hex()}${digest.hex()}";
}

impl quick_hash(password: str) -> str {
    salt = secrets.token_bytes(16);
    digest = hashlib.sha256(salt + password.encode()).digest();
    return f"sha256${salt.hex()}${digest.hex()}";
}

impl password_matches(password: str, kept: str) -> bool {
    parts = kept.split("$");
    if len(parts) == 4 and parts[0] == "pbkdf2" {
        digest = hashlib.pbkdf2_hmac(
            "sha256", password.encode(), bytes.fromhex(parts[2]), int(parts[1])
        );
        return hmac.compare_digest(digest.hex(), parts[3]);
    }
    if len(parts) == 3 and parts[0] == "sha256" {
        digest = hashlib.sha256(bytes.fromhex(parts[1]) + password.encode()).digest();
        return hmac.compare_digest(digest.hex(), parts[2]);
    }
    return False;
}

impl run_sql(sql: str, params: list[any]) {
    with dbmu {
        if db is not None {
            db.execute(sql, params);
            db.commit();
        }
    }
}

impl words_of(text: str) -> set[str] {
    found: set[str] = set();
    cur: list[str] = [];
    for ch in text.lower() {
        if ch.isalpha() {
            cur.append(ch);
        } elif cur {
            if len(cur) >= 3 {
                found.add("".join(cur));
            }
            cur = [];
        }
    }
    if len(cur) >= 3 {
        found.add("".join(cur));
    }
    return found;
}

impl index_article(a: Article) {
    a.words = words_of(a.title + "\n" + a.body);
    for w in a.words {
        if w not in word_index {
            word_index[w] = set();
        }
        word_index[w].add(a.id);
    }
}

impl unindex_article(a: Article) {
    for w in a.words {
        held = word_index.get(w);
        if held is not None {
            held.discard(a.id);
            if not held {
                del word_index[w];
            }
        }
    }
    a.words = set();
}

impl pick_articles(subject: str, body: str) -> list[Article] {
    wanted = words_of(subject + "\n" + body);
    with mu {
        shared: dict[str, int] = {};
        for w in wanted {
            held = word_index.get(w);
            if held is not None {
                for aid in held {
                    shared[aid] = shared.get(aid, 0) + 1;
                }
            }
        }
        ranked = sorted(
            shared.keys(),
            key=lambda (aid: str) -> tuple[int, int] { (-shared[aid], articles[aid].seq) },
        );
        return [articles[aid] for aid in ranked[:3]];
    }
}

impl open_db(path: str) {
    conn = sqlite3.connect(path, check_same_thread=False, timeout=30.0);
    conn.execute("PRAGMA journal_mode=WAL");
    conn.execute("PRAGMA synchronous=NORMAL");
    conn.execute(
        "CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, seq INTEGER NOT NULL, username "
        "TEXT NOT NULL UNIQUE, email TEXT NOT NULL, role TEXT NOT NULL, pw TEXT NOT NULL, "
        "created_at TEXT NOT NULL)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, user_id TEXT NOT NULL)"
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS articles (id TEXT PRIMARY KEY, seq INTEGER NOT NULL, title "
        "TEXT NOT NULL, body TEXT NOT NULL, tags TEXT NOT NULL, created_at TEXT NOT NULL, "
        "updated_at TEXT NOT NULL)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS tickets (id TEXT PRIMARY KEY, seq INTEGER NOT NULL, subject "
        "TEXT NOT NULL, body TEXT NOT NULL, status TEXT NOT NULL, customer_id TEXT NOT NULL, "
        "assignee_id TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, draft_status TEXT "
        "NOT NULL, draft_text TEXT, draft_articles TEXT NOT NULL, draft_error TEXT)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS messages (id TEXT PRIMARY KEY, seq INTEGER NOT NULL, ticket_id "
        "TEXT NOT NULL, author_id TEXT NOT NULL, role TEXT NOT NULL, text TEXT NOT NULL, "
        "created_at TEXT NOT NULL)",
    );
    conn.execute(
        "CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)"
    );
    add_column(conn, "users", "skills", "TEXT NOT NULL DEFAULT '[]'");
    add_column(conn, "users", "available", "INTEGER NOT NULL DEFAULT 1");
    add_column(conn, "tickets", "draft_confidence", "REAL");
    add_column(conn, "tickets", "topic", "TEXT NOT NULL DEFAULT 'other'");
    add_column(conn, "tickets", "priority", "TEXT NOT NULL DEFAULT 'normal'");
    add_column(conn, "tickets", "resolution", "TEXT");
    add_column(conn, "tickets", "due_at", "TEXT");
    add_column(conn, "tickets", "due_ts", "REAL NOT NULL DEFAULT 0");
    add_column(conn, "tickets", "breached", "INTEGER NOT NULL DEFAULT 0");
    add_column(conn, "tickets", "waiting", "INTEGER NOT NULL DEFAULT 0");
    add_column(conn, "tickets", "rating", "INTEGER");
    conn.commit();
    db = conn;
}

impl add_column(conn: sqlite3.Connection, table: str, column: str, kind: str) {
    for row in conn.execute(f"PRAGMA table_info({table})").fetchall() {
        if row[1] == column {
            return;
        }
    }
    conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {kind}");
}

impl run_many(statements: list[tuple[str, list[any]]]) {
    with dbmu {
        if db is not None and statements {
            for (sql, params) in statements {
                db.execute(sql, params);
            }
            db.commit();
        }
    }
}

impl load_all {
    conn = db;
    if conn is None {
        return;
    }
    for row in conn.execute(
        "SELECT id, seq, username, email, role, pw, created_at, skills, available FROM users ORDER "
        "BY seq",
    ).fetchall() {
        skills: list[str] = json.loads(row[7]);
        u = User(
            id=row[0],
            seq=row[1],
            username=row[2],
            email=row[3],
            role=row[4],
            pw=row[5],
            created_at=row[6],
            skills=skills,
            available=bool(row[8]),
        );
        users[u.id] = u;
        users_by_name[u.username] = u.id;
        if u.email {
            users_by_email[u.email] = u.id;
        }
        if u.role == "agent" {
            agent_order.append(u.id);
            loads[u.id] = 0;
        }
        next_user = max(next_user, u.seq + 1);
    }
    for row in conn.execute("SELECT hash, user_id FROM tokens").fetchall() {
        tokens[row[0]] = row[1];
    }
    for row in conn.execute(
        "SELECT id, seq, title, body, tags, created_at, updated_at FROM articles ORDER BY seq"
    ).fetchall() {
        tags: list[str] = json.loads(row[4]);
        a = Article(
            id=row[0],
            seq=row[1],
            title=row[2],
            body=row[3],
            tags=tags,
            words=set(),
            created_at=row[5],
            updated_at=row[6],
        );
        articles[a.id] = a;
        index_article(a);
        next_article = max(next_article, a.seq + 1);
    }
    for row in conn.execute(
        "SELECT id, seq, subject, body, status, customer_id, assignee_id, created_at, updated_at, "
        "draft_status, draft_text, draft_articles, draft_error, draft_confidence, topic, priority, "
        "resolution, due_at, due_ts, breached, waiting, rating FROM tickets ORDER BY seq",
    ).fetchall() {
        picked: list[str] = json.loads(row[11]);
        t = Ticket(
            id=row[0],
            seq=row[1],
            subject=row[2],
            body=row[3],
            status=row[4],
            customer_id=row[5],
            assignee_id=row[6],
            created_at=row[7],
            updated_at=row[8],
            draft_status=row[9],
            draft_text=row[10],
            draft_articles=picked,
            draft_error=row[12],
            draft_confidence=row[13],
            topic=row[14],
            priority=row[15],
            resolution=row[16],
            due_at=row[17],
            due_ts=row[18],
            breached=bool(row[19]),
            waiting=bool(row[20]),
            rating=row[21],
        );
        if t.assignee_id is not None and t.status != "resolved" {
            loads[t.assignee_id] = loads.get(t.assignee_id, 0) + 1;
        }
        if t.waiting {
            waiting_ids.add(t.id);
        }
        tickets[t.id] = t;
        ticket_order.append(t.id);
        if t.customer_id not in tickets_by_customer {
            tickets_by_customer[t.customer_id] = [];
        }
        tickets_by_customer[t.customer_id].append(t.id);
        next_ticket = max(next_ticket, t.seq + 1);
    }
    for row in conn.execute(
        "SELECT id, seq, ticket_id, author_id, role, text, created_at FROM messages ORDER BY seq"
    ).fetchall() {
        seq: int = row[1];
        owner = tickets.get(row[2]);
        if owner is not None {
            owner.messages.append(
                Message(
                    id=row[0],
                    author_id=row[3] if row[3] else None,
                    role=row[4],
                    text=row[5],
                    created_at=row[6],
                ),
            );
            if row[4] == "agent" {
                owner.agent_replied = True;
            }
        }
        next_message = max(next_message, seq + 1);
    }
    for row in conn.execute("SELECT name, value FROM settings").fetchall() {
        kept: any = json.loads(row[1]);
        if row[0] == "firstResponseSeconds" and isinstance(kept, dict) {
            for name in ["low", "normal", "high"] {
                if name in kept {
                    sla_seconds[name] = kept[name];
                }
            }
        } elif row[0] == "autoResolveThreshold" {
            auto_threshold = kept;
        } elif row[0] == "llmTimeoutSeconds" and isinstance(kept, (int, float)) {
            llm_timeout = kept;
        }
    }
    late: list[tuple[str, list[any]]] = [];
    for t in tickets.values() {
        if t.due_at is None and t.draft_status != "pending" and t.status != "resolved" {
            hand_off(t);
            late.append(save_ticket(t));
        } elif t.due_at is not None {
            watch_deadline(t);
        }
    }
    run_many(late);
}

impl start(data_dir: str, admin_file: str) {
    os.makedirs(data_dir, exist_ok=True);
    try {
        with open(admin_file) as f {
            admin_token = f.read().strip();
        }
    } except OSError {
        admin_token = "";
    }
    open_db(os.path.join(data_dir, "helpdesk.db"));
    with mu {
        load_all();
    }
    threading.Thread(target=upgrade_loop, daemon=True).start();
    threading.Thread(target=sla_loop, daemon=True).start();
}

impl upgrade_loop {
    forever {
        upgrade_event.wait();
        todo: tuple[str, str] | None = None;
        with mu {
            if upgrades {
                todo = upgrades.popleft();
            } else {
                upgrade_event.clear();
            }
        }
        if todo is None {
            continue;
        }
        (uid, password) = todo;
        strong = strong_hash(password);
        with mu {
            u = users.get(uid);
            if u is not None and u.pw.startswith("sha256$") and password_matches(password, u.pw) {
                u.pw = strong;
                run_sql("UPDATE users SET pw = ? WHERE id = ?", [strong, uid]);
            }
        }
        time.sleep(0.02);
    }
}

impl user_json(u: User) -> dict[str, any] {
    return {"id": u.id, "username": u.username, "role": u.role};
}

impl user_for_token(token: str) -> User | None {
    uid = tokens.get(token_hash(token));
    if uid is None {
        return None;
    }
    return users.get(uid);
}

impl new_session(u: User) -> str {
    token = secrets.token_urlsafe(32);
    h = token_hash(token);
    with mu {
        tokens[h] = u.id;
    }
    run_sql("INSERT OR REPLACE INTO tokens (hash, user_id) VALUES (?, ?)", [h, u.id]);
    return token;
}

impl end_session(token: str) {
    h = token_hash(token);
    with mu {
        if h in tokens {
            del tokens[h];
        }
    }
    run_sql("DELETE FROM tokens WHERE hash = ?", [h]);
}

impl add_user(username: str, email: str, role: str, pw: str) -> User {
    with mu {
        if username in users_by_name or (email and email in users_by_email) {
            raise Conflict("that username or email is taken");
        }
        seq = next_user;
        next_user += 1;
        u = User(
            id=f"u{seq}",
            seq=seq,
            username=username,
            email=email,
            role=role,
            pw=pw,
            created_at=now_iso(),
        );
        users[u.id] = u;
        users_by_name[username] = u.id;
        if email {
            users_by_email[email] = u.id;
        }
        run_sql(
            "INSERT INTO users (id, seq, username, email, role, pw, created_at) VALUES (?, ?, ?, "
            "?, ?, ?, ?)",
            [u.id, u.seq, u.username, u.email, u.role, u.pw, u.created_at],
        );
        return u;
    }
}

impl sign_up(username: str, email: str, password: str) -> User {
    with mu {
        if username in users_by_name or email in users_by_email {
            raise Conflict("that username or email is taken");
        }
    }
    return add_user(username, email, "customer", strong_hash(password));
}

impl check_login(username: str, password: str) -> User | None {
    with mu {
        uid = users_by_name.get(username);
        u = users.get(uid) if uid is not None else None;
    }
    if u is None or not u.pw {
        return None;
    }
    if not password_matches(password, u.pw) {
        return None;
    }
    if u.pw.startswith("sha256$") {
        with mu {
            upgrades.append((u.id, password));
        }
        upgrade_event.set();
    }
    return u;
}

impl add_users_bulk(entries: list[dict[str, any]]) -> int {
    made = 0;
    new_agent = False;
    rows: list[list[any]] = [];
    token_rows: list[list[any]] = [];
    with mu {
        for e in entries {
            username = e["username"];
            email = e["email"];
            h = token_hash(e["token"]);
            if username in users_by_name
                or (email and email in users_by_email)
                or h in tokens
                or e["token"] == admin_token
            {
                continue;
            }
            pw = "";
            if e["password"] {
                pw = quick_hash(e["password"]);
            }
            seq = next_user;
            next_user += 1;
            u = User(
                id=f"u{seq}",
                seq=seq,
                username=username,
                email=email,
                role=e["role"],
                pw=pw,
                created_at=now_iso(),
                skills=list(e["skills"]),
                available=bool(e["available"]),
            );
            if u.role == "agent" {
                agent_order.append(u.id);
                loads[u.id] = 0;
                new_agent = new_agent or u.available;
            }
            users[u.id] = u;
            users_by_name[username] = u.id;
            if email {
                users_by_email[email] = u.id;
            }
            tokens[h] = u.id;
            rows.append([
                u.id,
                u.seq,
                u.username,
                u.email,
                u.role,
                u.pw,
                u.created_at,
                json.dumps(u.skills),
                1 if u.available else 0,
            ]);
            token_rows.append([h, u.id]);
            if e["password"] {
                upgrades.append((u.id, e["password"]));
            }
            made += 1;
        }
        with dbmu {
            if db is not None and rows {
                db.executemany(
                    "INSERT INTO users (id, seq, username, email, role, pw, created_at, skills, "
                    "available) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    rows,
                );
                db.executemany(
                    "INSERT OR REPLACE INTO tokens (hash, user_id) VALUES (?, ?)", token_rows
                );
                db.commit();
            }
        }
        if new_agent {
            drain_waiting();
        }
    }
    upgrade_event.set();
    return made;
}

impl user_by_email(email: str) -> User | None {
    with mu {
        uid = users_by_email.get(email);
        return users.get(uid) if uid is not None else None;
    }
}

impl customer_for_email(email: str) -> User {
    with mu {
        known = user_by_email(email);
        if known is not None {
            return known;
        }
        stem = "".join([
            ch if (ch.isascii() and ch.isalnum()) or ch == "_" else "_"
            for ch in email.split("@")[0].lower()
        ])[:20];
        if len(stem) < 3 {
            stem = "mail_" + stem;
        }
        name = stem;
        while name in users_by_name {
            name = stem + "_" + secrets.token_hex(3);
        }
        return add_user(name, email, "customer", "");
    }
}

impl article_json(a: Article) -> dict[str, any] {
    return {
        "id": a.id,
        "title": a.title,
        "body": a.body,
        "tags": a.tags,
        "createdAt": a.created_at,
        "updatedAt": a.updated_at,
    };
}

impl add_article(title: str, body: str, tags: list[str]) -> Article {
    with mu {
        seq = next_article;
        next_article += 1;
        stamp = now_iso();
        a = Article(
            id=f"a{seq}",
            seq=seq,
            title=title,
            body=body,
            tags=tags,
            words=set(),
            created_at=stamp,
            updated_at=stamp,
        );
        articles[a.id] = a;
        index_article(a);
        run_sql(
            "INSERT INTO articles (id, seq, title, body, tags, created_at, updated_at) VALUES (?, "
            "?, ?, ?, ?, ?, ?)",
            [a.id, a.seq, a.title, a.body, json.dumps(a.tags), a.created_at, a.updated_at],
        );
        return a;
    }
}

impl change_article(
    aid: str, title: str | None, body: str | None, tags: list[str] | None
) -> Article | None {
    with mu {
        a = articles.get(aid);
        if a is None {
            return None;
        }
        unindex_article(a);
        if title is not None {
            a.title = title;
        }
        if body is not None {
            a.body = body;
        }
        if tags is not None {
            a.tags = tags;
        }
        a.updated_at = now_iso();
        index_article(a);
        run_sql(
            "UPDATE articles SET title = ?, body = ?, tags = ?, updated_at = ? WHERE id = ?",
            [a.title, a.body, json.dumps(a.tags), a.updated_at, a.id],
        );
        return a;
    }
}

impl drop_article(aid: str) -> bool {
    with mu {
        a = articles.get(aid);
        if a is None {
            return False;
        }
        unindex_article(a);
        del articles[aid];
        run_sql("DELETE FROM articles WHERE id = ?", [aid]);
        return True;
    }
}

impl list_articles -> list[dict[str, any]] {
    with mu {
        return [article_json(a) for a in articles.values()];
    }
}

impl get_article(aid: str) -> Article | None {
    with mu {
        return articles.get(aid);
    }
}

impl summary_of(t: Ticket) -> str {
    if not t.summary {
        t.summary = json.dumps({
            "id": t.id,
            "subject": t.subject,
            "body": t.body,
            "status": t.status,
            "customerId": t.customer_id,
            "assigneeId": t.assignee_id,
            "createdAt": t.created_at,
            "updatedAt": t.updated_at,
            "topic": t.topic,
            "priority": t.priority,
            "resolution": t.resolution,
            "firstResponseDueAt": t.due_at,
            "slaBreached": t.breached,
            "rating": t.rating,
        });
    }
    return t.summary;
}

impl touch(t: Ticket, stamp: str) {
    t.updated_at = stamp;
    t.summary = "";
    version += 1;
}

impl message_json(m: Message) -> dict[str, any] {
    return {
        "id": m.id,
        "authorId": m.author_id,
        "role": m.role,
        "text": m.text,
        "createdAt": m.created_at,
    };
}

impl ticket_json(t: Ticket, with_draft: bool) -> dict[str, any] {
    with mu {
        draft: dict[str, any] | None = None;
        seen: dict[str, any] = {};
        if with_draft {
            draft = {
                "status": t.draft_status,
                "text": t.draft_text,
                "articleIds": list(t.draft_articles),
                "error": t.draft_error,
                "confidence": t.draft_confidence,
            };
            holder = users.get(t.assignee_id) if t.assignee_id is not None else None;
            seen["assigneeUsername"] = holder.username if holder is not None else None;
        }
        seen.update({
            "id": t.id,
            "subject": t.subject,
            "body": t.body,
            "status": t.status,
            "customerId": t.customer_id,
            "assigneeId": t.assignee_id,
            "createdAt": t.created_at,
            "updatedAt": t.updated_at,
            "topic": t.topic,
            "priority": t.priority,
            "resolution": t.resolution,
            "firstResponseDueAt": t.due_at,
            "slaBreached": t.breached,
            "rating": t.rating,
            "messages": [message_json(m) for m in t.messages],
            "draft": draft,
        });
        return seen;
    }
}

impl add_ticket(customer_id: str, subject: str, body: str, topic: str, priority: str) -> Ticket {
    with mu {
        seq = next_ticket;
        next_ticket += 1;
        moment = max(time.time(), last_ticket_time + 0.001);
        last_ticket_time = moment;
        stamp = iso(moment);
        t = Ticket(
            id=f"t{seq}",
            seq=seq,
            subject=subject,
            body=body,
            status="open",
            customer_id=customer_id,
            assignee_id=None,
            created_at=stamp,
            updated_at=stamp,
            topic=topic,
            priority=priority,
        );
        tickets[t.id] = t;
        ticket_order.append(t.id);
        if customer_id not in tickets_by_customer {
            tickets_by_customer[customer_id] = [];
        }
        tickets_by_customer[customer_id].append(t.id);
        version += 1;
        run_sql(
            "INSERT INTO tickets (id, seq, subject, body, status, customer_id, assignee_id, "
            "created_at, updated_at, draft_status, draft_text, draft_articles, draft_error, topic, "
            "priority) VALUES (?, ?, ?, ?, 'open', ?, NULL, ?, ?, 'pending', NULL, '[]', NULL, ?, "
            "?)",
            [
                t.id,
                t.seq,
                t.subject,
                t.body,
                t.customer_id,
                t.created_at,
                t.updated_at,
                t.topic,
                t.priority,
            ],
        );
        return t;
    }
}

impl get_ticket(tid: str) -> Ticket | None {
    with mu {
        return tickets.get(tid);
    }
}

impl list_tickets(
    customer_id: str | None, status: str, assignee: str, breached: str, cap: int
) -> bytes {
    with mu {
        plain = customer_id is None and not status and not assignee and not breached;
        if plain {
            hit = inbox_cache.get(cap);
            if hit is not None and hit[0] == version {
                return hit[1];
            }
        }
        source = ticket_order if customer_id is None else tickets_by_customer.get(customer_id, []);
        found: list[str] = [];
        i = len(source) - 1;
        while i >= 0 and len(found) < cap {
            t = tickets[source[i]];
            i -= 1;
            if status and t.status != status {
                continue;
            }
            if breached and t.breached != (breached == "true") {
                continue;
            }
            if assignee {
                if assignee == "none" {
                    if t.assignee_id is not None {
                        continue;
                    }
                } elif t.assignee_id != assignee {
                    continue;
                }
            }
            found.append(summary_of(t));
        }
        out = ("{\"tickets\": [" + ", ".join(found) + "]}").encode();
        if plain {
            inbox_cache[cap] = (version, out);
        }
        return out;
    }
}

impl add_message(t: Ticket, author: User, text: str) -> Message {
    with mu {
        seq = next_message;
        next_message += 1;
        stamp = now_iso();
        m = Message(
            id=f"m{seq}", author_id=author.id, role=author.role, text=text, created_at=stamp
        );
        t.messages.append(m);
        if author.role == "agent" {
            t.agent_replied = True;
            set_state(t, "pending", t.assignee_id);
        } else {
            set_state(t, "open", t.assignee_id);
            if t.due_at is None and t.draft_status != "pending" {
                hand_off(t);
            }
        }
        touch(t, stamp);
        run_many([
            (
                "INSERT INTO messages (id, seq, ticket_id, author_id, role, text, created_at) "
                "VALUES (?, ?, ?, ?, ?, ?, ?)",
                [m.id, seq, t.id, m.author_id, m.role, m.text, m.created_at],
            ),
            save_ticket(t),
        ]);
        return m;
    }
}

impl send_draft(t: Ticket, author: User) -> Message | None {
    with mu {
        if t.draft_status != "ready" or t.draft_text is None {
            return None;
        }
        return add_message(t, author, t.draft_text);
    }
}

impl change_ticket(t: Ticket, status: str | None, set_assignee: bool, assignee_id: str | None) {
    with mu {
        was = t.status;
        set_state(
            t,
            status if status is not None else t.status,
            assignee_id if set_assignee else t.assignee_id,
        );
        if t.status == "resolved" and was != "resolved" {
            t.resolution = "human";
        }
        if t.waiting and (t.assignee_id is not None or t.status == "resolved") {
            t.waiting = False;
            waiting_ids.discard(t.id);
        }
        touch(t, now_iso());
        run_many([save_ticket(t)]);
    }
}

impl save_ticket(t: Ticket) -> tuple[str, list[any]] {
    return (
        "UPDATE tickets SET status = ?, assignee_id = ?, updated_at = ?, draft_status = ?, "
        "draft_text = ?, draft_articles = ?, draft_error = ?, draft_confidence = ?, resolution = "
        "?, due_at = ?, due_ts = ?, breached = ?, waiting = ? WHERE id = ?",
        [
            t.status,
            t.assignee_id,
            t.updated_at,
            t.draft_status,
            t.draft_text,
            json.dumps(t.draft_articles),
            t.draft_error,
            t.draft_confidence,
            t.resolution,
            t.due_at,
            t.due_ts,
            1 if t.breached else 0,
            1 if t.waiting else 0,
            t.id,
        ],
    );
}

impl set_state(t: Ticket, status: str, assignee_id: str | None) {
    if t.assignee_id is not None and t.status != "resolved" {
        loads[t.assignee_id] = loads.get(t.assignee_id, 0) - 1;
    }
    t.status = status;
    t.assignee_id = assignee_id;
    if assignee_id is not None and status != "resolved" {
        loads[assignee_id] = loads.get(assignee_id, 0) + 1;
    }
}

impl pick_agent(topic: str) -> str | None {
    best: str | None = None;
    best_load = 0;
    best_skilled = False;
    for uid in agent_order {
        u = users[uid];
        if not u.available {
            continue;
        }
        skilled = topic in u.skills;
        load = loads.get(uid, 0);
        if best is None
            or (skilled and not best_skilled)
            or (skilled == best_skilled and load < best_load)
        {
            best = uid;
            best_load = load;
            best_skilled = skilled;
        }
    }
    return best;
}

impl assign_to_person(t: Ticket) -> bool {
    if t.assignee_id is not None or t.status == "resolved" {
        t.waiting = False;
        waiting_ids.discard(t.id);
        return True;
    }
    chosen = pick_agent(t.topic);
    if chosen is None {
        t.waiting = True;
        waiting_ids.add(t.id);
        return False;
    }
    set_state(t, t.status, chosen);
    t.waiting = False;
    waiting_ids.discard(t.id);
    return True;
}

impl hand_off(t: Ticket) {
    if t.due_at is None {
        moment = time.time();
        t.due_ts = moment + float(sla_seconds.get(t.priority, 14400));
        t.due_at = iso(t.due_ts);
        watch_deadline(t);
    }
    assign_to_person(t);
    t.summary = "";
    version += 1;
}

impl drain_waiting {
    if not waiting_ids {
        return;
    }
    changed: list[tuple[str, list[any]]] = [];
    stamp = now_iso();
    for tid in sorted(waiting_ids, key=lambda (tid: str) -> int { tickets[tid].seq }) {
        t = tickets[tid];
        if not assign_to_person(t) {
            break;
        }
        touch(t, stamp);
        changed.append(save_ticket(t));
    }
    run_many(changed);
}

impl agent_json(u: User) -> dict[str, any] {
    return {
        "id": u.id,
        "username": u.username,
        "skills": list(u.skills),
        "available": u.available,
        "load": loads.get(u.id, 0),
    };
}

impl list_agents -> list[dict[str, any]] {
    with mu {
        return [agent_json(users[uid]) for uid in agent_order];
    }
}

impl set_available(uid: str, flag: bool) -> dict[str, any] | None {
    with mu {
        u = users.get(uid);
        if u is None or u.role != "agent" {
            return None;
        }
        if u.available != flag {
            u.available = flag;
            run_sql("UPDATE users SET available = ? WHERE id = ?", [1 if flag else 0, uid]);
            if flag {
                drain_waiting();
            }
        }
        return agent_json(u);
    }
}

impl settings_json -> dict[str, any] {
    with mu {
        return {
            "firstResponseSeconds": dict(sla_seconds),
            "autoResolveThreshold": auto_threshold,
            "llmTimeoutSeconds": llm_timeout,
        };
    }
}

impl change_settings(seconds: dict[str, any], threshold: any, timeout: any) -> dict[str, any] {
    with mu {
        for (name, value) in seconds.items() {
            sla_seconds[name] = value;
        }
        if threshold is not None {
            auto_threshold = threshold;
        }
        if timeout is not None {
            llm_timeout = timeout;
        }
        run_many([
            (
                "INSERT OR REPLACE INTO settings (name, value) VALUES (?, ?)",
                ["llmTimeoutSeconds", json.dumps(llm_timeout)],
            ),
            (
                "INSERT OR REPLACE INTO settings (name, value) VALUES (?, ?)",
                ["firstResponseSeconds", json.dumps(sla_seconds)],
            ),
            (
                "INSERT OR REPLACE INTO settings (name, value) VALUES (?, ?)",
                ["autoResolveThreshold", json.dumps(auto_threshold)],
            ),
        ]);
        return settings_json();
    }
}

impl watch_deadline(t: Ticket) {
    if t.breached or t.agent_replied or t.due_at is None {
        return;
    }
    with sla_cv {
        heapq.heappush(sla_heap, (t.due_ts, t.id));
        sla_cv.notify();
    }
}

impl mark_breached(tid: str) {
    with mu {
        t = tickets.get(tid);
        if t is None or t.breached or t.agent_replied or t.due_at is None {
            return;
        }
        t.breached = True;
        t.summary = "";
        version += 1;
        run_sql("UPDATE tickets SET breached = 1 WHERE id = ?", [tid]);
    }
}

impl sla_loop {
    forever {
        try {
            due: str | None = None;
            with sla_cv {
                if not sla_heap {
                    sla_cv.wait(60.0);
                } else {
                    left = sla_heap[0][0] - time.time();
                    if left > 0 {
                        sla_cv.wait(min(left, 60.0));
                    } else {
                        due = heapq.heappop(sla_heap)[1];
                    }
                }
            }
            if due is not None {
                mark_breached(due);
            }
        } except Exception as e {
            print("sla:", type(e).__name__, e, flush=True);
            time.sleep(0.5);
        }
    }
}

impl is_agent(uid: str) -> bool {
    with mu {
        u = users.get(uid);
        return u is not None and u.role == "agent";
    }
}

impl set_draft_articles(t: Ticket, ids: list[str]) {
    with mu {
        t.draft_articles = ids;
    }
}

impl finish_draft(tid: str, ok: bool, text: str, confidence: float | None, error: str) {
    with mu {
        t = tickets.get(tid);
        if t is None {
            return;
        }
        stamp = now_iso();
        changes: list[tuple[str, list[any]]] = [];
        if ok {
            t.draft_status = "ready";
            t.draft_text = text;
            t.draft_error = None;
            t.draft_confidence = confidence;
        } else {
            t.draft_status = "failed";
            t.draft_text = None;
            t.draft_error = error;
            t.draft_confidence = None;
        }
        if ok
            and confidence is not None
            and confidence >= float(auto_threshold)
            and t.due_at is None
            and not t.agent_replied
            and t.status != "resolved"
        {
            seq = next_message;
            next_message += 1;
            m = Message(
                id=f"m{seq}", author_id=None, role="assistant", text=text, created_at=stamp
            );
            t.messages.append(m);
            set_state(t, "resolved", t.assignee_id);
            t.resolution = "auto";
            changes.append((
                "INSERT INTO messages (id, seq, ticket_id, author_id, role, text, created_at) "
                "VALUES (?, ?, ?, '', ?, ?, ?)",
                [m.id, seq, t.id, m.role, m.text, m.created_at],
            ));
        } elif t.due_at is None {
            hand_off(t);
        }
        touch(t, stamp);
        changes.append(save_ticket(t));
        run_many(changes);
    }
}

impl pending_drafts -> list[str] {
    with mu {
        return [tid for tid in ticket_order if tickets[tid].draft_status == "pending"];
    }
}

impl call_seconds -> float {
    return float(llm_timeout);
}

impl rate_ticket(t: Ticket, score: int) -> str {
    with mu {
        if t.status != "resolved" {
            return "the ticket is not resolved";
        }
        if t.rating is not None {
            return "the ticket is already rated";
        }
        t.rating = score;
        t.summary = "";
        version += 1;
        run_sql("UPDATE tickets SET rating = ? WHERE id = ?", [score, t.id]);
        return "";
    }
}

impl begin_redraft(t: Ticket) -> bool {
    with mu {
        if t.draft_status == "pending" {
            return False;
        }
        t.draft_status = "pending";
        t.draft_text = None;
        t.draft_error = None;
        t.draft_confidence = None;
        touch(t, now_iso());
        run_many([save_ticket(t)]);
        return True;
    }
}

impl report_json -> dict[str, any] {
    with mu {
        held = report_cache;
        if held is not None and held[0] == version {
            return held[1];
        }
        total = 0;
        resolved = 0;
        auto = 0;
        handed = 0;
        late = 0;
        ready = 0;
        failed = 0;
        pending = 0;
        rated = 0;
        score_sum = 0;
        for t in tickets.values() {
            total += 1;
            if t.status == "resolved" {
                resolved += 1;
            }
            if t.resolution == "auto" {
                auto += 1;
            }
            if t.due_at is not None {
                handed += 1;
            }
            if t.breached {
                late += 1;
            }
            if t.draft_status == "ready" {
                ready += 1;
            } elif t.draft_status == "failed" {
                failed += 1;
            } else {
                pending += 1;
            }
            if t.rating is not None {
                rated += 1;
                score_sum += t.rating;
            }
        }
        made: dict[str, any] = {
            "tickets": total,
            "resolved": resolved,
            "autoResolved": auto,
            "deflectionRate": round(auto / total, 3) if total > 0 else 0,
            "handedOff": handed,
            "slaBreached": late,
            "drafts": {"ready": ready, "failed": failed, "pending": pending},
            "rating": {
                "count": rated,
                "average": round(score_sum / rated, 2) if rated > 0 else None,
            },
        };
        report_cache = (version, made);
        return made;
    }
}
