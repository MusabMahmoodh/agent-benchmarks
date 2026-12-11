impl plain -> any {
    return new(js_global("Object"));
}

impl point_of(p: Point | None) -> any {
    if p is None {
        return JsNull;
    }
    o = plain();
    js_set_item(o, "x", p.x);
    js_set_item(o, "y", p.y);
    return o;
}

impl snapshot -> any {
    g = game;
    o = plain();
    js_set_item(o, "x", g.x);
    js_set_item(o, "y", g.y);
    js_set_item(o, "speed", abs(g.speed));
    js_set_item(o, "velocity", g.speed);
    js_set_item(o, "angle", g.angle);
    js_set_item(o, "heading", g.angle);
    camera = plain();
    js_set_item(camera, "x", cam.x);
    js_set_item(camera, "y", cam.y);
    js_set_item(camera, "z", cam.z);
    js_set_item(o, "camera", camera);
    js_set_item(o, "score", g.score);
    js_set_item(o, "timeLeft", g.time_left());
    js_set_item(o, "lives", g.lives);
    js_set_item(o, "deliveries", g.deliveries);
    js_set_item(o, "over", g.over);
    js_set_item(o, "running", g.running);
    js_set_item(o, "collisions", g.collisions);
    js_set_item(o, "pickup", point_of(g.pickup));
    js_set_item(o, "target", point_of(g.target));
    js_set_item(o, "police", js_array([point_of(Point(x=p.x, y=p.y)) for p in g.police]));
    js_set_item(o, "speedLimit", SPEED_LIMIT);
    js_set_item(o, "chasing", g.chasing);
    sync_sound();
    snd = plain();
    js_set_item(snd, "engine", engine_playing());
    js_set_item(snd, "siren", siren_playing());
    js_set_item(o, "sound", snd);
    js_set_item(o, "seed", g.seed);
    return o;
}

impl start_round {
    unlock_audio();
    game.reset_round();
    game.running = True;
    reported = False;
    keys.up = False;
    keys.down = False;
    keys.left = False;
    keys.right = False;
    game.message = "Go! Find the package";
    game.message_left = 2.0;
    update_camera(cam, game, 0.0, True);
    sync_sound();
    draw();
}

impl finish_round {
    if not game.running or game.over {
        return;
    }
    game.end_round();
    check_end();
    draw();
}

impl debug_catch {
    game.catch_player();
    check_end();
    draw();
}

impl sync_sound {
    live = game.running and not game.over;
    update_sound(game.speed != 0.0, game.speed, live and game.chasing, live);
}

impl check_end {
    sync_sound();
    if game.over and not reported {
        reported = True;
        if on_round_end is not None {
            js_method(on_round_end, "end", game.score);
        }
    }
}

impl press(key: str, ms: float) {
    set_key(key, True);
    waiter = new(js_global("Promise"), lambda (done: any) { js_global("setTimeout")(done, ms); });
    await waiter;
    set_key(key, False);
}

impl submit_score(n: any) -> int {
    if on_submit is None {
        return 0;
    }
    status: int = await on_submit(n);
    return status;
}

impl set_key(key: str, down: bool) -> bool {
    if key == "ArrowUp" {
        keys.up = down;
    } elif key == "ArrowDown" {
        keys.down = down;
    } elif key == "ArrowLeft" {
        keys.left = down;
    } elif key == "ArrowRight" {
        keys.right = down;
    } else {
        return False;
    }
    return True;
}

impl on_key(e: any, down: bool) {
    if down {
        unlock_audio();
    }
    tag = str(e.target.tagName or "");
    if tag == "INPUT" or tag == "TEXTAREA" or tag == "BUTTON" {
        return;
    }
    if set_key(str(e.key), down) {
        e.preventDefault();
        return;
    }
    if down and (e.key == "Enter" or e.key == " ") and not game.running {
        e.preventDefault();
        start_round();
    }
}

impl frame(ts: float) {
    if last_ts < 0.0 {
        last_ts = ts;
    }
    dt = (ts - last_ts) / 1000.0;
    last_ts = ts;
    if dt < 0.0 {
        dt = 0.0;
    }
    if dt > 0.25 {
        dt = 0.25;
    }
    clock += dt;
    real_dt = dt;
    while dt > 0.0 {
        part = min(dt, 1.0 / 120.0);
        game.step(part, keys);
        dt -= part;
    }
    check_end();
    sync_sound();
    update_camera(cam, game, real_dt, False);
    if (game.running and not game.over) or clock - last_draw >= 0.15 or hud_state() != hud_key {
        draw();
    }
    js_global("requestAnimationFrame")(frame);
}

impl hud_state -> str {
    tl = int(Math.floor(game.time_left() + 0.999));
    msg = game.message if game.message_left > 0.0 else "";
    return f"{game.score}|{tl}|{game.deliveries}|{game.lives}|{int(abs(game.speed))}|{game.chasing}|{game.pickup is None}|{game.target is None}|{msg}|{game.running}|{game.over}";
}

impl draw {
    if ctx is None {
        return;
    }
    key = hud_state();
    dirty = key != hud_key;
    if dirty {
        hud_key = key;
        ctx.clearRect(0, 0, WIDTH, HEIGHT);
        draw_hud();
        if not game.running and not game.over {
            draw_overlay(
                "Gridlock Courier",
                "Press Enter or the Start button to begin",
                "Arrows drive. Keep under the speed limit or the police give chase.",
            );
        } elif game.over {
            draw_overlay(
                "Round over",
                f"Score {game.score}  -  {game.deliveries} deliveries",
                "Press Enter or the Start button to play again",
            );
        }
    }
    blink = game.grace > 0.0 and int(clock * 10.0) % 2 == 0;
    frac = 32.0 / HEIGHT;
    if not game.running or game.over {
        frac = 1.0;
    } elif game.message_left > 0.0 and game.message != "" {
        frac = 84.0 / HEIGHT;
    }
    last_draw = clock;
    render(game, cam, clock, hud_cv, dirty, frac, not blink);
}

impl draw_hud {
    c = ctx;
    c.fillStyle = "rgba(10,12,16,0.72)";
    c.fillRect(0, 0, WIDTH, 30);
    c.font = "bold 15px sans-serif";
    c.textAlign = "left";
    c.textBaseline = "middle";
    c.fillStyle = "#ffffff";
    tl = int(Math.floor(game.time_left() + 0.999));
    c.fillText(f"Score {game.score}", 12, 15);
    c.fillText(f"Time {tl}", 140, 15);
    c.fillText(f"Delivered {game.deliveries}/{MAX_DELIVERIES}", 240, 15);
    c.fillText("Lives", 420, 15);
    for i in range(START_LIVES) {
        c.fillStyle = "#ff4d5e" if i < game.lives else "#555a63";
        c.beginPath();
        c.arc(475 + i * 20, 15, 7, 0, Math.PI * 2);
        c.fill();
    }
    shown = int(abs(game.speed));
    over_limit = abs(game.speed) > SPEED_LIMIT;
    c.fillStyle = "#ff5a4a" if over_limit else "#9be59b";
    c.fillText(f"Speed {shown} / limit {int(SPEED_LIMIT)}", 560, 15);
    if game.chasing {
        c.fillStyle = "#ff5a4a";
        c.fillText("POLICE CHASE!", 800, 15);
    } elif game.pickup is None and game.target is not None {
        c.fillStyle = "#f2c230";
        c.fillText("Carrying package", 800, 15);
    }
    if game.message_left > 0.0 and game.message != "" {
        c.font = "bold 22px sans-serif";
        c.textAlign = "center";
        c.fillStyle = "rgba(0,0,0,0.6)";
        c.fillRect(WIDTH / 2 - 170, 44, 340, 36);
        c.fillStyle = "#ffffff";
        c.fillText(game.message, WIDTH / 2, 62);
    }
}

impl draw_overlay(title: str, line1: str, line2: str) {
    c = ctx;
    c.fillStyle = "rgba(8,10,14,0.66)";
    c.fillRect(0, 0, WIDTH, HEIGHT);
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillStyle = "#f2c230";
    c.font = "bold 44px sans-serif";
    c.fillText(title, WIDTH / 2, HEIGHT / 2 - 50);
    c.fillStyle = "#ffffff";
    c.font = "20px sans-serif";
    c.fillText(line1, WIDTH / 2, HEIGHT / 2 + 5);
    c.fillStyle = "#c9ccd1";
    c.font = "16px sans-serif";
    c.fillText(line2, WIDTH / 2, HEIGHT / 2 + 40);
}

impl install(canvas: any, seed: int, round_end: any, submit: any) {
    game = make_game(seed);
    on_round_end = plain();
    js_set_item(on_round_end, "end", round_end);
    on_submit = submit;
    hud_cv = js_global("document").createElement("canvas");
    hud_cv.width = int(WIDTH);
    hud_cv.height = int(HEIGHT);
    ctx = hud_cv.getContext("2d");
    hud_key = "";
    if init_gl(canvas) {
        build_city(game);
    }
    update_camera(cam, game, 0.0, True);
    api = plain();
    js_set_item(api, "start", lambda { start_round(); });
    js_set_item(api, "press", lambda (key: str, ms: float) -> any { return press(key, ms); });
    js_set_item(api, "state", lambda -> any { return snapshot(); });
    js_set_item(api, "finish", lambda { finish_round(); });
    js_set_item(api, "debugCatch", lambda { debug_catch(); });
    js_set_item(api, "submitScore", lambda (n: any) -> any { return submit_score(n); });
    doc = js_global("document");
    doc.addEventListener("keydown", lambda (e: any) { on_key(e, True); });
    doc.addEventListener("keyup", lambda (e: any) { on_key(e, False); });
    doc.addEventListener("pointerdown", lambda (e: any) { unlock_audio(); });
    doc.addEventListener("click", lambda (e: any) { unlock_audio(); });
    js_set_item(js_global("window"), "game", api);
    draw();
    js_global("requestAnimationFrame")(frame);
}
