import from js { js_set_item }

impl page -> JsxPage {
    has user: str = "";
    has best: str = "";
    has err: str = "";
    has rows: list[Row] = [];
    has su_name: str = "";
    has su_pass: str = "";
    has li_name: str = "";
    has li_pass: str = "";
    has cv: Ref[any] = Ref(None);
    has mm: Ref[any] = Ref(None);

    g = Game();

    async def load_me {
        r = await api_me();
        if r.status == 200 and r.data is not None {
            user = str(r.data.username);
            best = best_text(r.data.best);
        } else {
            user = "";
            best = "";
        }
    }

    async def load_board {
        rows = await api_board();
    }

    async def send_score(n: any) -> int {
        status = await api_score(n);
        await load_me();
        await load_board();
        return status;
    }

    async def round_over(final: int) {
        if get_token() != "" {
            await send_score(final);
        }
    }

    async def do_signup(e: any) {
        e.preventDefault();
        err = "";
        r = await api_signup(su_name.strip(), su_pass);
        if r.status == 200 {
            su_name = "";
            su_pass = "";
            await load_me();
        } else {
            err = error_text(r, "Sign-up failed.");
        }
    }

    async def do_login(e: any) {
        e.preventDefault();
        err = "";
        r = await api_login(li_name.strip(), li_pass);
        if r.status == 200 {
            li_name = "";
            li_pass = "";
            await load_me();
        } else {
            err = error_text(r, "Login failed.");
        }
    }

    async def do_logout(e: any) {
        await api_logout();
        err = "";
        user = "";
        best = "";
    }

    def key_name(k: str) -> str {
        if len(k) == 1 {
            return k.lower();
        }
        return k;
    }

    async def press(key: any, ms: float) {
        names: list[str] = [];
        if Array.isArray(key) {
            for k in key {
                names.append(key_name(str(k)));
            }
        } else {
            names.append(key_name(str(key)));
        }
        g.unlock_sound();
        g.advance(performance.now());
        for k in names {
            g.held[k] = g.held.get(k, 0) + 1;
        }
        await new(Promise, lambda (done: any) { setTimeout(done, ms); });
        g.advance(performance.now());
        for k in names {
            g.held[k] = g.held.get(k, 1) - 1;
        }
        g.advance(performance.now());
    }

    def on_key(e: any, down: bool) {
        k: str = key_name(str(e.key));
        tag: str = str(e.target.tagName) if e.target is not None else "";
        if tag == "INPUT" or tag == "TEXTAREA" {
            return;
        }
        if k == "ArrowUp" or k == "ArrowDown" or k == "ArrowLeft" or k == "ArrowRight" {
            e.preventDefault();
            g.advance(performance.now());
            g.keys[k] = down;
        } elif k == "e" or k == "c" or k == "Shift" {
            if k != "Shift" {
                e.preventDefault();
            }
            g.advance(performance.now());
            g.keys[k] = down;
        } elif k == "Enter" and down and not g.running {
            e.preventDefault();
            g.start();
        }
    }

    def frame(ts: any) {
        g.draw();
        requestAnimationFrame(frame);
    }

    def start_click(e: any) {
        e.currentTarget.blur();
        g.start();
    }

    async can with entry {
        g.setup(read_seed());
        g.attach(cv.current);
        g.attach_minimap(mm.current);
        g.on_over = round_over;
        api: list[tuple[str, any]] = [
            ("start", lambda { g.start(); }),
            ("press", press),
            ("state", lambda -> dict[str, any] { return g.state(); }),
            ("finish", lambda { g.finish(); }),
            (
                "debugCatch",
                lambda {
                    g.advance(performance.now());
                    g.catch_car();
                },
            ),
            ("submitScore", send_score),
            ("terrain", lambda (x: float, y: float) -> str { return g.terrain(x, y); }),
            ("minimap", lambda -> list[dict[str, any]] { return g.markers(); }),
            ("debugTeleport", lambda (x: float, y: float, h: float) { g.teleport(x, y, h); }),
            ("debugPickup", lambda { g.debug_pickup(); }),
            (
                "debugWanted",
                lambda (n: any) {
                    g.advance(performance.now());
                    g.set_wanted(int(n));
                },
            ),
        ];
        js_set_item(window, "game", globalThis.Object.fromEntries(api));
        window.addEventListener("keydown", lambda (e: any) { g.unlock_sound(); on_key(e, True); });
        window.addEventListener("pointerdown", lambda (e: any) { g.unlock_sound(); });
        window.addEventListener("click", lambda (e: any) { g.unlock_sound(); });
        window.addEventListener("keyup", lambda (e: any) { on_key(e, False); });
        window.addEventListener("blur", lambda (e: any) { g.keys = {}; });
        setInterval(lambda { g.advance(performance.now()); }, 20);
        requestAnimationFrame(frame);
        await load_me();
        await load_board();
    }

    return <div class="layout">
        <section class="stage">
            <div class="bar">
                <h1>Gridlock Courier</h1>
                <button class="start" onClick={start_click}>Start round</button>
            </div>
            <div class="view">
                <canvas data-testid="game-canvas" ref={cv} width="960" height="640"></canvas>
                <canvas
                    class="minimap"
                    data-testid="minimap"
                    ref={mm}
                    width="240"
                    height="160"
                    aria-label="minimap"
                ></canvas>
            </div>
            <p
                class="help"
            >Arrow keys drive: Up speeds up, Down brakes and reverses, Left and Right turn. Grab the crate, drop it at the green ring. Speeding past the limit brings the police. E gets out of the car, or into any free car next to you (stealing it); on foot the arrows walk and Shift runs. C switches between the chase camera and first person.</p>
        </section>
        <aside class="side">
            <div class={"panel" if user != "" else "panel hidden"}>
                <p>Signed in as <strong data-testid="current-user">{user}</strong></p>
                <p>Your best: <strong data-testid="my-best">{best}</strong></p>
                <button data-testid="logout-button" onClick={do_logout}>Log out</button>
            </div>
            <div class={"panel hidden" if user != "" else "panel"}>
                <form class="auth" onSubmit={do_login}>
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
                    <button data-testid="login-submit" type="submit">Log in</button>
                </form>
                <form class="auth" onSubmit={do_signup}>
                    <h2>Sign up</h2>
                    <input
                        data-testid="signup-username"
                        placeholder="username (3-20: letters, digits, _)"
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
                <p class={"error" if err != "" else "error hidden"} data-testid="auth-error">
                    {err}
                </p>
            </div>
            <div class="panel">
                <h2>Leaderboard</h2>
                <ol class="board">
                    {[
                        <li data-testid="leaderboard-row">
                            <span class="who" data-testid="leaderboard-username">{r.username}</span>
                            <span class="pts" data-testid="leaderboard-score">{r.score}</span>
                        </li>
                        for r in rows
                    ]}
                </ol>
            </div>
        </aside>
    </div>;
}
