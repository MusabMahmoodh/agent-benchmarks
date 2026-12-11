impl page -> JsxPage {
    has atoken: str = "";
    has typed: str = "";
    has signed: bool = False;
    has error: str = "";
    has notice: str = "";
    has find_id: str = "";
    has found: dict[str, any] = {};
    has has_found: bool = False;
    has busy: bool = False;
    has rev_key: str = "";
    has rev_for: str = "";
    has drift_text: str = "";
    has problems: list[dict[str, any]] = [];
    has recon_at: str = "";
    has has_recon: bool = False;
    has held_items: list[dict[str, any]] = [];
    has deciding: str = "";

    async def load_held {
        if not signed or atoken == "" {
            return;
        }
        asked_with = atoken;
        r = await api_call("GET", "/api/admin/held", asked_with, None);
        if r.status == 200 and asked_with == atoken {
            held_items = r.body["transfers"];
        }
    }

    async can with entry {
        saved: any = localStorage.getItem("ledger_admin_token");
        if saved {
            held = str(saved);
            r = await api_call("GET", "/api/admin/reconciliation", held, None);
            if r.status == 200 {
                atoken = held;
                signed = True;
            } else {
                localStorage.removeItem("ledger_admin_token");
            }
        }
        while True {
            await load_held();
            await asyncio.sleep(2.0);
        }
    }

    async def decide(id: str, verb: str) {
        if deciding != "" {
            return;
        }
        deciding = id;
        error = "";
        notice = "";
        path = "/api/admin/transfers/" + id + "/" + verb;
        r = await api_call("POST", path, atoken, None);
        tries = 1;
        while (r.status == 0 or r.status >= 500) and tries < 6 {
            await asyncio.sleep(0.5 * tries);
            r = await api_call("POST", path, atoken, None);
            tries += 1;
        }
        deciding = "";
        if r.status == 200 {
            st = str(r.body.get("status", ""));
            if st == "done" {
                notice = "Approved " + id + ": the money moved.";
            } elif st == "failed" {
                notice = "Approved " + id + ", but the sender's balance is now too low: it failed.";
            } else {
                notice = "Rejected " + id + ".";
            }
        } elif r.status == 409 {
            error = "Transfer " + id + " is no longer held.";
        } elif r.status == 0 or r.status >= 500 {
            error = "Could not reach the server. Try again.";
        } else {
            error = "Refused: " + r.body.get("error", "error");
        }
        await load_held();
    }

    async def login(e: any) {
        e.preventDefault();
        held = typed.strip();
        if held == "" {
            error = "Enter the admin token.";
            return;
        }
        r = await api_call("GET", "/api/admin/reconciliation", held, None);
        if r.status == 200 {
            atoken = held;
            signed = True;
            typed = "";
            error = "";
            localStorage.setItem("ledger_admin_token", held);
            await load_held();
        } elif r.status == 0 {
            error = "Could not reach the server. Try again.";
        } else {
            error = "That is not the admin token.";
        }
    }

    def logout {
        localStorage.removeItem("ledger_admin_token");
        atoken = "";
        signed = False;
        has_found = False;
        has_recon = False;
        held_items = [];
        error = "";
        notice = "";
    }

    async def find(e: any) {
        e.preventDefault();
        id = find_id.strip();
        if id == "" {
            error = "Enter a transfer id.";
            return;
        }
        error = "";
        notice = "";
        r = await api_call("GET", "/api/transfers/" + id, atoken, None);
        if r.status == 200 {
            found = r.body;
            has_found = True;
            return;
        }
        has_found = False;
        if r.status == 0 {
            error = "Could not reach the server. Try again.";
        } elif r.status == 404 {
            error = "There is no transfer " + id + ".";
        } else {
            error = "Lookup refused: " + r.body.get("error", "error");
        }
    }

    async def reverse(e: any) {
        e.preventDefault();
        if busy or not has_found {
            return;
        }
        id = str(found["id"]);
        if rev_for != id or rev_key == "" {
            rev_key = new_key();
            rev_for = id;
        }
        busy = True;
        error = "";
        notice = "";
        path = "/api/admin/transfers/" + id + "/reverse";
        body: dict[str, any] = {"key": rev_key};
        r = await api_call("POST", path, atoken, body);
        tries = 1;
        while (r.status == 0 or r.status >= 500) and tries < 6 {
            await asyncio.sleep(0.5 * tries);
            r = await api_call("POST", path, atoken, body);
            tries += 1;
        }
        busy = False;
        if r.status == 200 or r.status == 201 {
            found = r.body["transfer"];
            notice = "Reversed by " + str(r.body["reversal"]["id"]) + ".";
            rev_key = "";
            rev_for = "";
            return;
        }
        if r.status == 0 or r.status >= 500 {
            error = "Could not reach the server. Press Reverse again to retry.";
            return;
        }
        rev_key = "";
        rev_for = "";
        code = r.body.get("error", "error");
        error = {
            "already_reversed": "This transfer was already reversed.",
            "insufficient_funds": "The receiver's balance is now too low to reverse it.",
            "cannot_reverse_a_reversal": "A reversal cannot be reversed.",
        }.get(code, "Reversal refused: " + code);
        r2 = await api_call("GET", "/api/transfers/" + id, atoken, None);
        if r2.status == 200 {
            found = r2.body;
        }
    }

    async def approve_click(e: any) {
        e.preventDefault();
        await decide(str(e.target.closest("button").getAttribute("data-id")), "approve");
    }

    async def reject_click(e: any) {
        e.preventDefault();
        await decide(str(e.target.closest("button").getAttribute("data-id")), "reject");
    }

    async def reconcile(e: any) {
        e.preventDefault();
        if busy {
            return;
        }
        busy = True;
        error = "";
        r = await api_call("POST", "/api/admin/reconciliation", atoken, None);
        busy = False;
        if r.status == 200 {
            d: dict[str, any] = r.body["drift"];
            parts: list[str] = [];
            for cur in ["USD", "EUR", "GBP", "JPY"] {
                parts.append(cur + " " + str(d.get(cur, 0)));
            }
            drift_text = ", ".join(parts);
            problems = r.body["problems"];
            recon_at = r.body["at"];
            has_recon = True;
        } elif r.status == 0 {
            error = "Could not reach the server. Try again.";
        } else {
            error = "Reconciliation refused: " + r.body.get("error", "error");
        }
    }

    return <div>
        <div class="top"><h1>Ledger admin</h1></div>
        <p class="error" data-testid="error" role="alert">{error}</p>
        <p class="notice">{notice}</p>
        {<form class="card" onSubmit={login}>
            <h2>Sign in</h2>
            <label for="admin-token">Admin token</label>
            <input
                id="admin-token"
                type="password"
                data-testid="admin-token"
                value={typed}
                onInput={lambda (e: any) { typed = e.target.value; }}
            />
            <button type="submit" data-testid="admin-login">Sign in</button>
        </form>
            if not signed
            else <div>
                <div class="card top">
                    <div>Signed in as admin</div>
                    <button class="link" onClick={logout}>Sign out</button>
                </div>
                <form class="card" onSubmit={find}>
                    <h2>Transfer</h2>
                    <label for="admin-transfer-id">Transfer id</label>
                    <input
                        id="admin-transfer-id"
                        data-testid="admin-transfer-id"
                        value={find_id}
                        onInput={lambda (e: any) { find_id = e.target.value; }}
                    />
                    <button type="submit" data-testid="admin-find">Find</button>
                    {<div
                        data-testid="admin-transfer"
                        data-status={str(found.get("status", ""))}
                        data-transfer-id={str(found.get("id", ""))}
                    >
                        <table class="admin">
                            <tr><td>Id</td><td>{str(found.get("id", ""))}</td></tr>
                            <tr><td>From</td><td>{str(found.get("from", ""))}</td></tr>
                            <tr><td>To</td><td>{str(found.get("to", ""))}</td></tr>
                            <tr>
                                <td>Amount</td>
                                <td>
                                    {str(found.get("amount", ""))
                                        + " "
                                        + str(found.get("currency", ""))
                                        + " (minor units)"}
                                </td>
                            </tr>
                            <tr><td>Status</td><td>{str(found.get("status", ""))}</td></tr>
                            <tr><td>Created</td><td>{str(found.get("createdAt", ""))}</td></tr>
                        </table>
                        <button
                            type="button"
                            data-testid="admin-reverse"
                            disabled={busy}
                            onClick={reverse}
                        >Reverse</button>
                    </div>
                        if has_found
                        else <p class="muted">Find a transfer by its id.</p>}
                </form>
                <div class="card">
                    <h2>Held transfers</h2>
                    <ul class="entries">
                        {[
                            <li data-testid="admin-held-item" data-transfer-id={str(hi["id"])}>
                                <span>
                                    {str(hi["amount"]) + " " + str(hi["currency"]) + " (minor units) from "
                                        + str(hi["from"]) + " to " + str(hi["to"])}
                                    <div class="muted">{str(hi["id"]) + ", " + str(hi["createdAt"])}</div>
                                </span>
                                <span>
                                    <button
                                        type="button"
                                        data-testid="admin-approve"
                                        data-id={str(hi["id"])}
                                        disabled={deciding != ""}
                                        onClick={approve_click}
                                    >Approve</button>
                                    <button
                                        type="button"
                                        data-testid="admin-reject"
                                        data-id={str(hi["id"])}
                                        disabled={deciding != ""}
                                        onClick={reject_click}
                                    >Reject</button>
                                </span>
                            </li>
                            for hi in held_items
                        ]}
                    </ul>
                    <p class="muted">{"No transfers are held." if len(held_items) == 0 else ""}</p>
                </div>
                <div class="card">
                    <h2>Reconciliation</h2>
                    <button data-testid="admin-reconcile" disabled={busy} onClick={reconcile}>
                        Run a check now
                    </button>
                    {<div>
                        <p class="muted">Checked at {recon_at}</p>
                        <p>Drift: <span data-testid="admin-drift">{drift_text}</span></p>
                        <ul data-testid="admin-problems">
                            {[<li>{JSON.stringify(p)}</li> for p in problems]}
                        </ul>
                    </div>
                        if has_recon
                        else <p class="muted">No check run from this page yet.</p>}
                </div>
            </div>}
    </div>;
}
