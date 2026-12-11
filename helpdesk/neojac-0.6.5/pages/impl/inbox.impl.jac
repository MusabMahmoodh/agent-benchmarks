impl page -> JsxPage {
    has me: dict[str, any] = {};
    has ready: bool = False;
    has tickets: list[dict[str, any]] = [];
    has error: str = "";
    has wanted: str = "";
    has mine: bool = False;
    has loaded: bool = False;
    has timer: Ref[any] = Ref(None);
    has seen: Ref[str] = Ref("");
    has asking: Ref[bool] = Ref(False);

    staff = me.get("role") == "agent" or me.get("role") == "admin";

    async def refresh {
        if asking.current {
            return;
        }
        asking.current = True;
        path = "/api/tickets?limit=100";
        if wanted != "" {
            path += "&status=" + wanted;
        }
        if mine {
            path += "&assignee=me";
        }
        r = await call("GET", path);
        asking.current = False;
        if r.ok {
            error = "";
            loaded = True;
            if r.text != seen.current {
                seen.current = r.text;
                found: any = r.data.get("tickets");
                if isinstance(found, list) {
                    tickets = found;
                }
            }
        } else {
            error = r.error;
        }
    }

    async can with entry {
        who = await whoami();
        me = who;
        ready = True;
        if who.get("role") == "agent" or who.get("role") == "admin" {
            await refresh();
            timer.current = setInterval(lambda { asyncio.create_task(refresh()); }, 1000);
        }
    }

    can with exit {
        clearInterval(timer.current);
    }

    async def pick_status(e: any) {
        wanted = e.target.value;
        await refresh();
    }

    async def pick_mine(e: any) {
        mine = e.target.checked;
        await refresh();
    }

    def go(e: any, path: str) {
        e.preventDefault();
        navigate(path);
    }

    return <Shell me={me} ready={ready}>
        {<section class="card">
            <div class="bar">
                <h2>Inbox</h2>
                <label class="inline">Status
                    <select value={wanted} onChange={pick_status}>
                        <option value="">all</option>
                        <option value="open">open</option>
                        <option value="pending">pending</option>
                        <option value="resolved">resolved</option>
                    </select></label>
                <label class="inline"><input
                        type="checkbox"
                        checked={mine}
                        onChange={pick_mine}
                    /> assigned to me</label>
            </div>
            {<p class="error" role="alert" data-testid="error">{error}</p> if error != "" else None}
            {<p class="hint">No tickets here.</p> if loaded and len(tickets) == 0 else None}
            <ul class="list" data-testid="inbox">
                {[
                    <li>
                        <a
                            class="row"
                            data-testid="inbox-item"
                            data-ticket-id={text_of(t.get("id"))}
                            data-status={text_of(t.get("status"))}
                            data-breached={"true" if t.get("slaBreached") == True else "false"}
                            href={"/tickets/" + text_of(t.get("id"))}
                            onClick={lambda (e: any) { go(e, "/tickets/" + text_of(t.get("id"))); }}
                        >
                            <span class="subject">{text_of(t.get("subject"))}</span>
                            <span class={"status " + text_of(t.get("status"))}>
                                {text_of(t.get("status"))}
                            </span>
                            {<span class="status breached">overdue</span>
                                if t.get("slaBreached") == True
                                else None}
                            <span class="assignee">
                                {"assigned" if text_of(t.get("assigneeId")) != "" else "unassigned"}
                            </span>
                            <span class="time">{when(t.get("createdAt"))}</span>
                        </a>
                    </li>
                    for t in tickets
                ]}
            </ul>
        </section>
            if staff
            else <p class="card">The inbox is for the support team. <a
                    href="/"
                >Back to your tickets</a></p>}
    </Shell>;
}
