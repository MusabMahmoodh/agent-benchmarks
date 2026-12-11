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
    world = plain();
    js_set_item(world, "width", WORLD_W);
    js_set_item(world, "height", WORLD_H);
    js_set_item(o, "world", world);
    js_set_item(o, "onFoot", g.on_foot);
    cid = g.car_id();
    js_set_item(o, "carId", JsNull if cid < 0 else cid);
    cars: list[any] = [];
    for car in g.cars {
        co = plain();
        js_set_item(co, "id", car.id);
        js_set_item(co, "x", car.x);
        js_set_item(co, "y", car.y);
        js_set_item(co, "heading", car.angle);
        js_set_item(co, "speed", abs(car.speed));
        js_set_item(co, "occupied", car.id == cid or car.driving);
        js_set_item(co, "player", car.id == cid);
        js_set_item(co, "driving", car.driving);
        cars.append(co);
    }
    js_set_item(o, "cars", js_array(cars));
    js_set_item(o, "carrying", g.carrying());
    js_set_item(o, "cameraMode", cam.mode);
    js_set_item(o, "cameraDistance", camera_distance(cam, g));
    js_set_item(o, "people", js_array([point_of(Point(x=q.x, y=q.y)) for q in g.people]));
    js_set_item(o, "wanted", g.wanted);
    js_set_item(o, "arrests", g.arrests);
    js_set_item(o, "helicopters", js_array([point_of(Point(x=h.x, y=h.y)) for h in g.helis]));
    stores: list[any] = [];
    for st in g.stores {
        so = plain();
        js_set_item(so, "kind", st.kind);
        js_set_item(so, "x", st.x);
        js_set_item(so, "y", st.y);
        stores.append(so);
    }
    js_set_item(o, "stores", js_array(stores));
    js_set_item(o, "station", point_of(Point(x=g.station.x, y=g.station.y)));
    js_set_item(o, "weapon", JsNull if g.weapon == "" else g.weapon);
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
    keys.shift = False;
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
    update_sound(not game.on_foot and game.speed != 0.0, game.speed, live and game.chasing, live);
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

impl press(key: any, ms: float) {
    names: list[str] = [];
    if js_global("Array").isArray(key) {
        for i in range(int(key.length)) {
            names.append(str(key[i]));
        }
    } else {
        names.append(str(key));
    }
    for k in names {
        set_key(k, True);
    }
    waiter = new(js_global("Promise"), lambda (done: any) { js_global("setTimeout")(done, ms); });
    await waiter;
    for k in names {
        set_key(k, False);
    }
}

impl debug_pickup {
    if game.pickup is None {
        return;
    }
    game.pick_up();
    draw();
}

impl toggle_camera {
    cam.mode = "chase" if cam.mode == "first" else "first";
    update_camera(cam, game, 0.0, True);
    draw();
}

impl debug_wanted(n: any) {
    v = float(js_global("Number")(n));
    if js_global("isNaN")(v) {
        return;
    }
    game.set_wanted(int(Math.round(v)));
    sync_sound();
    draw();
}

impl toggle_car {
    if game.use_key() {
        keys.up = False;
        keys.down = False;
        update_camera(cam, game, 0.0, cam.mode == "first");
        sync_sound();
        draw();
    }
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
    } elif key == "Shift" {
        keys.shift = down;
    } elif key == "e" or key == "E" {
        if down {
            toggle_car();
        }
    } elif key == "c" or key == "C" {
        if down {
            toggle_camera();
        }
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
    kname = str(e.key);
    if e.repeat and (kname == "e" or kname == "E" or kname == "c" or kname == "C") {
        e.preventDefault();
        return;
    }
    if set_key(kname, down) {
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
    game.turn_left = FRAME_TURN;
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
    return f"{game.score}|{tl}|{game.deliveries}|{game.lives}|{int(abs(game.speed))}|{game.chasing}|{game.pickup is None}|{game.target is None}|{msg}|{game.running}|{game.over}|{game.on_foot}|{game.near_car() >= 0}|{game.wanted}|{game.weapon}|{game.near_store()}";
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
                "Arrows drive. E: get in or out. Shift: run. C: camera. Mind the speed limit.",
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
    frac = 54.0 / HEIGHT;
    if not game.running or game.over {
        frac = 54.0 / HEIGHT;
    } elif game.message_left > 0.0 and game.message != "" {
        frac = 84.0 / HEIGHT;
    }
    last_draw = clock;
    draw_minimap();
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
    if game.running and not game.over {
        c.font = "14px sans-serif";
        c.fillStyle = "rgba(10,12,16,0.6)";
        c.fillRect(0, 30, 360, 22);
        c.fillStyle = "#ffffff";
        hint = "E: get out   C: camera";
        if game.near_store() >= 0 {
            hint = "E: steal a weapon from the gun shop";
        } elif game.on_foot {
            hint = "E: get in this car   Shift: run   C: camera"
                if game.near_car() >= 0
                else "On foot   Shift: run   C: camera";
        }
        c.fillText(hint, 12, 41);
        c.font = "bold 15px sans-serif";
    }
    c.fillStyle = "rgba(10,12,16,0.6)";
    c.fillRect(366, 30, 300, 22);
    c.font = "bold 14px sans-serif";
    c.fillStyle = "#ffffff";
    c.fillText("Wanted", 374, 41);
    for i in range(MAX_WANTED) {
        lit = i < game.wanted;
        c.fillStyle = "#ffcf33" if lit else "#4a4f58";
        cx = 446 + i * 20;
        c.beginPath();
        for j in range(10) {
            rr = 8.0 if j % 2 == 0 else 3.5;
            aa = -Math.PI / 2 + j * Math.PI / 5;
            if j == 0 {
                c.moveTo(cx + Math.cos(aa) * rr, 41 + Math.sin(aa) * rr);
            } else {
                c.lineTo(cx + Math.cos(aa) * rr, 41 + Math.sin(aa) * rr);
            }
        }
        c.closePath();
        c.fill();
    }
    c.fillStyle = "#ff8a6a" if game.weapon != "" else "#9aa0aa";
    c.fillText("Armed: " + game.weapon if game.weapon != "" else "Unarmed", 552, 41);
    c.font = "bold 15px sans-serif";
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
    mini_cv = js_global("document").querySelector("[data-testid=minimap]");
    build_minimap();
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
    js_set_item(api, "terrain", lambda (x: float, y: float) -> str { return terrain_at(x, y); });
    js_set_item(api, "minimap", lambda -> any { return minimap_markers(); });
    js_set_item(
        api,
        "debugTeleport",
        lambda (x: float, y: float, heading: float) { debug_teleport(x, y, heading); },
    );
    js_set_item(api, "debugPickup", lambda { debug_pickup(); });
    js_set_item(api, "debugWanted", lambda (n: any) { debug_wanted(n); });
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

impl terrain_at(x: float, y: float) -> str {
    fx = float(js_global("Number")(x));
    fy = float(js_global("Number")(y));
    if js_global("isNaN")(fx) or js_global("isNaN")(fy) {
        return "block";
    }
    return game.terrain(fx, fy);
}

impl debug_teleport(x: float, y: float, heading: float) {
    h = float(js_global("Number")(heading));
    if js_global("isNaN")(h) {
        h = game.angle;
    }
    game.teleport(float(js_global("Number")(x)), float(js_global("Number")(y)), h);
    update_camera(cam, game, 0.0, True);
    sync_sound();
    draw();
}

impl minimap_markers -> any {
    out: list[any] = [];
    me = plain();
    js_set_item(me, "kind", "player");
    js_set_item(me, "x", game.x);
    js_set_item(me, "y", game.y);
    out.append(me);
    for car in game.cars {
        if car.id == game.car_id() {
            continue;
        }
        m = plain();
        js_set_item(m, "kind", "car");
        js_set_item(m, "x", car.x);
        js_set_item(m, "y", car.y);
        out.append(m);
    }
    for p in game.police {
        m = plain();
        js_set_item(m, "kind", "police");
        js_set_item(m, "x", p.x);
        js_set_item(m, "y", p.y);
        out.append(m);
    }
    for q in game.people {
        m = plain();
        js_set_item(m, "kind", "person");
        js_set_item(m, "x", q.x);
        js_set_item(m, "y", q.y);
        out.append(m);
    }
    for h in game.helis {
        m = plain();
        js_set_item(m, "kind", "helicopter");
        js_set_item(m, "x", h.x);
        js_set_item(m, "y", h.y);
        out.append(m);
    }
    for st in game.stores {
        m = plain();
        js_set_item(m, "kind", "store");
        js_set_item(m, "x", st.x);
        js_set_item(m, "y", st.y);
        out.append(m);
    }
    m = plain();
    js_set_item(m, "kind", "station");
    js_set_item(m, "x", game.station.x);
    js_set_item(m, "y", game.station.y);
    out.append(m);
    return js_array(out);
}

impl build_minimap {
    if mini_cv is None or not mini_cv {
        mini_cv = None;
        return;
    }
    mw = int(mini_cv.width);
    mh = int(mini_cv.height);
    mini_scale = min(mw / WORLD_W, mh / WORLD_H);
    mini_ctx = mini_cv.getContext("2d");
    mini_bg = js_global("document").createElement("canvas");
    mini_bg.width = mw;
    mini_bg.height = mh;
    c = mini_bg.getContext("2d");
    c.fillStyle = "#3f4a3a";
    c.fillRect(0, 0, mw, mh);
    k = TILE * mini_scale;
    for row in range(ROWS) {
        for col in range(COLS) {
            t = game.tile_at(col, row);
            if t == T_ROAD {
                c.fillStyle = "#a9afb8";
            } elif t == T_BRIDGE {
                c.fillStyle = "#e0b070";
            } elif t == T_WATER {
                c.fillStyle = "#2f78c4";
            } else {
                c.fillStyle = "#4b5246";
            }
            c.fillRect(col * k, row * k, k + 0.6, k + 0.6);
        }
    }
    c.strokeStyle = "rgba(255,255,255,0.5)";
    c.lineWidth = 1;
    c.strokeRect(0.5, 0.5, WORLD_W * mini_scale - 1, WORLD_H * mini_scale - 1);
}

impl draw_minimap {
    if mini_ctx is None or mini_bg is None {
        return;
    }
    c = mini_ctx;
    s = mini_scale;
    c.drawImage(mini_bg, 0, 0);
    ch = Math.cos(cam.heading);
    sh = Math.sin(cam.heading);
    c.fillStyle = "rgba(255,255,255,0.16)";
    c.beginPath();
    c.moveTo(cam.x * s, cam.z * s);
    for (fwd, lat) in [(900.0, 620.0), (900.0, -620.0)] {
        c.lineTo((cam.x + ch * fwd - sh * lat) * s, (cam.z + sh * fwd + ch * lat) * s);
    }
    c.closePath();
    c.fill();
    blink = int(clock * 8.0) % 2 == 0;
    for st in game.stores {
        c.fillStyle = "#ff7a1a";
        c.strokeStyle = "#1a1a1a";
        c.lineWidth = 1;
        c.fillRect(st.x * s - 4, st.y * s - 4, 8, 8);
        c.strokeRect(st.x * s - 4, st.y * s - 4, 8, 8);
    }
    c.fillStyle = "#2f5bff";
    c.strokeStyle = "#ffffff";
    c.lineWidth = 1;
    c.fillRect(game.station.x * s - 4, game.station.y * s - 4, 8, 8);
    c.strokeRect(game.station.x * s - 4, game.station.y * s - 4, 8, 8);
    for q in game.people {
        c.fillStyle = "#7dff9a";
        c.fillRect(q.x * s - 1.5, q.y * s - 1.5, 3, 3);
    }
    mine = game.car_id();
    for car in game.cars {
        if car.id == mine {
            continue;
        }
        c.fillStyle = "#e8e8e8" if car.driving else "#9a9fa8";
        c.fillRect(car.x * s - 2, car.y * s - 2, 4, 4);
    }
    for p in game.police {
        c.fillStyle = "#ff3b3b" if game.chasing and blink else "#3b6bff";
        c.strokeStyle = "#ffffff";
        c.lineWidth = 1.5;
        c.beginPath();
        c.arc(p.x * s, p.y * s, 4, 0, Math.PI * 2);
        c.fill();
        c.stroke();
    }
    for h in game.helis {
        hx = h.x * s;
        hy = h.y * s;
        c.strokeStyle = "#ffffff";
        c.lineWidth = 2;
        ra = clock * 12.0;
        c.beginPath();
        c.moveTo(hx + Math.cos(ra) * 6, hy + Math.sin(ra) * 6);
        c.lineTo(hx - Math.cos(ra) * 6, hy - Math.sin(ra) * 6);
        c.moveTo(hx - Math.sin(ra) * 6, hy + Math.cos(ra) * 6);
        c.lineTo(hx + Math.sin(ra) * 6, hy - Math.cos(ra) * 6);
        c.stroke();
        c.fillStyle = "#ff3b3b" if blink else "#3b6bff";
        c.beginPath();
        c.arc(hx, hy, 3, 0, Math.PI * 2);
        c.fill();
    }
    px = game.x * s;
    py = game.y * s;
    ca = Math.cos(game.angle);
    sa = Math.sin(game.angle);
    c.fillStyle = "#ffd23a";
    c.strokeStyle = "#1a1a1a";
    c.lineWidth = 1.5;
    c.beginPath();
    c.moveTo(px + ca * 7, py + sa * 7);
    c.lineTo(px - ca * 5 - sa * 5, py - sa * 5 + ca * 5);
    c.lineTo(px - ca * 2, py - sa * 2);
    c.lineTo(px - ca * 5 + sa * 5, py - sa * 5 - ca * 5);
    c.closePath();
    c.fill();
    c.stroke();
}
