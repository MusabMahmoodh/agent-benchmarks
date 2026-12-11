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
    conn.commit();
    db = conn;
}

impl load_all {
    conn = db;
    if conn is None {
        return;
    }
    for row in conn.execute(
        "SELECT id, seq, username, email, role, pw, created_at FROM users ORDER BY seq"
    ).fetchall() {
        u = User(
            id=row[0],
            seq=row[1],
            username=row[2],
            email=row[3],
            role=row[4],
            pw=row[5],
            created_at=row[6],
        );
        users[u.id] = u;
        users_by_name[u.username] = u.id;
        if u.email {
            users_by_email[u.email] = u.id;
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
        "draft_status, draft_text, draft_articles, draft_error FROM tickets ORDER BY seq",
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
        );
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
                Message(id=row[0], author_id=row[3], role=row[4], text=row[5], created_at=row[6])
            );
        }
        next_message = max(next_message, seq + 1);
    }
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
    load_all();
    threading.Thread(target=upgrade_loop, daemon=True).start();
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

impl add_users_bulk(entries: list[dict[str, str]]) -> int {
    made = 0;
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
            );
            users[u.id] = u;
            users_by_name[username] = u.id;
            if email {
                users_by_email[email] = u.id;
            }
            tokens[h] = u.id;
            rows.append([u.id, u.seq, u.username, u.email, u.role, u.pw, u.created_at]);
            token_rows.append([h, u.id]);
            if e["password"] {
                upgrades.append((u.id, e["password"]));
            }
            made += 1;
        }
        with dbmu {
            if db is not None and rows {
                db.executemany(
                    "INSERT INTO users (id, seq, username, email, role, pw, created_at) VALUES (?, "
                    "?, ?, ?, ?, ?, ?)",
                    rows,
                );
                db.executemany(
                    "INSERT OR REPLACE INTO tokens (hash, user_id) VALUES (?, ?)", token_rows
                );
                db.commit();
            }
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
        if with_draft {
            draft = {
                "status": t.draft_status,
                "text": t.draft_text,
                "articleIds": list(t.draft_articles),
                "error": t.draft_error,
            };
        }
        return {
            "id": t.id,
            "subject": t.subject,
            "body": t.body,
            "status": t.status,
            "customerId": t.customer_id,
            "assigneeId": t.assignee_id,
            "createdAt": t.created_at,
            "updatedAt": t.updated_at,
            "messages": [message_json(m) for m in t.messages],
            "draft": draft,
        };
    }
}

impl add_ticket(customer_id: str, subject: str, body: str) -> Ticket {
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
            "created_at, updated_at, draft_status, draft_text, draft_articles, draft_error) VALUES "
            "(?, ?, ?, ?, 'open', ?, NULL, ?, ?, 'pending', NULL, '[]', NULL)",
            [t.id, t.seq, t.subject, t.body, t.customer_id, t.created_at, t.updated_at],
        );
        return t;
    }
}

impl get_ticket(tid: str) -> Ticket | None {
    with mu {
        return tickets.get(tid);
    }
}

impl list_tickets(customer_id: str | None, status: str, assignee: str, cap: int) -> bytes {
    with mu {
        plain = customer_id is None and not status and not assignee;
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
        t.status = "pending" if author.role == "agent" else "open";
        touch(t, stamp);
        with dbmu {
            if db is not None {
                db.execute(
                    "INSERT INTO messages (id, seq, ticket_id, author_id, role, text, created_at) "
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                    [m.id, seq, t.id, m.author_id, m.role, m.text, m.created_at],
                );
                db.execute(
                    "UPDATE tickets SET status = ?, updated_at = ? WHERE id = ?",
                    [t.status, t.updated_at, t.id],
                );
                db.commit();
            }
        }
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
        if status is not None {
            t.status = status;
        }
        if set_assignee {
            t.assignee_id = assignee_id;
        }
        touch(t, now_iso());
        run_sql(
            "UPDATE tickets SET status = ?, assignee_id = ?, updated_at = ? WHERE id = ?",
            [t.status, t.assignee_id, t.updated_at, t.id],
        );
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

impl finish_draft(tid: str, ok: bool, text: str, error: str) {
    with mu {
        t = tickets.get(tid);
        if t is None {
            return;
        }
        if ok {
            t.draft_status = "ready";
            t.draft_text = text;
            t.draft_error = None;
        } else {
            t.draft_status = "failed";
            t.draft_text = None;
            t.draft_error = error;
        }
        touch(t, now_iso());
        run_sql(
            "UPDATE tickets SET draft_status = ?, draft_text = ?, draft_articles = ?, draft_error "
            "= ?, updated_at = ? WHERE id = ?",
            [
                t.draft_status,
                t.draft_text,
                json.dumps(t.draft_articles),
                t.draft_error,
                t.updated_at,
                t.id,
            ],
        );
    }
}

impl pending_drafts -> list[str] {
    with mu {
        return [tid for tid in ticket_order if tickets[tid].draft_status == "pending"];
    }
}
