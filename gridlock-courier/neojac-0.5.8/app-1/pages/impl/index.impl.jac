impl seed_from_url -> int {
    query = str(js_global("location").search);
    for part in query.lstrip("?").split("&") {
        if part.startswith("seed=") {
            text = str(js_global("decodeURIComponent")(part[5:])).strip();
            if new(js_global("RegExp"), "^-?[0-9]+$").test(text) {
                value = 0;
                for ch in text.lstrip("-") {
                    value = (value * 10 + int(ch)) % 2147483647;
                }
                return -value if text.startswith("-") else value;
            }
        }
    }
    return int(Math.floor(Math.random() * 1000000000.0)) + 1;
}

impl name_ok(name: str) -> bool {
    return bool(new(js_global("RegExp"), NAME_RULE).test(name));
}

impl page -> JsxPage {
    has user: str = "";
    has best: str = "";
    has rows: list[Row] = [];
    has error: str = "";
    has busy: bool = False;
    has su_name: str = "";
    has su_pass: str = "";
    has li_name: str = "";
    has li_pass: str = "";
    has menu_open: bool = True;

    async def load_best {
        if user == "" {
            best = "";
            return;
        }
        try {
            b = await my_best();
            best = "none" if b < 0 else str(b);
        } except RemoteError as e {
            best = "";
            who = await signed_in_as();
            user = who;
        }
    }

    async def load_board {
        try {
            rows = await leaderboard();
        } except RemoteError as e {
            print("leaderboard not loaded", e);
        }
    }

    async def send(n: any) -> int {
        status = await send_score(n);
        if status >= 200 and status < 300 {
            await load_best();
            await load_board();
        }
        return status;
    }

    async def round_over(score: int) {
        if user != "" {
            await send(score);
        }
    }

    async def enter(action: str, name: str, password: str) {
        error = "";
        if action == "register" {
            if not name_ok(name) {
                error = "A username is 3 to 20 letters, digits or _.";
                return;
            }
            if len(password) < 8 {
                error = "A password has at least 8 characters.";
                return;
            }
        } elif name == "" or password == "" {
            error = "Enter your username and password.";
            return;
        }
        busy = True;
        try {
            asks = await sign_in_asks();
            ways = [a for a in asks.actions if a.name == action];
            if len(ways) == 0 {
                error = "Signing in is not available.";
            } else {
                await sign_in_with(ways[0], {"username": name, "password": password});
                user = await signed_in_as();
                su_name = "";
                su_pass = "";
                li_name = "";
                li_pass = "";
                await load_best();
            }
        } except RemoteError as e {
            detail = str(e.detail or "");
            if detail == "" {
                detail = "That did not work.";
            }
            error = detail[0].upper() + detail[1:];
        }
        busy = False;
    }

    async def do_signup(e: any) {
        e.preventDefault();
        await enter("register", su_name.strip(), su_pass);
    }

    async def do_login(e: any) {
        e.preventDefault();
        await enter("login", li_name.strip(), li_pass);
    }

    async def do_logout(e: any) {
        await sign_out();
        user = "";
        best = "";
        error = "";
    }

    async can with entry {
        js_global("document").body.classList.add("menu-open");
        await load_board();
        tries = 0;
        while tries < 20
            and len(rows) > 0
            and not js_global("document").querySelector("[data-testid=leaderboard-row]")
        {
            tries += 1;
            painted = new(
                js_global("Promise"), lambda (done: any) { js_global("setTimeout")(done, 30); }
            );
            await painted;
        }
        install(
            js_global("document").querySelector("[data-testid=game-canvas]"),
            seed_from_url(),
            round_over,
            send,
        );
        who = "";
        if __getLocalStorage("jac_token") {
            who = await signed_in_as();
        }
        user = who;
        await load_best();
    }

    def show_menu(open: bool) {
        menu_open = open;
        js_global("document").body.classList.toggle("menu-open", open);
        active = js_global("document").activeElement;
        if active and str(active.tagName or "") == "BUTTON" {
            active.blur();
        }
    }

    return <div class="app">
        <canvas data-testid="game-canvas" class="game" aria-label="Game"></canvas>
        <canvas
            data-testid="minimap"
            class="minimap"
            width="232"
            height="160"
            aria-label="City map"
        ></canvas>
        <button
            type="button"
            data-testid="menu-toggle"
            class="menu-toggle"
            aria-expanded={"true" if menu_open else "false"}
            onClick={lambda { show_menu(not menu_open); }}
        >{"Close menu" if menu_open else "Menu"}</button>
        <aside data-testid="menu" class={"menu" if menu_open else "menu hidden"}>
            <div class="panel brand">
                <h1>Gridlock Courier</h1>
                <p
                    class="tagline"
                >Pick up packages and deliver them fast. Mind the speed limit: the police are watching.</p>
                <button
                    type="button"
                    class="primary"
                    data-testid="start-button"
                    onClick={lambda {
                        start_round();
                        show_menu(False);
                    }}
                >Start round</button>
                <ul class="keys">
                    <li><kbd>Arrows</kbd> drive or walk</li>
                    <li><kbd>E</kbd> get in or out, steal</li>
                    <li><kbd>Shift</kbd> run</li>
                    <li><kbd>C</kbd> camera</li>
                </ul>
            </div>
            <div class={"panel account" if user != "" else "panel account hidden"}>
                <div>
                    <p>Signed in as <strong data-testid="current-user">{user}</strong></p>
                    <p>Your best: <strong data-testid="my-best">{best}</strong></p>
                </div>
                <button
                    type="button"
                    data-testid="logout-button"
                    onClick={do_logout}
                >Log out</button>
            </div>
            <div class={"panel hidden" if user != "" else "panel"}>
                <div class="forms">
                    <form onSubmit={do_signup}>
                        <h2>Sign up</h2>
                        <input
                            data-testid="signup-username"
                            placeholder="username"
                            autocomplete="username"
                            value={su_name}
                            onInput={lambda (e: any) { su_name = e.target.value; }}
                        />
                        <input
                            data-testid="signup-password"
                            type="password"
                            placeholder="8+ characters"
                            autocomplete="new-password"
                            value={su_pass}
                            onInput={lambda (e: any) { su_pass = e.target.value; }}
                        />
                        <button
                            type="submit"
                            data-testid="signup-submit"
                            disabled={busy}
                        >Sign up</button>
                    </form>
                    <form onSubmit={do_login}>
                        <h2>Log in</h2>
                        <input
                            data-testid="login-username"
                            placeholder="username"
                            autocomplete="username"
                            value={li_name}
                            onInput={lambda (e: any) { li_name = e.target.value; }}
                        />
                        <input
                            data-testid="login-password"
                            type="password"
                            placeholder="password"
                            autocomplete="current-password"
                            value={li_pass}
                            onInput={lambda (e: any) { li_pass = e.target.value; }}
                        />
                        <button
                            type="submit"
                            data-testid="login-submit"
                            disabled={busy}
                        >Log in</button>
                    </form>
                </div>
                <p data-testid="auth-error" class={"error" if error != "" else "error hidden"}>
                    {error}
                </p>
            </div>
            <div class="panel">
                <h2>Leaderboard</h2>
                <p
                    class={"empty" if len(rows) == 0 else "empty hidden"}
                >No scores yet. Sign in and finish a round!</p>
                <ol class="board">
                    {[
                        <li data-testid="leaderboard-row"><span data-testid="leaderboard-username">
                                {r.username}
                            </span> <span data-testid="leaderboard-score">{r.score}</span></li>
                        for r in rows
                    ]}
                </ol>
            </div>
        </aside>
    </div>;
}
