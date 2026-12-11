impl page -> JsxPage {
    has me: dict[str, any] = {};
    has ready: bool = False;
    has tickets: list[dict[str, any]] = [];
    has subject: str = "";
    has body: str = "";
    has error: str = "";
    has busy: bool = False;
    has timer: Ref[any] = Ref(None);
    has seen: Ref[str] = Ref("");

    async def load_tickets {
        r = await call("GET", "/api/tickets?limit=200");
        if r.ok {
            if r.text != seen.current {
                seen.current = r.text;
                found: any = r.data.get("tickets");
                if isinstance(found, list) {
                    tickets = found;
                }
            }
        } elif r.status != 0 {
            error = r.error;
        }
    }

    async can with entry {
        who = await whoami();
        me = who;
        ready = True;
        if who.get("role") == "customer" {
            await load_tickets();
            timer.current = setInterval(lambda { asyncio.create_task(load_tickets()); }, 4000);
        } elif len(who) > 0 {
            navigate("/inbox");
        }
    }

    can with exit {
        clearInterval(timer.current);
    }

    async def open_ticket(e: any) {
        e.preventDefault();
        busy = True;
        error = "";
        r = await call("POST", "/api/tickets", {"subject": subject, "body": body});
        busy = False;
        if r.ok {
            subject = "";
            body = "";
            await load_tickets();
        } else {
            error = r.error;
        }
    }

    def go(e: any, path: str) {
        e.preventDefault();
        navigate(path);
    }

    return <Shell me={me} ready={ready}>
        <section class="card">
            <h2>Ask for help</h2>
            {<p class="error" role="alert" data-testid="error">{error}</p> if error != "" else None}
            <form onSubmit={open_ticket}>
                <label>Subject
                    <input
                        data-testid="new-ticket-subject"
                        maxlength="200"
                        value={subject}
                        onInput={lambda (e: any) { subject = e.target.value; }}
                    /></label>
                <label>Message
                    <textarea
                        data-testid="new-ticket-body"
                        rows="5"
                        maxlength="10000"
                        value={body}
                        onInput={lambda (e: any) { body = e.target.value; }}
                    ></textarea></label>
                <button
                    type="submit"
                    data-testid="new-ticket-submit"
                    disabled={busy}
                >Open ticket</button>
            </form>
        </section>
        <section class="card">
            <h2>Your tickets</h2>
            {<p class="hint">You have no tickets yet.</p> if len(tickets) == 0 else None}
            <ul class="list" data-testid="ticket-list">
                {[
                    <li>
                        <a
                            class="row"
                            data-testid="ticket-item"
                            data-ticket-id={text_of(t.get("id"))}
                            data-status={text_of(t.get("status"))}
                            href={"/tickets/" + text_of(t.get("id"))}
                            onClick={lambda (e: any) { go(e, "/tickets/" + text_of(t.get("id"))); }}
                        >
                            <span class="subject">{text_of(t.get("subject"))}</span>
                            <span class={"status " + text_of(t.get("status"))}>
                                {text_of(t.get("status"))}
                            </span>
                            <span class="time">{when(t.get("createdAt"))}</span>
                        </a>
                    </li>
                    for t in tickets
                ]}
            </ul>
        </section>
    </Shell>;
}
