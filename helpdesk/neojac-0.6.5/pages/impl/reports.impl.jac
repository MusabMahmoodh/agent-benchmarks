impl number_of(held: dict[str, any], name: str) -> str {
    value: any = held.get(name);
    if isinstance(value, (int, float)) and not isinstance(value, bool) {
        return str(value);
    }
    return "";
}

impl part_of(held: dict[str, any], name: str) -> dict[str, any] {
    value: any = held.get(name);
    if isinstance(value, dict) {
        found: dict[str, any] = value;
        return found;
    }
    return {};
}

impl page -> JsxPage {
    has me: dict[str, any] = {};
    has ready: bool = False;
    has figures: dict[str, any] = {};
    has error: str = "";
    has timer: Ref[any] = Ref(None);
    has seen: Ref[str] = Ref("");
    has asking: Ref[bool] = Ref(False);

    staff = me.get("role") == "agent" or me.get("role") == "admin";
    loaded = len(figures) > 0;
    drafts = part_of(figures, "drafts");
    rating = part_of(figures, "rating");
    average = number_of(rating, "average");

    async def refresh {
        if asking.current {
            return;
        }
        asking.current = True;
        r = await call("GET", "/api/reports");
        asking.current = False;
        if r.ok {
            error = "";
            if r.text != seen.current {
                seen.current = r.text;
                figures = r.data;
            }
        } elif r.status != 0 {
            error = r.error;
        }
    }

    async can with entry {
        who = await whoami();
        me = who;
        ready = True;
        if who.get("role") == "agent" or who.get("role") == "admin" {
            await refresh();
            timer.current = setInterval(lambda { asyncio.create_task(refresh()); }, 3000);
        }
    }

    can with exit {
        clearInterval(timer.current);
    }

    return <Shell me={me} ready={ready}>
        {<section class="card">
            <h2>Reports</h2>
            {<p class="error" role="alert" data-testid="error">{error}</p> if error != "" else None}
            {<dl class="report">
                <div class="figure">
                    <dt>Tickets</dt>
                    <dd data-testid="report-tickets">{number_of(figures, "tickets")}</dd>
                </div>
                <div class="figure">
                    <dt>Resolved</dt>
                    <dd data-testid="report-resolved">{number_of(figures, "resolved")}</dd>
                </div>
                <div class="figure">
                    <dt>Resolved by the assistant</dt>
                    <dd data-testid="report-auto-resolved">{number_of(figures, "autoResolved")}</dd>
                </div>
                <div class="figure">
                    <dt>Deflection rate</dt>
                    <dd data-testid="report-deflection">{number_of(figures, "deflectionRate")}</dd>
                </div>
                <div class="figure">
                    <dt>Handed to a person</dt>
                    <dd data-testid="report-handed-off">{number_of(figures, "handedOff")}</dd>
                </div>
                <div class="figure">
                    <dt>Response time missed</dt>
                    <dd data-testid="report-breached">{number_of(figures, "slaBreached")}</dd>
                </div>
                <div class="figure">
                    <dt>Average rating ({number_of(rating, "count")} given)</dt>
                    <dd data-testid="report-rating">{average if average != "" else "0"}</dd>
                </div>
                <div class="figure">
                    <dt>Drafts ready</dt>
                    <dd data-testid="report-drafts-ready">{number_of(drafts, "ready")}</dd>
                </div>
                <div class="figure">
                    <dt>Drafts failed</dt>
                    <dd data-testid="report-drafts-failed">{number_of(drafts, "failed")}</dd>
                </div>
                <div class="figure">
                    <dt>Drafts pending</dt>
                    <dd data-testid="report-drafts-pending">{number_of(drafts, "pending")}</dd>
                </div>
            </dl>
                if loaded
                else None}
        </section>
            if staff
            else <p class="card">The reports are for the support team. <a
                    href="/"
                >Back to your tickets</a></p>}
    </Shell>;
}
