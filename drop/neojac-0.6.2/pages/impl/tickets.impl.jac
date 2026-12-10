impl page -> JsxPage {
    has tickets: list[any] = [];
    has names: dict[str, str] = {};
    has caps: dict[str, int] = {};
    has prices: dict[str, str] = {};
    has loaded: bool = False;
    has error: str = "";
    has working: bool = False;

    async def load {
        r: ApiResult = await call_api("GET", "/api/me/tickets");
        if r.status == 401 {
            clear_session();
            location.reload();
            return;
        }
        if r.status != 200 {
            error = "Your tickets could not be loaded. Reload the page to try again.";
            return;
        }
        found: list[any] = r.data["tickets"];
        known: dict[str, str] = dict(names);
        limits: dict[str, int] = dict(caps);
        for t in found {
            eid = str(t["eventId"]);
            if eid not in known {
                ev: ApiResult = await call_api("GET", "/api/events/" + eid);
                if ev.status == 200 {
                    known[eid] = str(ev.data["name"]);
                    limits[eid] = int(ev.data["resaleCapPercent"]);
                } else {
                    known[eid] = "Event " + eid;
                    limits[eid] = 120;
                }
            }
        }
        names = known;
        caps = limits;
        tickets = found;
        loaded = True;
    }

    def cap_of(t: any) -> int {
        return int(int(t["faceCents"]) * caps.get(str(t["eventId"]), 120) / 100);
    }

    async def sell(t: any) {
        if working {
            return;
        }
        tid = str(t["ticketId"]);
        typed = prices.get(tid, "");
        amount = globalThis.Math.round(globalThis.Number(typed) * 100);
        if typed == "" or globalThis.Number.isNaN(amount) or amount < 1 {
            error = "Type the price you ask for the ticket, in dollars.";
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api(
            "POST", "/api/tickets/" + tid + "/listings", {"priceCents": int(amount)}
        );
        if r.status != 201 {
            error = explain(r);
        }
        await load();
        working = False;
    }

    async def withdraw(t: any) {
        if working {
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api("DELETE", "/api/listings/" + str(t["listingId"]));
        if r.status != 204 {
            error = explain(r);
        }
        await load();
        working = False;
    }

    async can with entry {
        await load();
    }

    return <main>
        <p><Link to="/">All events</Link></p>
        <h1>My tickets</h1>
        <p class="error" data-testid="error" role="alert">{error}</p>
        {(<p class="muted">You have no tickets yet.</p>) if loaded and len(tickets) == 0 else None}
        <ul class="events" data-testid="ticket-list">
            {[
                <li class="ticket" data-testid="ticket-item" data-ticket-id={str(t["ticketId"])}>
                    <span class="name">
                        <Link to={"/events/" + str(t["eventId"])}>
                            {names.get(str(t["eventId"]), "")}
                        </Link>
                    </span>
                    <span class="when">
                        {str(t["seat"]) if t["seat"] is not None else "General admission"}
                    </span>
                    {(<span class="resale">
                        <span class="muted">Listed for resale </span>
                        <button
                            type="button"
                            data-testid="ticket-withdraw"
                            onClick={lambda { withdraw(t) }}
                        >Withdraw</button>
                    </span>)
                        if str(t["status"]) == "listed"
                        else (<span class="resale">
                            <label>Price ($, at most {money(cap_of(t))[1:]}) <input
                                    data-testid="ticket-price"
                                    inputmode="decimal"
                                    size={8}
                                    value={prices.get(str(t["ticketId"]), "")}
                                    onInput={lambda (e: any) {
                                        fresh: dict[str, str] = dict(prices);
                                        fresh[str(t["ticketId"])] = e.target.value;
                                        prices = fresh;
                                    }}
                                /></label>
                            <button
                                type="button"
                                data-testid="ticket-sell"
                                onClick={lambda { sell(t) }}
                            >List for resale</button>
                        </span>)}
                </li>
                for t in tickets
            ]}
        </ul>
    </main>;
}
