impl draft_of(t: dict[str, any]) -> dict[str, any] {
    held: any = t.get("draft");
    if isinstance(held, dict) {
        found: dict[str, any] = held;
        return found;
    }
    return {};
}

impl messages_of(t: dict[str, any]) -> list[dict[str, any]] {
    held: any = t.get("messages");
    if isinstance(held, list) {
        found: list[dict[str, any]] = held;
        return found;
    }
    return [];
}

impl page(id: str) -> JsxPage {
    has me: dict[str, any] = {};
    has ready: bool = False;
    has ticket: dict[str, any] = {};
    has gone: bool = False;
    has reply: str = "";
    has error: str = "";
    has busy: bool = False;
    has score: str = "";
    has timer: Ref[any] = Ref(None);
    has seen: Ref[str] = Ref("");
    has asking: Ref[bool] = Ref(False);

    agent = me.get("role") == "agent";
    staff = me.get("role") == "agent" or me.get("role") == "admin";
    loaded = len(ticket) > 0;
    draft = draft_of(ticket);
    draft_status = text_of(draft.get("status"));
    assignee = text_of(ticket.get("assigneeId"));
    assignee_name = text_of(ticket.get("assigneeUsername"));
    breached = ticket.get("slaBreached") == True;
    due = text_of(ticket.get("firstResponseDueAt"));
    customer = me.get("role") == "customer";
    resolved = ticket.get("status") == "resolved";
    held_rating: any = ticket.get("rating");
    rated = isinstance(held_rating, (int, float));

    async def refresh {
        if asking.current {
            return;
        }
        asking.current = True;
        r = await call("GET", "/api/tickets/" + id);
        asking.current = False;
        if r.ok {
            gone = False;
            if r.text != seen.current {
                seen.current = r.text;
                ticket = r.data;
            }
        } elif r.status == 404 {
            gone = True;
        } elif r.status != 0 {
            error = r.error;
        }
    }

    async can with entry {
        who = await whoami();
        me = who;
        ready = True;
        if len(who) > 0 {
            await refresh();
            timer.current = setInterval(lambda { asyncio.create_task(refresh()); }, 1000);
        }
    }

    can with exit {
        clearInterval(timer.current);
    }

    async def act(method: str, path: str, fields: dict[str, any] | None) -> bool {
        busy = True;
        error = "";
        r = await call(method, path, fields);
        busy = False;
        if not r.ok {
            error = r.error;
            return False;
        }
        await refresh();
        return True;
    }

    async def send_reply(e: any) {
        e.preventDefault();
        if await act("POST", "/api/tickets/" + id + "/messages", {"text": reply}) {
            reply = "";
        }
    }

    async def send_rating(e: any) {
        e.preventDefault();
        if await act("POST", "/api/tickets/" + id + "/rating", {"score": parseFloat(score)}) {
            score = "";
        }
    }

    async def redraft {
        await act("POST", "/api/tickets/" + id + "/redraft", None);
    }

    async def send_draft {
        await act("POST", "/api/tickets/" + id + "/send-draft", None);
    }

    async def use_draft {
        reply = text_of(draft.get("text"));
    }

    async def set_status(e: any) {
        await act("PATCH", "/api/tickets/" + id, {"status": e.target.value});
    }

    async def assign_me {
        await act("PATCH", "/api/tickets/" + id, {"assigneeId": me.get("id")});
    }

    async def unassign {
        await act("PATCH", "/api/tickets/" + id, {"assigneeId": JsNull});
    }

    return <Shell me={me} ready={ready}>
        {<p class="error" role="alert" data-testid="error">{error}</p> if error != "" else None}
        {<p class="card">There is no such ticket. <a href="/">Back</a></p> if gone else None}
        {<article class="card ticket">
            <h2 data-testid="ticket-subject">{text_of(ticket.get("subject"))}</h2>
            <p class="meta">
                <span class={"status " + text_of(ticket.get("status"))} data-testid="ticket-status">
                    {text_of(ticket.get("status"))}
                </span>
                <span>opened {when(ticket.get("createdAt"))}</span>
                {<span>
                    {("assigned to " + ("you" if assignee == text_of(me.get("id")) else assignee))
                        if assignee != ""
                        else "unassigned"}
                </span>
                    if not staff
                    else None}
                {<span>topic <b data-testid="ticket-topic">{text_of(ticket.get("topic"))}</b></span>
                    if staff
                    else None}
                {<span>priority <b data-testid="ticket-priority">
                        {text_of(ticket.get("priority"))}
                    </b></span>
                    if staff
                    else None}
                {<span>assigned to <b data-testid="ticket-assignee">
                        {(assignee_name if assignee_name != "" else assignee)
                            if assignee != ""
                            else "nobody"}
                    </b></span>
                    if staff
                    else None}
                {<span
                    class={"sla breached" if breached else "sla"}
                    data-testid="sla"
                    data-breached={"true" if breached else "false"}
                >
                    {"first response overdue since " + when(due)
                        if breached
                        else (
                            "first response due " + when(due)
                                if due != ""
                                else "no person needed yet"
                        )}
                </span>
                    if staff
                    else None}
            </p>
            <div class="first">
                <span class="by">customer</span>
                <p class="text" data-testid="ticket-body">{text_of(ticket.get("body"))}</p>
            </div>
            <ol class="thread">
                {[
                    <li
                        class={"message " + text_of(m.get("role"))}
                        data-testid="message"
                        data-message-id={text_of(m.get("id"))}
                    >
                        <span class="by">{text_of(m.get("role"))}</span>
                        <p class="text">{text_of(m.get("text"))}</p>
                        <span class="time">{when(m.get("createdAt"))}</span>
                    </li>
                    for m in messages_of(ticket)
                ]}
            </ol>
            {<section
                class={"draft " + draft_status}
                data-testid="draft"
                data-status={draft_status}
            >
                <h3>The assistant's draft <span class="pill">{draft_status}</span></h3>
                <p class="text">
                    {text_of(draft.get("text"))
                        if draft_status == "ready"
                        else (
                            "The assistant is writing a draft…"
                                if draft_status == "pending"
                                else text_of(draft.get("error"))
                        )}
                </p>
                <div class="bar">
                    <button
                        type="button"
                        data-testid="send-draft"
                        disabled={draft_status != "ready" or busy}
                        onClick={send_draft}
                    >Send draft</button>
                    <button
                        type="button"
                        class="quiet"
                        disabled={draft_status != "ready"}
                        onClick={use_draft}
                    >Edit before sending</button>
                    <button
                        type="button"
                        class="quiet"
                        data-testid="redraft"
                        disabled={draft_status == "pending" or busy}
                        onClick={redraft}
                    >Ask the assistant again</button>
                </div>
            </section>
                if agent and len(draft) > 0
                else None}
            {<form class="rating bar" onSubmit={send_rating}>
                <label class="inline">How did we do? (1 to 5)
                    <input
                        type="number"
                        min="1"
                        max="5"
                        step="1"
                        required
                        data-testid="rating-input"
                        value={score}
                        onInput={lambda (e: any) { score = e.target.value; }}
                    /></label>
                <button type="submit" data-testid="rating-submit" disabled={busy}>Rate</button>
            </form>
                if customer and resolved and not rated
                else None}
            {<p class="hint">Rating: <b data-testid="ticket-rating">{str(held_rating)}</b> of 5</p>
                if rated
                else None}
            <form class="reply" onSubmit={send_reply}>
                <label>Your reply
                    <textarea
                        data-testid="reply-input"
                        rows="4"
                        maxlength="10000"
                        value={reply}
                        onInput={lambda (e: any) { reply = e.target.value; }}
                    ></textarea></label>
                <button type="submit" data-testid="reply-submit" disabled={busy}>Send reply</button>
            </form>
            {<div class="bar controls">
                <label class="inline">Status
                    <select value={text_of(ticket.get("status"))} onChange={set_status}>
                        <option value="open">open</option>
                        <option value="pending">pending</option>
                        <option value="resolved">resolved</option>
                    </select></label>
                {<button type="button" class="quiet" onClick={assign_me}>Assign to me</button>
                    if agent and assignee != text_of(me.get("id"))
                    else None}
                {<button type="button" class="quiet" onClick={unassign}>Unassign</button>
                    if assignee != ""
                    else None}
            </div>
                if staff
                else None}
        </article>
            if loaded and not gone
            else None}
    </Shell>;
}
