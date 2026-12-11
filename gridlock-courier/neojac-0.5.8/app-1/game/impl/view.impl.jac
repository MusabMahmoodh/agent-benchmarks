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
    js_set_item(o, "seed", g.seed);
    return o;
}

impl start_round {
    game.reset_round();
    game.running = True;
    reported = False;
    keys.up = False;
    keys.down = False;
    keys.left = False;
    keys.right = False;
    game.message = "Go! Find the package";
    game.message_left = 2.0;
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

impl check_end {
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
    while dt > 0.0 {
        part = min(dt, 1.0 / 120.0);
        game.step(part, keys);
        dt -= part;
    }
    check_end();
    draw();
    js_global("requestAnimationFrame")(frame);
}

impl draw_city {
    cv = js_global("document").createElement("canvas");
    cv.width = int(WIDTH);
    cv.height = int(HEIGHT);
    c = cv.getContext("2d");
    c.fillStyle = "#2b2e33";
    c.fillRect(0, 0, WIDTH, HEIGHT);
    roofs = ["#8c5a3c", "#6d7a8c", "#9b8a5a", "#5f7f62", "#7d5f86", "#8a6d5a", "#4f6f80"];
    for row in range(ROWS) {
        for col in range(COLS) {
            x = col * TILE;
            y = row * TILE;
            if game.is_road(col, row) {
                c.fillStyle = "#3b3f46";
                c.fillRect(x, y, TILE, TILE);
            } else {
                c.fillStyle = "#9a9a92";
                c.fillRect(x, y, TILE, TILE);
                h = (col * 73856093 + row * 19349663 + (game.seed % 9973) * 83492791) % 7;
                if h < 0 {
                    h = -h;
                }
                c.fillStyle = roofs[h];
                c.fillRect(x + 4, y + 4, TILE - 8, TILE - 8);
                c.fillStyle = "rgba(0,0,0,0.18)";
                c.fillRect(x + 4, y + TILE - 9, TILE - 8, 5);
                if h == 3 {
                    c.fillStyle = "#3f6b3f";
                    c.beginPath();
                    c.arc(x + TILE / 2, y + TILE / 2, 8, 0, Math.PI * 2);
                    c.fill();
                }
            }
        }
    }
    c.strokeStyle = "#d8d27a";
    c.lineWidth = 2;
    c.setLineDash(js_array([10, 10]));
    for row in range(ROWS) {
        for col in range(COLS) {
            if game.is_road(col, row)
                and game.is_road(col + 1, row)
                and not game.is_road(col, row - 1)
                and not game.is_road(col + 1, row - 1)
                and game.is_road(col, row + 1)
                and game.is_road(col + 1, row + 1)
                and not game.is_road(col, row + 2)
                and not game.is_road(col + 1, row + 2)
            {
                c.beginPath();
                c.moveTo(col * TILE, (row + 1) * TILE);
                c.lineTo((col + 2) * TILE, (row + 1) * TILE);
                c.stroke();
            }
            if game.is_road(col, row)
                and game.is_road(col, row + 1)
                and not game.is_road(col - 1, row)
                and not game.is_road(col - 1, row + 1)
                and game.is_road(col + 1, row)
                and game.is_road(col + 1, row + 1)
                and not game.is_road(col + 2, row)
                and not game.is_road(col + 2, row + 1)
            {
                c.beginPath();
                c.moveTo((col + 1) * TILE, row * TILE);
                c.lineTo((col + 1) * TILE, (row + 2) * TILE);
                c.stroke();
            }
        }
    }
    city = cv;
}

impl draw {
    if ctx is None {
        return;
    }
    c = ctx;
    if city is not None {
        c.drawImage(city, 0, 0);
    }
    pk = game.pickup;
    if pk is not None {
        draw_marker(pk.x, pk.y, "#f2c230", "#ffe680", "P");
    }
    tg = game.target;
    if tg is not None {
        draw_marker(tg.x, tg.y, "#35c26b", "#a6f5c4", "T");
    }
    for p in game.police {
        draw_car(p.x, p.y, p.angle, "#1f3fbf", "#f4f4f4");
        flash = int(clock * 8.0) % 2 == 0;
        if game.chasing {
            c.fillStyle = "#ff3030" if flash else "#3070ff";
            c.beginPath();
            c.arc(p.x, p.y, 4, 0, Math.PI * 2);
            c.fill();
        }
    }
    blink = game.grace > 0.0 and int(clock * 10.0) % 2 == 0;
    if not blink {
        draw_car(game.x, game.y, game.angle, "#d9342b", "#ffd0c8");
    }
    if game.pickup is None and game.target is not None {
        c.fillStyle = "#f2c230";
        c.fillRect(game.x - 4, game.y - 4, 8, 8);
    }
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

impl draw_car(x: float, y: float, angle: float, body: str, roof: str) {
    c = ctx;
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.fillStyle = "rgba(0,0,0,0.35)";
    c.fillRect(-11, -6, 24, 15);
    c.fillStyle = body;
    c.fillRect(-12, -7, 24, 14);
    c.fillStyle = roof;
    c.fillRect(-4, -5, 9, 10);
    c.fillStyle = "#1c2430";
    c.fillRect(5, -5, 4, 10);
    c.fillStyle = "#fff6b0";
    c.fillRect(10, -6, 2, 3);
    c.fillRect(10, 3, 2, 3);
    c.restore();
}

impl draw_marker(x: float, y: float, fill: str, ring: str, label: str) {
    c = ctx;
    pulse = 14.0 + 4.0 * Math.sin(clock * 5.0);
    c.strokeStyle = ring;
    c.lineWidth = 3;
    c.beginPath();
    c.arc(x, y, pulse, 0, Math.PI * 2);
    c.stroke();
    c.fillStyle = fill;
    c.fillRect(x - 8, y - 8, 16, 16);
    c.fillStyle = "#1a1a1a";
    c.font = "bold 12px sans-serif";
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillText(label, x, y + 1);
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
    ctx = canvas.getContext("2d");
    draw_city();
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
    js_set_item(js_global("window"), "game", api);
    draw();
    js_global("requestAnimationFrame")(frame);
}
