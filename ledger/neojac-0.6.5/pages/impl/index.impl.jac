impl page -> JsxPage {
    has token: str = "";
    has me: str = "";
    has balance: int = 0;
    has entries: list[dict[str, any]] = [];
    has held_list: list[dict[str, any]] = [];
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
    has balances: dict[str, int] = {"USD": 0, "EUR": 0, "GBP": 0, "JPY": 0};
    has send_currency: str = "USD";
    has fx_from: str = "USD";
    has fx_to: str = "EUR";
    has fx_amount: str = "";
    has fx_to_user: str = "";
    has q_id: str = "";
    has q_from: str = "";
    has q_to: str = "";
    has q_amount: int = 0;
    has q_receive: int = 0;
    has q_deadline: float = 0.0;
    has q_key: str = "";
    has fx_busy: bool = False;
    has clock: float = 0.0;
    has st_month: str = "";
    has st_currency: str = "USD";
    has st_loaded: bool = False;
    has st_opening: int = 0;
    has st_closing: int = 0;
    has st_cur: str = "USD";
    has st_entries: list[dict[str, any]] = [];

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
            balances = r.body["balances"];
        }
        r2 = await api_call("GET", "/api/me/entries?limit=50", held, None);
        if held == token and r2.status == 200 {
            entries = r2.body["entries"];
        }
        r3 = await api_call("GET", "/api/me/held", held, None);
        if held == token and r3.status == 200 {
            held_list = r3.body["transfers"];
        }
    }

    async can with entry {
        saved: any = localStorage.getItem("ledger_token");
        if saved {
            token = str(saved);
        }
        today: any = new(Date);
        st_month = str(today.toISOString())[0:7];
        tick = 0;
        while True {
            clock = Date.now();
            if tick % 6 == 0 {
                await refresh();
            }
            tick += 1;
            await asyncio.sleep(0.25);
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
        balances = {"USD": 0, "EUR": 0, "GBP": 0, "JPY": 0};
        entries = [];
        held_list = [];
        q_id = "";
        st_loaded = False;
        st_entries = [];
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
        cur = send_currency;
        cents = to_minor(send_amount, digits_of(cur));
        if to == "" {
            error = "Enter who to send to.";
            return;
        }
        if cents < 1 {
            error = "Enter an amount in " + cur + (", like 12.50." if digits_of(cur) == 2 else ", like 1200.");
            return;
        }
        sending = True;
        error = "";
        notice = "";
        shape = to + "|" + str(cents) + "|" + cur;
        if pend_shape != shape or pend_key == "" {
            pend_key = new_key();
            pend_shape = shape;
        }
        body: dict[str, any] = {"to": to, "amount": cents, "currency": cur, "key": pend_key};
        r = await api_call("POST", "/api/transfers", token, body);
        tries = 1;
        while (r.status == 0 or r.status >= 500) and tries < 6 {
            await asyncio.sleep(0.5 * tries);
            r = await api_call("POST", "/api/transfers", token, body);
            tries += 1;
        }
        if r.status == 202 {
            notice = "Held for review: " + fmt_minor(cents, digits_of(cur)) + " " + cur + " to " + to
                + " waits for the admin's approval.";
            send_amount = "";
            pend_key = "";
            pend_shape = "";
            sending = False;
            await refresh();
            return;
        }
        if r.status == 200 or r.status == 201 {
            if cur == "USD" {
                balance = r.body["balance"];
            }
            notice = "Sent " + fmt_minor(cents, digits_of(cur)) + " " + cur + " to " + to + ".";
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
                "fraud": "Too many transfers in the last minute. Wait a little and try again.",
            }.get(code, "Transfer refused: " + code);
            if r.status == 401 {
                logout();
                error = "Your session has ended. Log in again.";
            }
        }
        sending = False;
    }

    async def get_quote(e: any) {
        e.preventDefault();
        if fx_busy {
            return;
        }
        if fx_from == fx_to {
            error = "Choose two different currencies.";
            return;
        }
        amt = to_minor(fx_amount, digits_of(fx_from));
        if amt < 1 {
            error = "Enter an amount in " + fx_from + ".";
            return;
        }
        fx_busy = True;
        error = "";
        notice = "";
        r = await api_call(
            "POST", "/api/fx/quotes", token, {"from": fx_from, "to": fx_to, "amount": amt}
        );
        fx_busy = False;
        if r.status == 201 {
            q_id = r.body["id"];
            q_from = r.body["from"];
            q_to = r.body["to"];
            q_amount = r.body["amount"];
            q_receive = r.body["receive"];
            q_deadline = Date.now() + 10000.0;
            clock = Date.now();
            q_key = new_key();
            return;
        }
        q_id = "";
        if r.status == 0 {
            error = "Could not reach the server. Try again.";
            return;
        }
        code = r.body.get("error", "error");
        error = {
            "no_rate": "There is no rate for " + fx_from + " to " + fx_to + " yet.",
            "amount_too_small": "That amount is too small to exchange.",
            "amount_too_large": "That amount is too large to exchange.",
            "invalid_amount": "That amount is not allowed.",
        }.get(code, "Quote refused: " + code);
    }

    async def confirm_fx(e: any) {
        e.preventDefault();
        if fx_busy {
            return;
        }
        if q_id == "" {
            error = "Ask for a quote first.";
            return;
        }
        who_gets = fx_to_user.strip();
        if who_gets == "" {
            who_gets = me;
        }
        fx_busy = True;
        error = "";
        notice = "";
        body: dict[str, any] = {
            "to": who_gets,
            "amount": q_amount,
            "currency": q_from,
            "key": q_key,
            "quoteId": q_id,
        };
        r = await api_call("POST", "/api/transfers", token, body);
        tries = 1;
        while (r.status == 0 or r.status >= 500) and tries < 6 {
            await asyncio.sleep(0.5 * tries);
            r = await api_call("POST", "/api/transfers", token, body);
            tries += 1;
        }
        fx_busy = False;
        if r.status == 200 or r.status == 201 {
            notice = "Exchanged " + fmt_minor(q_amount, digits_of(q_from)) + " " + q_from + " for "
                + fmt_minor(q_receive, digits_of(q_to)) + " " + q_to + ".";
            q_id = "";
            fx_amount = "";
            await refresh();
            return;
        }
        if r.status == 0 or r.status >= 500 {
            error = "Could not reach the server. Press Confirm again to retry; it will not exchange twice.";
            return;
        }
        code = r.body.get("error", "error");
        error = {
            "quote_expired": "This quote has expired. Ask for a new quote.",
            "quote_used": "This quote was already used. Ask for a new quote.",
            "unknown_quote": "This quote is not known. Ask for a new quote.",
            "insufficient_funds": "Not enough money: your " + q_from + " balance is too low.",
            "unknown_user": "There is no user called " + who_gets + ".",
            "key_reused": "This request was already used for another transfer.",
        }.get(code, "Exchange refused: " + code);
        if code in ["quote_expired", "quote_used", "unknown_quote"] {
            q_id = "";
        }
        if r.status == 401 {
            logout();
            error = "Your session has ended. Log in again.";
        }
    }

    async def open_statement(e: any) {
        e.preventDefault();
        month = st_month.strip();
        if len(month) != 7 or month[4] != "-" {
            error = "Enter a month as yyyy-mm, like 2026-01.";
            return;
        }
        error = "";
        cur = st_currency;
        r = await api_call(
            "GET", "/api/statements/" + month + "?currency=" + cur, token, None
        );
        if r.status == 200 {
            st_opening = r.body["opening"];
            st_closing = r.body["closing"];
            st_entries = r.body["entries"];
            st_cur = cur;
            st_loaded = True;
            return;
        }
        st_loaded = False;
        st_entries = [];
        if r.status == 0 {
            error = "Could not reach the server. Try again.";
        } elif r.status == 404 {
            error = "There is no statement for a month in the future.";
        } else {
            error = "Statement refused: " + r.body.get("error", "error");
        }
    }

    def secs_left -> int {
        left = q_deadline - clock;
        if left <= 0 {
            return 0;
        }
        return int(Math.ceil(left / 1000.0));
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
                    <ul class="balances">
                        <li>
                            <span data-testid="balance-USD">
                                {fmt_minor(balances.get("USD", 0), 2)}
                            </span> USD
                        </li>
                        <li>
                            <span data-testid="balance-EUR">
                                {fmt_minor(balances.get("EUR", 0), 2)}
                            </span> EUR
                        </li>
                        <li>
                            <span data-testid="balance-GBP">
                                {fmt_minor(balances.get("GBP", 0), 2)}
                            </span> GBP
                        </li>
                        <li>
                            <span data-testid="balance-JPY">
                                {fmt_minor(balances.get("JPY", 0), 0)}
                            </span> JPY
                        </li>
                    </ul>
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
                    <label for="send-currency">Currency</label>
                    <select
                        id="send-currency"
                        data-testid="send-currency"
                        value={send_currency}
                        onChange={lambda (e: any) { send_currency = e.target.value; }}
                    >
                        <option value="USD">USD</option>
                        <option value="EUR">EUR</option>
                        <option value="GBP">GBP</option>
                        <option value="JPY">JPY</option>
                    </select>
                    <label for="send-amount">Amount</label>
                    <input
                        id="send-amount"
                        data-testid="send-amount"
                        inputmode="decimal"
                        placeholder={"0" if send_currency == "JPY" else "0.00"}
                        value={send_amount}
                        onInput={lambda (e: any) { send_amount = e.target.value; }}
                    />
                    <button type="submit" data-testid="send-submit" disabled={sending}>
                        {"Sending..." if sending else "Send"}
                    </button>
                    <p class="notice">{notice}</p>
                </form>
                <form class="card" onSubmit={get_quote}>
                    <h2>Exchange</h2>
                    <div class="row2">
                        <div>
                            <label for="fx-from">From</label>
                            <select
                                id="fx-from"
                                data-testid="fx-from"
                                value={fx_from}
                                onChange={lambda (e: any) { fx_from = e.target.value; q_id = ""; }}
                            >
                                <option value="USD">USD</option>
                        <option value="EUR">EUR</option>
                        <option value="GBP">GBP</option>
                        <option value="JPY">JPY</option>
                            </select>
                        </div>
                        <div>
                            <label for="fx-to">To</label>
                            <select
                                id="fx-to"
                                data-testid="fx-to"
                                value={fx_to}
                                onChange={lambda (e: any) { fx_to = e.target.value; q_id = ""; }}
                            >
                                <option value="USD">USD</option>
                        <option value="EUR">EUR</option>
                        <option value="GBP">GBP</option>
                        <option value="JPY">JPY</option>
                            </select>
                        </div>
                    </div>
                    <label for="fx-amount">Amount (in {fx_from})</label>
                    <input
                        id="fx-amount"
                        data-testid="fx-amount"
                        inputmode="decimal"
                        value={fx_amount}
                        onInput={lambda (e: any) { fx_amount = e.target.value; }}
                    />
                    <label for="fx-to-user">Receiver (empty for your own wallet)</label>
                    <input
                        id="fx-to-user"
                        data-testid="fx-to-user"
                        value={fx_to_user}
                        onInput={lambda (e: any) { fx_to_user = e.target.value; }}
                    />
                    <button type="submit" data-testid="fx-quote" disabled={fx_busy}>Get quote</button>
                    {<div class="quote">
                        <div>
                            Receive <strong data-testid="fx-receive">
                                {fmt_minor(q_receive, digits_of(q_to))}
                            </strong> {q_to}
                        </div>
                        <div class="muted">
                            Expires in <span data-testid="fx-expires">{str(secs_left())}</span> s
                        </div>
                        <button
                            type="button"
                            data-testid="fx-confirm"
                            disabled={fx_busy}
                            onClick={confirm_fx}
                        >Confirm exchange</button>
                    </div>
                        if q_id != ""
                        else <p class="muted">Ask for a quote to see the rate.</p>}
                </form>
                <form class="card" onSubmit={open_statement}>
                    <h2>Statement</h2>
                    <div class="row2">
                        <div>
                            <label for="statement-month">Month (yyyy-mm)</label>
                            <input
                                id="statement-month"
                                data-testid="statement-month"
                                placeholder="yyyy-mm"
                                value={st_month}
                                onInput={lambda (e: any) { st_month = e.target.value; }}
                            />
                        </div>
                        <div>
                            <label for="statement-currency">Currency</label>
                            <select
                                id="statement-currency"
                                data-testid="statement-currency"
                                value={st_currency}
                                onChange={lambda (e: any) { st_currency = e.target.value; }}
                            >
                                <option value="USD">USD</option>
                        <option value="EUR">EUR</option>
                        <option value="GBP">GBP</option>
                        <option value="JPY">JPY</option>
                            </select>
                        </div>
                    </div>
                    <button type="submit" data-testid="statement-open">Show statement</button>
                    {<div>
                        <p>
                            Opening <strong data-testid="statement-opening">
                                {fmt_minor(st_opening, digits_of(st_cur))}
                            </strong> {st_cur}, closing <strong data-testid="statement-closing">
                                {fmt_minor(st_closing, digits_of(st_cur))}
                            </strong> {st_cur}
                        </p>
                        <ul class="entries">
                            {[
                                <li
                                    data-testid="statement-entry"
                                    data-transfer-id={se["transferId"]}
                                    data-amount={str(se["amount"])}
                                >
                                    <span>
                                        {fmt_minor(se["amount"], digits_of(st_cur))}
                                        {" " + str(se["counterparty"])}
                                        <div class="muted">{se["at"]}</div>
                                    </span>
                                </li>
                                for se in st_entries
                            ]}
                        </ul>
                    </div>
                        if st_loaded
                        else <p class="muted">Choose a month.</p>}
                </form>
                {<div class="card">
                    <h2>Held for review</h2>
                    <ul class="entries">
                        {[
                            <li data-testid="held-transfer" data-transfer-id={ht["id"]}>
                                <span>
                                    {fmt_minor(ht["amount"], digits_of(ht["currency"]))
                                        + " "
                                        + ht["currency"]
                                        + " to "
                                        + ht["to"]}
                                    <div class="muted">{ht["createdAt"]}</div>
                                </span>
                                <span class="muted">waiting for approval</span>
                            </li>
                            for ht in held_list
                        ]}
                    </ul>
                </div>
                    if len(held_list) > 0
                    else <span></span>}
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
                                            + fmt_minor(ent["amount"], digits_of(ent["currency"]))
                                            + " "
                                            + ent["currency"]}
                                    </span>
                                    {" deposit from "
                                        if ent["counterparty"] == "external"
                                        else (" from " if ent["amount"] > 0 else " to ")}
                                    {ent["counterparty"]}
                                    <div class="muted">{ent["at"]}</div>
                                </span>
                                <span class="muted">balance {fmt_minor(ent["balanceAfter"], digits_of(ent["currency"]))}</span>
                            </li>
                            for ent in entries
                        ]}
                    </ul>
                    <p class="muted">{"No entries yet." if len(entries) == 0 else ""}</p>
                </div>
            </div>}
    </div>;
}
