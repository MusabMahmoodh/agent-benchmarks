impl page(id: str) -> JsxPage {
    has title: str = "";
    has starts: str = "";
    has price: int = 0;
    has counts: str = "";
    has rows: list[str] = [];
    has row_seats: dict[str, list[str]] = {};
    has seat_total: int = 0;
    has status_of: dict[str, str] = {};
    has selected: list[str] = [];
    has hold_id: str = "";
    has hold_expires: float = 0.0;
    has hold_amount: int = 0;
    has remaining: str = "";
    has order_id: str = "";
    has order_seats: str = "";
    has error: str = "";
    has working: bool = False;
    has mode: str = "reserved";
    has queued: bool = False;
    has queue_state: str = "";
    has queue_place: int = 0;
    has quantity: int = 1;
    has limit: int = 8;
    has listings: list[any] = [];
    has resale_note: str = "";
    has ticker: Ref[any] = Ref(None);
    has poller: Ref[any] = Ref(None);

    def lost_session {
        clear_session();
        location.reload();
    }

    async def load_event {
        r: ApiResult = await call_api("GET", "/api/events/" + id);
        if r.status == 200 {
            title = str(r.data["name"]);
            starts = str(r.data["startsAt"]);
            price = int(r.data["priceCents"]);
            mode = str(r.data["mode"]);
            queued = r.data["queue"] == True;
            limit = int(r.data["perUserLimit"]);
            c: any = r.data["counts"];
            counts = str(c["available"])
                + " available, "
                + str(c["held"])
                + " held, "
                + str(c["sold"])
                + " sold";
        } elif r.status == 401 {
            lost_session();
        } elif r.status == 404 {
            error = "This event does not exist.";
        }
    }

    async def load_queue(join: bool) {
        if not queued {
            return;
        }
        r: ApiResult = await call_api("POST" if join else "GET", "/api/events/" + id + "/queue");
        if r.status == 200 or r.status == 201 {
            queue_state = str(r.data["state"]);
            queue_place = int(r.data["position"]);
        } elif r.status == 404 and not join {
            await load_queue(True);
        }
    }

    def queue_text -> str {
        if not queued or queue_state == "" {
            return "";
        }
        if queue_state == "waiting" {
            return "You are in the waiting room, at place "
                + str(queue_place)
                + ". Keep this page open.";
        }
        if queue_state == "admitted" {
            return "It is your turn: you can reserve now.";
        }
        return "This event is sold out.";
    }

    def more(e: any) {
        if quantity < 8 and quantity < limit {
            quantity = quantity + 1;
        }
    }

    def fewer(e: any) {
        if quantity > 1 {
            quantity = quantity - 1;
        }
    }

    async def load_seats {
        if mode == "ga" {
            return;
        }
        r: ApiResult = await call_api("GET", "/api/events/" + id + "/seats");
        if r.status == 401 {
            lost_session();
            return;
        }
        if r.status != 200 {
            return;
        }
        found: list[any] = r.data["seats"];
        fresh: dict[str, str] = {};
        for s in found {
            st = str(s["status"]);
            if st == "held" and s["mine"] == True {
                st = "mine";
            }
            fresh[str(s["id"])] = st;
        }
        if len(found) != seat_total {
            names: list[str] = [];
            grouped: dict[str, list[str]] = {};
            for s in found {
                sid = str(s["id"]);
                key = sid[:sid.rfind("-")];
                if key not in grouped {
                    grouped[key] = [];
                    names.append(key);
                }
                grouped[key].append(sid);
            }
            row_seats = grouped;
            rows = names;
            seat_total = len(found);
        }
        status_of = fresh;
        selected = [s for s in selected if fresh.get(s, "") == "available"];
    }

    async def restore_hold {
        kept: any = localStorage.getItem("drop_hold_" + id);
        if not isinstance(kept, str) or kept == "" {
            return;
        }
        r: ApiResult = await call_api("GET", "/api/holds/" + kept);
        if r.status == 200 and str(r.data["status"]) == "active" {
            hold_id = kept;
            hold_expires = float(globalThis.Date.parse(str(r.data["expiresAt"])));
            hold_amount = int(r.data["amountCents"]);
        } else {
            localStorage.removeItem("drop_hold_" + id);
        }
    }

    def forget_hold {
        localStorage.removeItem("drop_hold_" + id);
        hold_id = "";
        hold_expires = 0.0;
        remaining = "";
    }

    def tick {
        if hold_id == "" {
            if remaining != "" {
                remaining = "";
            }
            return;
        }
        left = int((hold_expires - float(globalThis.Date.now())) / 1000.0);
        if left <= 0 and not working {
            forget_hold();
            error = "The hold expired, and its seats were released.";
            return;
        }
        if left < 0 {
            left = 0;
        }
        secs = left % 60;
        remaining = str(left // 60) + ":" + ("0" if secs < 10 else "") + str(secs);
    }

    def toggle(sid: str) {
        if order_id != "" {
            order_id = "";
        }
        st = status_of.get(sid, "available");
        if st != "available" {
            if st == "held" {
                error = "Seat " + sid + " is held by another buyer.";
            } elif st == "sold" {
                error = "Seat " + sid + " is sold.";
            }
            return;
        }
        error = "";
        if sid in selected {
            selected = [s for s in selected if s != sid];
        } elif len(selected) >= 8 {
            error = "You can reserve at most 8 seats at a time.";
        } else {
            selected = selected + [sid];
        }
    }

    async def reserve(e: any) {
        if working {
            return;
        }
        if hold_id != "" {
            error = "Pay for or release the seats you hold before reserving more.";
            return;
        }
        if mode != "ga" and len(selected) == 0 {
            error = "Select at least one available seat first.";
            return;
        }
        working = True;
        error = "";
        asked: dict[str, any] = {"seats": selected};
        if mode == "ga" {
            asked = {"quantity": quantity};
        }
        r: ApiResult = await call_api("POST", "/api/events/" + id + "/holds", asked);
        if r.status == 201 {
            hold_id = str(r.data["holdId"]);
            hold_expires = float(globalThis.Date.parse(str(r.data["expiresAt"])));
            hold_amount = int(r.data["amountCents"]);
            localStorage.setItem("drop_hold_" + id, hold_id);
            order_id = "";
            selected = [];
            tick();
        } elif r.status == 401 {
            lost_session();
        } else {
            error = explain(r);
        }
        await load_seats();
        working = False;
    }

    async def pay(e: any) {
        if working {
            return;
        }
        if hold_id == "" {
            error = "Reserve seats before checking out.";
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api("POST", "/api/holds/" + hold_id + "/checkout");
        if r.status == 201 {
            if mode == "ga" {
                order_seats = str(r.data["quantity"]) + " tickets";
            } else {
                bought: list[str] = r.data["seats"];
                order_seats = ", ".join(bought);
            }
            order_id = str(r.data["orderId"]);
            forget_hold();
        } elif r.status == 401 {
            lost_session();
        } elif r.status == 410 or r.status == 404 {
            forget_hold();
            error = explain(r);
        } else {
            error = explain(r);
        }
        await load_seats();
        await load_event();
        working = False;
    }

    async def release(e: any) {
        if working or hold_id == "" {
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api("DELETE", "/api/holds/" + hold_id);
        if r.status == 204 or r.status == 410 or r.status == 404 {
            forget_hold();
        } else {
            error = explain(r);
        }
        await load_seats();
        working = False;
    }

    async def load_listings {
        r: ApiResult = await call_api("GET", "/api/events/" + id + "/listings");
        if r.status == 200 {
            found: list[any] = r.data["listings"];
            listings = found;
        }
    }

    async def buy_resale(lid: str) {
        if working {
            return;
        }
        working = True;
        error = "";
        resale_note = "";
        r: ApiResult = await call_api("POST", "/api/listings/" + lid + "/buy");
        if r.status == 201 {
            resale_note = "Bought: order " + str(r.data["orderId"]) + ". See My tickets.";
        } elif r.status == 401 {
            lost_session();
        } else {
            error = explain(r);
        }
        await load_listings();
        working = False;
    }

    async def refresh {
        if not working {
            await load_seats();
            await load_event();
            await load_listings();
            if queue_state == "waiting" {
                await load_queue(False);
            }
        }
    }

    async can with entry {
        ticker.current = setInterval(lambda { tick(); }, 250);
        poller.current = setInterval(lambda { refresh() }, 3000);
        await load_event();
        await load_queue(True);
        await restore_hold();
        await load_seats();
        await load_listings();
    }

    can with exit {
        clearInterval(ticker.current);
        clearInterval(poller.current);
    }

    return <main>
        <p><Link to="/">All events</Link></p>
        <h1>{title}</h1>
        <p class="muted">{starts} · {money(price)} per seat · {counts}</p>
        <p class="muted" data-testid="queue-status">{queue_text()}</p>
        <p class="error" data-testid="error" role="alert">{error}</p>
        <div class="actions">
            {(<span class="timer">
                <button type="button" data-testid="quantity-less" onClick={fewer}>−</button>
                <span data-testid="quantity"> {quantity} </span>
                <button type="button" data-testid="quantity-more" onClick={more}>+</button>
            </span>)
                if mode == "ga"
                else None}
            <button type="button" data-testid="reserve" onClick={reserve}>Reserve {quantity
                    if mode == "ga"
                    else len(selected)} {"tickets" if mode == "ga" else "selected"}</button>
            <span class="timer">Time left: <span data-testid="hold-timer">{remaining}</span></span>
            <button type="button" data-testid="checkout" onClick={pay}>Check out{(
                    " · " + money(hold_amount)
                )
                    if hold_id != ""
                    else ""}</button>
            <button type="button" data-testid="release" onClick={release}>Release</button>
        </div>
        {(<p class="confirmed" data-testid="order-confirmation">
                Order <strong>{order_id}</strong> confirmed for {order_seats}.
            </p>)
            if order_id != ""
            else None}
        <div class="legend">
            <span class="seat" data-status="available">free</span>
            <span class="seat selected" data-status="available">picked</span>
            <span class="seat" data-status="mine">yours</span>
            <span class="seat" data-status="held">held</span>
            <span class="seat" data-status="sold">sold</span>
        </div>
        <div class="map" data-testid="seat-map">
            {[
                <div class="row">
                    <span class="rowname">{rk}</span>
                    {[
                        <button
                            type="button"
                            data-testid="seat"
                            data-seat-id={sid}
                            data-status={status_of.get(sid, "available")}
                            class={"seat selected" if sid in selected else "seat"}
                            aria-pressed={"true" if sid in selected else "false"}
                            title={sid}
                            onClick={lambda { toggle(sid); }}
                        >{sid[sid.rfind("-") + 1:]}</button>
                        for sid in row_seats.get(rk, [])
                    ]}
                </div>
                for rk in rows
            ]}
        </div>
        {(<section class="resale-box">
            <h2>Resale</h2>
            <p class="confirmed" data-testid="resale-confirmation">{resale_note}</p>
            <ul class="events" data-testid="listing-list">
                {[
                    <li class="ticket" data-testid="listing-item">
                        <span class="when">
                            {str(l["seat"]) if l["seat"] is not None else "General admission"}
                        </span>
                        <span class="price">{money(int(l["priceCents"]))}</span>
                        <button
                            type="button"
                            data-testid="listing-buy"
                            onClick={lambda { buy_resale(str(l["listingId"])) }}
                        >Buy</button>
                    </li>
                    for l in listings
                ]}
            </ul>
        </section>)
            if len(listings) > 0 or resale_note != ""
            else None}
    </main>;
}
