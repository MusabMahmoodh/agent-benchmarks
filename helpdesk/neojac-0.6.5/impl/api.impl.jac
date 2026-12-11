impl refuse(status: int, reason: str) -> Refusal {
    return Refusal(status=status, reason=reason);
}

impl send(status: int, data: any) -> Response {
    return Response(
        status=status,
        ctype="application/json",
        headers={"Cache-Control": "no-store"},
        body=json.dumps(data).encode(),
    );
}

impl send_raw(status: int, body: bytes) -> Response {
    return Response(
        status=status, ctype="application/json", headers={"Cache-Control": "no-store"}, body=body
    );
}

impl fail(status: int, reason: str) -> Response {
    return send(status, {"error": reason});
}

impl bearer(asked: Request) -> str {
    value = asked.headers.get("authorization", "");
    if len(value) > 7 and value[:7].lower() == "bearer " {
        return value[7:].strip();
    }
    return "";
}

impl is_admin_token(token: str) -> bool {
    return bool(store.admin_token)
        and bool(token)
        and hmac.compare_digest(token.encode(), store.admin_token.encode());
}

impl who(asked: Request) -> Caller {
    token = bearer(asked);
    if not token {
        raise refuse(401, "a bearer token is needed");
    }
    if is_admin_token(token) {
        return Caller(admin=True, token=token);
    }
    u = store.user_for_token(token);
    if u is None {
        raise refuse(401, "that token is not known");
    }
    return Caller(user=u, token=token);
}

impl agent_only(c: Caller) {
    if c.admin {
        return;
    }
    u = c.user;
    if u is None or u.role != "agent" {
        raise refuse(403, "only the support team may do that");
    }
}

impl acting_agent(c: Caller) -> store.User {
    u = c.user;
    if u is None or u.role != "agent" {
        raise refuse(403, "only an agent of the support team may do that");
    }
    return u;
}

impl fields_of(asked: Request) -> dict[str, any] {
    if not asked.body {
        return {};
    }
    try {
        parsed: any = json.loads(asked.body.decode("utf-8"));
    } except Exception {
        raise refuse(400, "the request's body is not JSON");
    }
    if not isinstance(parsed, dict) {
        raise refuse(400, "the request's body is not a JSON object");
    }
    given: dict[str, any] = parsed;
    return given;
}

impl text_field(given: dict[str, any], name: str, least: int, most: int) -> str {
    value: any = given.get(name);
    if not isinstance(value, str) {
        raise refuse(400, f"{name} is needed, as text");
    }
    found: str = value;
    if len(found) < least or len(found) > most or (least > 0 and not found.strip()) {
        raise refuse(400, f"{name} must have {least} to {most} characters");
    }
    return found;
}

impl tags_field(given: dict[str, any]) -> list[str] {
    value: any = given.get("tags");
    if not isinstance(value, list) {
        raise refuse(400, "tags must be a list of strings");
    }
    tags: list[str] = [];
    for item in value {
        if not isinstance(item, str) or len(item) > 100 {
            raise refuse(400, "tags must be a list of strings");
        }
        tags.append(item);
    }
    if len(tags) > 50 {
        raise refuse(400, "an article has at most 50 tags");
    }
    return tags;
}

impl good_username(name: str) -> bool {
    if len(name) < 3 or len(name) > 32 {
        return False;
    }
    for ch in name {
        if not (("a" <= ch and ch <= "z") or ("0" <= ch and ch <= "9") or ch == "_") {
            return False;
        }
    }
    return True;
}

impl good_email(address: str) -> bool {
    if len(address) > 254 or address.count("@") != 1 {
        return False;
    }
    for ch in address {
        if ch.isspace() or ch in "<>(),;:\"" {
            return False;
        }
    }
    (name, domain) = address.split("@");
    if not name or len(domain) < 3 or "." not in domain {
        return False;
    }
    for part in domain.split(".") {
        if not part {
            return False;
        }
    }
    return True;
}

impl session(status: int, u: store.User) -> Response {
    return send(status, {"token": store.new_session(u), "user": store.user_json(u)});
}

impl signup(asked: Request) -> Response {
    given = fields_of(asked);
    username: any = given.get("username");
    email: any = given.get("email");
    password: any = given.get("password");
    if not isinstance(username, str) or not good_username(username) {
        raise refuse(400, "a username is 3 to 32 of the characters a-z, 0-9 and _");
    }
    if not isinstance(email, str) or not good_email(email.strip()) {
        raise refuse(400, "that is not an email address");
    }
    if not isinstance(password, str) or len(password) < 8 or len(password) > 1000 {
        raise refuse(400, "a password has at least 8 characters");
    }
    try {
        u = store.sign_up(username, email.strip().lower(), password);
    } except store.Conflict {
        raise refuse(409, "that username or email is taken");
    }
    return session(201, u);
}

impl login(asked: Request) -> Response {
    given = fields_of(asked);
    username: any = given.get("username");
    password: any = given.get("password");
    if not isinstance(username, str) or not isinstance(password, str) {
        raise refuse(400, "username and password are needed");
    }
    u = store.check_login(username.strip().lower(), password);
    if u is None {
        raise refuse(401, "wrong username or password");
    }
    return session(200, u);
}

impl me(c: Caller) -> Response {
    u = c.user;
    if u is None {
        return send(200, {"user": {"id": "admin", "username": "admin", "role": "admin"}});
    }
    return send(200, {"user": store.user_json(u)});
}

impl logout(c: Caller) -> Response {
    if c.user is not None {
        store.end_session(c.token);
    }
    return send_raw(204, b"");
}

impl admin_users(c: Caller, asked: Request) -> Response {
    if not c.admin {
        raise refuse(403, "only the admin may do that");
    }
    given = fields_of(asked);
    listed: any = given.get("users");
    if not isinstance(listed, list) {
        raise refuse(400, "users must be a list");
    }
    if len(listed) > 1000 {
        raise refuse(400, "at most 1,000 accounts in one call");
    }
    entries: list[dict[str, any]] = [];
    n = 0;
    for item in listed {
        n += 1;
        if not isinstance(item, dict) {
            raise refuse(400, f"users[{n - 1}] is not an object");
        }
        username: any = item.get("username");
        token: any = item.get("token");
        role: any = item.get("role");
        email: any = item.get("email");
        password: any = item.get("password");
        if not isinstance(username, str) or not good_username(username) {
            raise refuse(
                400, f"users[{n - 1}].username must be 3 to 32 of the characters a-z, 0-9 and _"
            );
        }
        if not isinstance(token, str) or len(token) < 8 or len(token) > 512 {
            raise refuse(400, f"users[{n - 1}].token must be text of 8 to 512 characters");
        }
        if role != "customer" and role != "agent" {
            raise refuse(400, f"users[{n - 1}].role must be customer or agent");
        }
        address = "";
        if email is not None {
            if not isinstance(email, str) or not good_email(email.strip()) {
                raise refuse(400, f"users[{n - 1}].email is not an email address");
            }
            address = email.strip().lower();
        }
        secret = "";
        if password is not None {
            if not isinstance(password, str) or not password or len(password) > 1000 {
                raise refuse(400, f"users[{n - 1}].password must be text");
            }
            secret = password;
        }
        skills: list[str] = [];
        listed_skills: any = item.get("skills");
        if listed_skills is not None {
            if not isinstance(listed_skills, list) {
                raise refuse(400, f"users[{n - 1}].skills must be a list of topics");
            }
            for skill in listed_skills {
                if not isinstance(skill, str) or skill not in TOPICS {
                    raise refuse(
                        400, f"users[{n - 1}].skills must be of billing, technical, account, other"
                    );
                }
                if skill not in skills {
                    skills.append(skill);
                }
            }
        }
        available: any = item.get("available");
        if available is not None and not isinstance(available, bool) {
            raise refuse(400, f"users[{n - 1}].available must be true or false");
        }
        entries.append({
            "skills": skills if role == "agent" else [],
            "available": available is not False,
            "username": username,
            "token": token,
            "role": role,
            "email": address,
            "password": secret,
        });
    }
    return send(201, {"created": store.add_users_bulk(entries)});
}

impl create_article(asked: Request) -> Response {
    given = fields_of(asked);
    title = text_field(given, "title", 1, 200);
    body = text_field(given, "body", 1, 20000);
    tags: list[str] = [];
    if given.get("tags") is not None {
        tags = tags_field(given);
    }
    return send(201, store.article_json(store.add_article(title, body, tags)));
}

impl patch_article(aid: str, asked: Request) -> Response {
    given = fields_of(asked);
    title: str | None = None;
    body: str | None = None;
    tags: list[str] | None = None;
    if "title" in given {
        title = text_field(given, "title", 1, 200);
    }
    if "body" in given {
        body = text_field(given, "body", 1, 20000);
    }
    if "tags" in given {
        tags = tags_field(given);
    }
    a = store.change_article(aid, title, body, tags);
    if a is None {
        raise refuse(404, "no such article");
    }
    return send(200, store.article_json(a));
}

impl articles(c: Caller, method: str, parts: list[str], asked: Request) -> Response {
    agent_only(c);
    if len(parts) == 1 {
        if method == "GET" {
            return send(200, {"articles": store.list_articles()});
        }
        if method == "POST" {
            return create_article(asked);
        }
        raise refuse(405, "that method is not allowed here");
    }
    if len(parts) != 2 {
        raise refuse(404, "not found");
    }
    if method == "GET" {
        a = store.get_article(parts[1]);
        if a is None {
            raise refuse(404, "no such article");
        }
        return send(200, store.article_json(a));
    }
    if method == "PATCH" or method == "PUT" {
        return patch_article(parts[1], asked);
    }
    if method == "DELETE" {
        if not store.drop_article(parts[1]) {
            raise refuse(404, "no such article");
        }
        return send_raw(204, b"");
    }
    raise refuse(405, "that method is not allowed here");
}

impl choice_field(given: dict[str, any], name: str, allowed: list[str], otherwise: str) -> str {
    value: any = given.get(name);
    if value is None {
        return otherwise;
    }
    if not isinstance(value, str) or value not in allowed {
        raise refuse(400, f"{name} is one of " + ", ".join(allowed));
    }
    found: str = value;
    return found;
}

impl open_ticket(
    customer: store.User, subject: str, body: str, topic: str, priority: str, with_draft: bool
) -> Response {
    t = store.add_ticket(customer.id, subject, body, topic, priority);
    drafter.enqueue(t.id);
    return send(201, store.ticket_json(t, with_draft));
}

impl create_ticket(c: Caller, asked: Request) -> Response {
    u = c.user;
    if u is None or u.role != "customer" {
        raise refuse(403, "only a customer opens a ticket");
    }
    given = fields_of(asked);
    subject = text_field(given, "subject", 1, 200);
    body = text_field(given, "body", 1, 10000);
    topic = choice_field(given, "topic", TOPICS, "other");
    priority = choice_field(given, "priority", PRIORITIES, "normal");
    return open_ticket(u, subject, body, topic, priority, False);
}

impl list_tickets(c: Caller, asked: Request) -> Response {
    query = parse_qs(asked.query, keep_blank_values=False);
    status = query.get("status", [""])[-1];
    assignee = query.get("assignee", [""])[-1];
    cap_text = query.get("limit", ["50"])[-1];
    breached = query.get("breached", [""])[-1].lower();
    if breached and breached != "true" and breached != "false" {
        raise refuse(400, "breached is true or false");
    }
    if status and status not in STATUSES {
        raise refuse(400, "status is open, pending or resolved");
    }
    if not cap_text.isdigit() or len(cap_text) > 4 or int(cap_text) < 1 or int(cap_text) > 200 {
        raise refuse(400, "limit is a number from 1 to 200");
    }
    u = c.user;
    if assignee == "me" {
        assignee = u.id if u is not None and u.role == "agent" else "nobody";
    }
    owner: str | None = None;
    if u is not None and u.role == "customer" {
        owner = u.id;
    }
    return send_raw(200, store.list_tickets(owner, status, assignee, breached, int(cap_text)));
}

impl ticket_for(c: Caller, tid: str) -> store.Ticket {
    t = store.get_ticket(tid);
    u = c.user;
    if t is None or (u is not None and u.role == "customer" and t.customer_id != u.id) {
        raise refuse(404, "no such ticket");
    }
    return t;
}

impl sees_draft(c: Caller) -> bool {
    u = c.user;
    return c.admin or (u is not None and u.role == "agent");
}

impl patch_ticket(c: Caller, tid: str, asked: Request) -> Response {
    agent_only(c);
    t = ticket_for(c, tid);
    given = fields_of(asked);
    status: str | None = None;
    set_assignee = False;
    assignee: str | None = None;
    if "status" in given {
        value: any = given["status"];
        if not isinstance(value, str) or value not in STATUSES {
            raise refuse(400, "status is open, pending or resolved");
        }
        status = value;
    }
    if "assigneeId" in given {
        value2: any = given["assigneeId"];
        set_assignee = True;
        if value2 is not None {
            if not isinstance(value2, str) or not store.is_agent(value2) {
                raise refuse(400, "assigneeId must be an agent's id, or null");
            }
            assignee = value2;
        }
    }
    store.change_ticket(t, status, set_assignee, assignee);
    return send(200, store.ticket_json(t, True));
}

impl post_message(c: Caller, tid: str, asked: Request) -> Response {
    t = ticket_for(c, tid);
    u = c.user;
    if u is None {
        raise refuse(403, "the admin writes no messages: use an agent's account");
    }
    given = fields_of(asked);
    text = text_field(given, "text", 1, 10000);
    return send(201, store.message_json(store.add_message(t, u, text)));
}

impl send_draft(c: Caller, tid: str) -> Response {
    author = acting_agent(c);
    t = ticket_for(c, tid);
    m = store.send_draft(t, author);
    if m is None {
        raise refuse(409, "the draft is not ready");
    }
    return send(201, store.message_json(m));
}

impl redraft(c: Caller, tid: str) -> Response {
    agent_only(c);
    t = ticket_for(c, tid);
    if not store.begin_redraft(t) {
        raise refuse(409, "the assistant is already writing this draft");
    }
    drafter.enqueue(t.id);
    return send(202, store.ticket_json(t, True));
}

impl rate(c: Caller, tid: str, asked: Request) -> Response {
    t = ticket_for(c, tid);
    u = c.user;
    if u is None or u.id != t.customer_id {
        raise refuse(403, "only the ticket's customer rates it");
    }
    given = fields_of(asked);
    score: any = given.get("score");
    if isinstance(score, bool)
        or not isinstance(score, (int, float))
        or score != int(score)
        or score < 1
        or score > 5
    {
        raise refuse(400, "score is a whole number from 1 to 5");
    }
    reason = store.rate_ticket(t, int(score));
    if reason {
        raise refuse(409, reason);
    }
    return send(201, store.ticket_json(t, sees_draft(c)));
}

impl tickets(c: Caller, method: str, parts: list[str], asked: Request) -> Response {
    if len(parts) == 1 {
        if method == "GET" {
            return list_tickets(c, asked);
        }
        if method == "POST" {
            return create_ticket(c, asked);
        }
        raise refuse(405, "that method is not allowed here");
    }
    if len(parts) == 2 {
        if method == "GET" {
            return send(200, store.ticket_json(ticket_for(c, parts[1]), sees_draft(c)));
        }
        if method == "PATCH" {
            return patch_ticket(c, parts[1], asked);
        }
        raise refuse(405, "that method is not allowed here");
    }
    if len(parts) == 3 and method == "POST" {
        if parts[2] == "messages" {
            return post_message(c, parts[1], asked);
        }
        if parts[2] == "send-draft" {
            return send_draft(c, parts[1]);
        }
        if parts[2] == "redraft" {
            return redraft(c, parts[1]);
        }
        if parts[2] == "rating" {
            return rate(c, parts[1], asked);
        }
    }
    raise refuse(404, "not found");
}

impl sender_of(text: str) -> str {
    address = text.strip();
    a = address.rfind("<");
    b = address.rfind(">");
    if a >= 0 and b > a {
        address = address[a + 1:b];
    }
    return address.strip().lower();
}

impl inbound_email(asked: Request) -> Response {
    token = asked.headers.get("x-webhook-token", "");
    if not is_admin_token(token) {
        raise refuse(401, "the webhook token is missing or wrong");
    }
    given = fields_of(asked);
    sender: any = given.get("from");
    if not isinstance(sender, str) or not good_email(sender_of(sender)) {
        raise refuse(400, "from is not an email address");
    }
    subject = text_field(given, "subject", 1, 200);
    body = text_field(given, "text", 1, 10000);
    topic = choice_field(given, "topic", TOPICS, "other");
    priority = choice_field(given, "priority", PRIORITIES, "normal");
    customer = store.customer_for_email(sender_of(sender));
    if customer.role != "customer" {
        raise refuse(400, "that address belongs to the support team, which opens no tickets");
    }
    return open_ticket(customer, subject, body, topic, priority, True);
}

impl agents(c: Caller, method: str, parts: list[str], asked: Request) -> Response {
    agent_only(c);
    if len(parts) == 1 {
        if method != "GET" {
            raise refuse(405, "that method is not allowed here");
        }
        return send(200, {"agents": store.list_agents()});
    }
    if len(parts) != 2 {
        raise refuse(404, "not found");
    }
    if method != "PATCH" and method != "PUT" {
        raise refuse(405, "that method is not allowed here");
    }
    u = c.user;
    target = parts[1];
    if target == "me" {
        if u is None {
            raise refuse(400, "the admin is no agent: name the agent's id");
        }
        target = u.id;
    } elif u is not None and u.id != target {
        raise refuse(403, "an agent sets only their own availability");
    }
    given = fields_of(asked);
    flag: any = given.get("available");
    if not isinstance(flag, bool) {
        raise refuse(400, "available must be true or false");
    }
    changed = store.set_available(target, flag);
    if changed is None {
        raise refuse(404, "no such agent");
    }
    return send(200, changed);
}

impl settings(method: str, asked: Request) -> Response {
    if method == "GET" {
        return send(200, store.settings_json());
    }
    given = fields_of(asked);
    seconds: dict[str, any] = {};
    times: any = given.get("firstResponseSeconds");
    if times is not None {
        if not isinstance(times, dict) {
            raise refuse(400, "firstResponseSeconds is an object of low, normal and high");
        }
        for (name, value) in times.items() {
            if name not in PRIORITIES {
                raise refuse(400, "firstResponseSeconds is an object of low, normal and high");
            }
            if isinstance(value, bool)
                or not isinstance(value, (int, float))
                or not (value > 0 and value <= 315360000)
            {
                raise refuse(
                    400, f"firstResponseSeconds.{name} must be a number of seconds above 0"
                );
            }
            seconds[name] = value;
        }
    }
    threshold: any = given.get("autoResolveThreshold");
    if threshold is not None {
        if isinstance(threshold, bool)
            or not isinstance(threshold, (int, float))
            or not (threshold >= 0 and threshold <= 1)
        {
            raise refuse(400, "autoResolveThreshold must be a number from 0 to 1");
        }
    }
    timeout: any = given.get("llmTimeoutSeconds");
    if timeout is not None {
        if isinstance(timeout, bool)
            or not isinstance(timeout, (int, float))
            or not (timeout >= 5 and timeout <= 600)
        {
            raise refuse(400, "llmTimeoutSeconds must be a number from 5 to 600");
        }
    }
    return send(200, store.change_settings(seconds, threshold, timeout));
}

impl route(method: str, rest: str, asked: Request) -> Response {
    parts = [p for p in rest.split("/") if p];
    if not parts {
        raise refuse(404, "not found");
    }
    head = parts[0];
    if len(parts) == 1 and method == "POST" {
        if head == "signup" {
            return signup(asked);
        }
        if head == "login" {
            return login(asked);
        }
    }
    if head == "inbound" {
        if len(parts) == 2 and parts[1] == "email" and method == "POST" {
            return inbound_email(asked);
        }
        raise refuse(404, "not found");
    }
    c = who(asked);
    if head == "me" and len(parts) == 1 and method == "GET" {
        return me(c);
    }
    if head == "logout" and len(parts) == 1 and method == "POST" {
        return logout(c);
    }
    if head == "admin" {
        if len(parts) == 2 and parts[1] == "users" and method == "POST" {
            return admin_users(c, asked);
        }
        if not c.admin {
            raise refuse(403, "only the admin may do that");
        }
        if len(parts) == 2 and parts[1] == "settings" and (method == "GET" or method == "POST") {
            return settings(method, asked);
        }
        raise refuse(404, "not found");
    }
    if head == "agents" {
        return agents(c, method, parts, asked);
    }
    if head == "articles" {
        return articles(c, method, parts, asked);
    }
    if head == "tickets" {
        return tickets(c, method, parts, asked);
    }
    if head == "reports" and len(parts) == 1 {
        agent_only(c);
        if method != "GET" {
            raise refuse(405, "that method is not allowed here");
        }
        return send(200, store.report_json());
    }
    raise refuse(404, "not found");
}

impl answer(method: str, rest: str, asked: Request) -> Response {
    try {
        return route(method, rest, asked);
    } except Refusal as r {
        return fail(r.status, r.reason);
    } except Exception as e {
        print("api:", method, rest, type(e).__name__, e, flush=True);
        return fail(500, "the server failed to answer");
    }
}

impl healthz(asked: Request) -> Response {
    return send(200, {"ok": True});
}

impl api_get(asked: Request, rest: str) -> Response {
    return answer("GET", rest, asked);
}

impl api_post(asked: Request, rest: str) -> Response {
    return answer("POST", rest, asked);
}

impl api_patch(asked: Request, rest: str) -> Response {
    return answer("PATCH", rest, asked);
}

impl api_put(asked: Request, rest: str) -> Response {
    return answer("PUT", rest, asked);
}

impl api_delete(asked: Request, rest: str) -> Response {
    return answer("DELETE", rest, asked);
}
