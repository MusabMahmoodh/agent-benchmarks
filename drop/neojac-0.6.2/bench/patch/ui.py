p='/work/app/pages/impl/events.impl.jac'; s=open(p).read()
def rep(a,b,cnt=1):
    global s
    assert s.count(a)>=1, a
    s=s.replace(a,b) if cnt==0 else s.replace(a,b,cnt)
rep('''    has working: bool = False;
''','''    has working: bool = False;
    has mode: str = "reserved";
    has queued: bool = False;
    has queue_state: str = "";
    has queue_place: int = 0;
    has quantity: int = 1;
    has limit: int = 8;
''')
rep('''            price = int(r.data["priceCents"]);
''','''            price = int(r.data["priceCents"]);
            mode = str(r.data["mode"]);
            queued = r.data["queue"] == True;
            limit = int(r.data["perUserLimit"]);
''')
rep('''    async def load_seats {
''','''    async def load_queue(join: bool) {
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
            return "You are in the waiting room, at place " + str(queue_place) + ". Keep this page open.";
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
''')
rep('''        if len(selected) == 0 {
            error = "Select at least one available seat first.";
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api("POST", "/api/events/" + id + "/holds", {"seats": selected});
''','''        if mode != "ga" and len(selected) == 0 {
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
''')
rep('''            bought: list[str] = r.data["seats"];
            order_seats = ", ".join(bought);
''','''            if mode == "ga" {
                order_seats = str(r.data["quantity"]) + " tickets";
            } else {
                bought: list[str] = r.data["seats"];
                order_seats = ", ".join(bought);
            }
''')
rep('''        if not working {
            await load_seats();
            await load_event();
        }
''','''        if not working {
            await load_seats();
            await load_event();
            if queue_state == "waiting" {
                await load_queue(False);
            }
        }
''')
rep('''        await load_event();
        await restore_hold();
        await load_seats();
    }
''','''        await load_event();
        await load_queue(True);
        await restore_hold();
        await load_seats();
    }
''')
rep('''        <p class="error" data-testid="error" role="alert">{error}</p>
''','''        <p class="muted" data-testid="queue-status">{queue_text()}</p>
        <p class="error" data-testid="error" role="alert">{error}</p>
''')
rep('''            <button type="button" data-testid="reserve" onClick={reserve}>Reserve {len(
                    selected
                )} selected</button>
''','''            {(<span class="timer">
                    <button type="button" data-testid="quantity-less" onClick={fewer}>−</button>
                    <span data-testid="quantity"> {quantity} </span>
                    <button type="button" data-testid="quantity-more" onClick={more}>+</button>
                </span>)
                if mode == "ga"
                else None}
            <button type="button" data-testid="reserve" onClick={reserve}>Reserve {quantity
                    if mode == "ga"
                    else len(selected)} {"tickets" if mode == "ga" else "selected"}</button>
''')
open(p,'w').write(s)
p='/work/app/ui/impl/client.impl.jac'; s=open(p).read()
rep('''        "invalid_seat_count": "Pick between 1 and 8 seats.",
''','''        "invalid_seat_count": "Pick between 1 and 8 seats.",
        "invalid_quantity": "Pick between 1 and 8 tickets.",
        "sold_out": "This event is sold out.",
        "limit_exceeded": "That is more tickets than one buyer may have for this event.",
        "not_admitted": "It is not your turn yet: wait in the waiting room.",
''')
open(p,'w').write(s)
