impl page -> JsxPage {
    has token: str = "";
    has me: str = "";
    has balance: int = 0;
    has entries: list[dict[str, any]] = [];
    has error: str = "";
    has notice: str = "";
    has su_user: str = "";
    has su_pass: str = "";
    has li_user: str = "";
    has li_pass: str = "";
    has send_to: str = "";
    has send_amount: str = "";
    has sending: bool = False;
    has pend_key: str = "";
    has pend_shape: str = "";

    async def refresh {
        if token == "" {
            return;
        }
        held = token;
        r = await api_call("GET", "/api/me", held, None);
        if held != token {
            return;
        }
        if r.status == 401 {
            localStorage.removeItem("ledger_token");
            token = "";
            me = "";
            return;
        }
        if r.status == 200 {
            me = r.body["user"]["username"];
            balance = r.body["balances"]["USD"];
        }
        r2 = await api_call("GET", "/api/me/entries?limit=50", held, None);
        if held == token and r2.status == 200 {
            entries = r2.body["entries"];
        }
    }

    async can with entry {
        saved: any = localStorage.getItem("ledger_token");
        if saved {
            token = str(saved);
        }
        while True {
            await refresh();
            await asyncio.sleep(1.5);
        }
    }

    async def signed_in(r: Reply) {
        if r.status == 200 or r.status == 201 {
            token = r.body["token"];
            me = r.body["user"]["username"];
            localStorage.setItem("ledger_token", token);
            error = "";
            notice = "";
            su_pass = "";
            li_pass = "";
            await refresh();
        } elif r.status == 0 {
            error = "Could not reach the server. Try again.";
        } else {
            code = r.body.get("error", "error");
            error = {
                "invalid_username": "Usernames are 3 to 32 characters: a-z, 0-9 and _.",
                "invalid_password": "Passwords need at least 8 characters.",
                "username_taken": "That username is taken.",
                "invalid_credentials": "Wrong username or password.",
            }.get(code, "Request failed: " + code);
        }
    }

    async def signup(e: any) {
        e.preventDefault();
        r = await api_call(
            "POST", "/api/signup", "", {"username": su_user.strip(), "password": su_pass}
        );
        await signed_in(r);
    }

    async def login(e: any) {
        e.preventDefault();
        r = await api_call(
            "POST", "/api/login", "", {"username": li_user.strip(), "password": li_pass}
        );
        await signed_in(r);
    }

    def logout {
        held = token;
        localStorage.removeItem("ledger_token");
        token = "";
        me = "";
        balance = 0;
        entries = [];
        error = "";
        notice = "";
        pend_key = "";
        pend_shape = "";
    }

    async def send(e: any) {
        e.preventDefault();
        if sending {
            return;
        }
        to = send_to.strip();
        cents = to_cents(send_amount);
        if to == "" {
            error = "Enter who to send to.";
            return;
        }
        if cents < 1 {
            error = "Enter an amount in dollars, like 12.50.";
            return;
        }
        sending = True;
        error = "";
        notice = "";
        shape = to + "|" + str(cents);
        if pend_shape != shape or pend_key == "" {
            pend_key = new_key();
            pend_shape = shape;
        }
        body: dict[str, any] = {"to": to, "amount": cents, "currency": "USD", "key": pend_key};
        r = await api_call("POST", "/api/transfers", token, body);
        tries = 1;
        while (r.status == 0 or r.status >= 500) and tries < 6 {
            await asyncio.sleep(0.5 * tries);
            r = await api_call("POST", "/api/transfers", token, body);
            tries += 1;
        }
        if r.status == 200 or r.status == 201 {
            balance = r.body["balance"];
            notice = "Sent " + dollars(cents) + " USD to " + to + ".";
            send_amount = "";
            pend_key = "";
            pend_shape = "";
            sending = False;
            await refresh();
            return;
        }
        if r.status == 0 or r.status >= 500 {
            error = "Could not reach the server. Press Send again to retry; it will not send twice.";
        } else {
            pend_key = "";
            pend_shape = "";
            code = r.body.get("error", "error");
            error = {
                "insufficient_funds": "Not enough money: your balance is too low.",
                "unknown_user": "There is no user called " + to + ".",
                "cannot_send_to_yourself": "You cannot send money to yourself.",
                "invalid_amount": "That amount is not allowed.",
                "key_reused": "This request was already used for another transfer.",
                "unauthorized": "Your session has ended. Log in again.",
            }.get(code, "Transfer refused: " + code);
            if r.status == 401 {
                logout();
                error = "Your session has ended. Log in again.";
            }
        }
        sending = False;
    }

    return <div>
        <div class="top"><h1>Ledger</h1></div>
        <p class="error" data-testid="error" role="alert">{error}</p>
        {<div class="row">
            <form class="card" onSubmit={signup}>
                <h2>Sign up</h2>
                <label for="su-user">Username</label>
                <input
                    id="su-user"
                    data-testid="signup-username"
                    autocomplete="username"
                    value={su_user}
                    onInput={lambda (e: any) { su_user = e.target.value; }}
                />
                <label for="su-pass">Password</label>
                <input
                    id="su-pass"
                    type="password"
                    data-testid="signup-password"
                    autocomplete="new-password"
                    value={su_pass}
                    onInput={lambda (e: any) { su_pass = e.target.value; }}
                />
                <button type="submit" data-testid="signup-submit">Create account</button>
            </form>
            <form class="card" onSubmit={login}>
                <h2>Log in</h2>
                <label for="li-user">Username</label>
                <input
                    id="li-user"
                    data-testid="login-username"
                    autocomplete="username"
                    value={li_user}
                    onInput={lambda (e: any) { li_user = e.target.value; }}
                />
                <label for="li-pass">Password</label>
                <input
                    id="li-pass"
                    type="password"
                    data-testid="login-password"
                    autocomplete="current-password"
                    value={li_pass}
                    onInput={lambda (e: any) { li_pass = e.target.value; }}
                />
                <button type="submit" data-testid="login-submit">Log in</button>
            </form>
        </div>
            if token == ""
            else <div>
                <div class="card top">
                    <div>Signed in as <strong data-testid="current-user">{me}</strong></div>
                    <button class="link" data-testid="logout" onClick={logout}>Log out</button>
                </div>
                <div class="card">
                    <div class="muted">Balance</div>
                    <div class="balance"><span data-testid="balance">
                            {dollars(balance)}
                        </span> USD</div>
                </div>
                <form class="card" onSubmit={send}>
                    <h2>Send money</h2>
                    <label for="send-to">To (username)</label>
                    <input
                        id="send-to"
                        data-testid="send-to"
                        value={send_to}
                        onInput={lambda (e: any) { send_to = e.target.value; }}
                    />
                    <label for="send-amount">Amount (USD)</label>
                    <input
                        id="send-amount"
                        data-testid="send-amount"
                        inputmode="decimal"
                        placeholder="0.00"
                        value={send_amount}
                        onInput={lambda (e: any) { send_amount = e.target.value; }}
                    />
                    <button type="submit" data-testid="send-submit" disabled={sending}>
                        {"Sending..." if sending else "Send"}
                    </button>
                    <p class="notice">{notice}</p>
                </form>
                <div class="card">
                    <h2>History</h2>
                    <ul class="entries">
                        {[
                            <li
                                data-testid="entry"
                                data-transfer-id={ent["transferId"]}
                                data-amount={str(ent["amount"])}
                                data-balance-after={str(ent["balanceAfter"])}
                            >
                                <span>
                                    <span class={"amt-in" if ent["amount"] > 0 else "amt-out"}>
                                        {("+" if ent["amount"] > 0 else "")
                                            + dollars(ent["amount"])}
                                    </span>
                                    {" deposit from "
                                        if ent["counterparty"] == "external"
                                        else (" from " if ent["amount"] > 0 else " to ")}
                                    {ent["counterparty"]}
                                    <div class="muted">{ent["at"]}</div>
                                </span>
                                <span class="muted">balance {dollars(ent["balanceAfter"])}</span>
                            </li>
                            for ent in entries
                        ]}
                    </ul>
                    <p class="muted">{"No entries yet." if len(entries) == 0 else ""}</p>
                </div>
            </div>}
    </div>;
}
