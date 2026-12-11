impl call_api(method: str, path: str, body: any) -> any {
    opts = Object.fromEntries([("method", method), ("credentials", "same-origin")]);
    if body is not None {
        opts.headers = Object.fromEntries([("Content-Type", "application/json")]);
        opts.body = JSON.stringify(body);
    }
    resp: any = await fetch(path, opts);
    data: any = None;
    try {
        data = await resp.json();
    } except Exception {
        data = None;
    }
    return Object.fromEntries([("status", resp.status), ("data", data)]);
}

impl page -> JsxPage {
    has user: str = "",
        best: str = "none",
        error: str = "",
        su_name: str = "",
        su_pass: str = "",
        li_name: str = "",
        li_pass: str = "",
        rows: list[any] = [],
        canvas: any = None;

    async def refresh_board {
        res: any = await call_api("GET", "/api/leaderboard", None);
        if res.status == 200 and res.data {
            rows = list(res.data.rows);
        }
    }

    def show_account(data: any) {
        if data and data.username {
            user = str(data.username);
            best = str(data.best_text);
            set_signed_in(True);
        } else {
            user = "";
            best = "none";
            set_signed_in(False);
        }
    }

    async def refresh_me {
        res: any = await call_api("GET", "/api/me", None);
        if res.status == 200 {
            show_account(res.data);
        }
    }

    async def after_score {
        await refresh_me();
        await refresh_board();
    }

    async def do_signup(e: any) {
        e.preventDefault();
        body = Object.fromEntries([("username", su_name), ("password", su_pass)]);
        res: any = await call_api("POST", "/api/signup", body);
        if res.status == 200 {
            error = "";
            su_pass = "";
            show_account(res.data);
        } else {
            error = str(res.data.error) if res.data else "Sign-up failed.";
        }
    }

    async def do_login(e: any) {
        e.preventDefault();
        body = Object.fromEntries([("username", li_name), ("password", li_pass)]);
        res: any = await call_api("POST", "/api/login", body);
        if res.status == 200 {
            error = "";
            li_pass = "";
            show_account(res.data);
        } else {
            error = str(res.data.error) if res.data else "Login failed.";
        }
    }

    async def do_logout(e: any) {
        await call_api("POST", "/api/logout", Object.fromEntries([]));
        error = "";
        show_account(None);
    }

    async can with entry {
        set_score_hook(after_score);
        board_job: any = refresh_board();
        me_job: any = refresh_me();
        install_game();
        attach_canvas(document.getElementById("game-canvas"));
        await board_job;
        await me_job;
    }

    return <div class="wrap">
        <header class="top">
            <h1>Gridlock Courier</h1>
            <p class="tag">Deliver packages across the city. Mind the speed limit.</p>
        </header>
        <div class="main">
            <section class="play">
                <canvas
                    id="game-canvas"
                    data-testid="game-canvas"
                    width="960"
                    height="640"
                    tabindex="0"
                ></canvas>
                <canvas
                    id="minimap"
                    class="minimap"
                    data-testid="minimap"
                    width="256"
                    height="176"
                ></canvas>
                <div class="controls">
                    <button class="start" onClick={lambda { start_round(); }}>Start round</button>
                    <span
                    >Arrow keys: Up speeds up, Down brakes or reverses, Left and Right turn. E gets out of or into a car (any free car can be stolen); on foot the arrows walk and Shift runs. C switches the camera. Enter starts.</span>
                </div>
            </section>
            <aside class="side">
                <div class="panel" hidden={user != ""}>
                    <h2>Sign up</h2>
                    <form onSubmit={do_signup}>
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
                            placeholder="password (8+ characters)"
                            autocomplete="new-password"
                            value={su_pass}
                            onInput={lambda (e: any) { su_pass = e.target.value; }}
                        />
                        <button data-testid="signup-submit" type="submit">Sign up</button>
                    </form>
                    <h2>Log in</h2>
                    <form onSubmit={do_login}>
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
                        <button data-testid="login-submit" type="submit">Log in</button>
                    </form>
                    <p class="error" data-testid="auth-error" hidden={error == ""}>{error}</p>
                </div>
                <div class="panel" hidden={user == ""}>
                    <p>Signed in as <strong data-testid="current-user">{user}</strong></p>
                    <p>Your best: <strong data-testid="my-best">{best}</strong></p>
                    <button data-testid="logout-button" onClick={do_logout}>Log out</button>
                </div>
                <div class="panel">
                    <h2>Leaderboard</h2>
                    <ol class="board">
                        {[
                            <li data-testid="leaderboard-row">
                                <span class="who" data-testid="leaderboard-username">
                                    {r.username}
                                </span>
                                <span class="pts" data-testid="leaderboard-score">{r.score}</span>
                            </li>
                            for r in rows
                        ]}
                    </ol>
                </div>
            </aside>
        </div>
    </div>;
}
