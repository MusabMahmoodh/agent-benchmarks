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
    js_set_item(o, "speed", g.speed);
    js_set_item(o, "damage", g.damage());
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
    cops: list[any] = [];
    for p in g.police {
        po = point_of(Point(x=p.x, y=p.y));
        js_set_item(po, "disabled", p.disabled);
        js_set_item(po, "hits", p.hits);
        cops.append(po);
    }
    js_set_item(o, "police", js_array(cops));
    js_set_item(o, "shots", g.shots);
    js_set_item(o, "ammo", g.ammo if g.weapon != "" else 0);
    js_set_item(o, "hits", g.hits);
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
        js_set_item(co, "damage", car.damage);
        js_set_item(co, "occupied", car.id == cid or car.driving);
        js_set_item(co, "player", car.id == cid);
        js_set_item(co, "driving", car.driving);
        cars.append(co);
    }
    js_set_item(o, "cars", js_array(cars));
    js_set_item(o, "carrying", g.carrying());
    js_set_item(o, "cameraMode", cam.mode);
    js_set_item(o, "viewTarget", cam.view if cam.mode == "view" else JsNull);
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
    pur = plain();
    active = g.pursuit_active() and g.running and not g.over;
    js_set_item(pur, "active", active);
    js_set_item(pur, "reason", g.pursuit_reason if active else JsNull);
    js_set_item(pur, "secondsLeft", g.pursuit_left if active else JsNull);
    js_set_item(o, "pursuit", pur);
    js_set_item(o, "officers", js_array([point_of(Point(x=f.x, y=f.y)) for f in g.officers]));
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

impl fire_weapon {
    if game.fire() {
        play_shot();
        sync_sound();
        draw();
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
    if cam.mode == "view" {
        set_view(cam, game, "");
    } else {
        cam.mode = "chase" if cam.mode == "first" else "first";
        update_camera(cam, game, 0.0, True);
    }
    draw();
}

impl debug_view(kind: any) {
    set_view(cam, game, str(js_global("String")(kind)));
    draw();
}

impl debug_crash {
    game.wreck_car();
    sync_sound();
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
    } elif key == "f" or key == "F" {
        if down {
            fire_weapon();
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
    if e.repeat and kname.lower() in ["e", "c", "f"] {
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
    game.slow_left = FRAME_SLOW * TOP_SPEED;
    while dt > 0.0 {
        part = min(dt, 1.0 / 120.0);
        game.step(part, keys);
        dt -= part;
    }
    check_end();
    sync_sound();
    update_camera(cam, game, real_dt, False);
    if game.running and not game.over {
        pace(real_dt);
    }
    if fit_canvas()
        or (game.running and not game.over)
        or clock - last_draw >= 0.15
        or hud_state() != hud_key
    {
        draw();
    }
    js_global("requestAnimationFrame")(frame);
}

impl hud_state -> str {
    tl = int(Math.floor(game.time_left() + 0.999));
    msg = game.message if game.message_left > 0.0 else "";
    return f"{game.score}|{tl}|{game.deliveries}|{game.lives}|{int(abs(game.speed))}|{game.chasing}|{game.pickup is None}|{game.target is None}|{msg}|{game.running}|{game.over}|{game.on_foot}|{game.near_car() >= 0}|{game.wanted}|{game.weapon}|{game.near_store()}|{int(game.damage())}|{int(game.pursuit_left)}|{game.pursuit_reason}|{len(game.officers)}|{game.ammo}|{game.prompt()}";
}

impl draw {
    key = hud_state();
    if key != hud_key {
        hud_key = key;
        update_hud();
    }
    blink = game.grace > 0.0 and int(clock * 10.0) % 2 == 0;
    last_draw = clock;
    draw_minimap();
    render(game, cam, clock, not blink);
}

impl fit_canvas -> bool {
    if game_cv is None {
        return False;
    }
    win = js_global("window");
    dpr = float(win.devicePixelRatio or 1.0);
    if dpr > 2.0 {
        dpr = max(2.0, dpr * 0.7);
    }
    w = int(Math.ceil(float(game_cv.clientWidth) * dpr * res_scale));
    h = int(Math.ceil(float(game_cv.clientHeight) * dpr * res_scale));
    if w < 1 or h < 1 {
        return False;
    }
    if int(game_cv.width) == w and int(game_cv.height) == h {
        return False;
    }
    game_cv.width = w;
    game_cv.height = h;
    return True;
}

impl on_resize {
    if fit_canvas() {
        draw();
    }
}

impl mk(parent: any, cls: str, text: str) -> any {
    el = js_global("document").createElement("div");
    el.className = cls;
    if text != "" {
        el.textContent = text;
    }
    parent.appendChild(el);
    return el;
}

impl stat(parent: any, name: str, label: str) -> any {
    box = mk(parent, "hud-stat", "");
    mk(box, "hud-label", label);
    val = mk(box, "hud-value", "");
    hud_el[name] = val;
    return val;
}

impl set_text(name: str, text: str) {
    el = hud_el[name];
    if str(el.textContent) != text {
        el.textContent = text;
    }
}

impl set_class(name: str, cls: str) {
    el = hud_el[name];
    if str(el.className) != cls {
        el.className = cls;
    }
}

impl build_hud {
    doc = js_global("document");
    old = doc.querySelector("[data-testid=hud]");
    if old {
        old.remove();
    }
    hroot = doc.createElement("div");
    hroot.className = "hud";
    hroot.setAttribute("data-testid", "hud");
    hud_el["root"] = hroot;
    top = mk(hroot, "hud-top hud-card", "");
    stat(top, "score", "Score");
    stat(top, "time", "Time");
    stat(top, "packs", "Delivered");
    lives = stat(top, "lives", "Lives");
    for i in range(START_LIVES) {
        hud_el[f"life{i}"] = mk(lives, "hud-pip", "");
    }
    hud_el["toast"] = mk(hroot, "hud-toast", "");
    right = mk(hroot, "hud-right", "");
    wcard = mk(right, "hud-card hud-wanted", "");
    hud_el["wanted_card"] = wcard;
    mk(wcard, "hud-label", "Wanted");
    stars = mk(wcard, "hud-stars", "");
    for i in range(MAX_WANTED) {
        hud_el[f"star{i}"] = mk(stars, "hud-star", "★");
    }
    hud_el["status"] = mk(right, "hud-card hud-status", "");
    bottom = mk(hroot, "hud-bottom", "");
    wp = mk(bottom, "hud-card hud-weapon", "");
    mk(wp, "hud-label", "Weapon");
    hud_el["weapon"] = mk(wp, "hud-value", "");
    sp = mk(bottom, "hud-card hud-speed", "");
    mk(sp, "hud-label", "Speed");
    row = mk(sp, "hud-speed-row", "");
    hud_el["speed"] = mk(row, "hud-value hud-big", "0");
    hud_el["limit"] = mk(row, "hud-unit", f"limit {int(SPEED_LIMIT)}");
    bar = mk(sp, "hud-bar", "");
    hud_el["bar"] = mk(bar, "hud-bar-fill", "");
    tick = mk(bar, "hud-bar-tick", "");
    tick.style.left = f"{int(100.0 * SPEED_LIMIT / TOP_SPEED)}%";
    drow = mk(sp, "hud-damage-row", "");
    mk(drow, "hud-label", "Damage");
    hud_el["dmg_text"] = mk(drow, "hud-unit", "0%");
    dbar = mk(sp, "hud-bar hud-bar-thin", "");
    hud_el["dmg"] = mk(dbar, "hud-bar-fill hud-dmg", "");
    hud_el["hint"] = mk(hroot, "hud-hint", "");
    pr = mk(hroot, "hud-prompt", "");
    pr.setAttribute("data-testid", "prompt");
    pr.setAttribute("role", "status");
    pr.hidden = True;
    hud_el["prompt"] = pr;
    banner = mk(hroot, "hud-banner", "");
    hud_el["banner"] = banner;
    hud_el["b_title"] = mk(banner, "hud-banner-title", "");
    hud_el["b_line1"] = mk(banner, "hud-banner-line", "");
    hud_el["b_line2"] = mk(banner, "hud-banner-sub", "");
    doc.body.appendChild(hroot);
}

impl update_hud {
    if "root" not in hud_el {
        return;
    }
    g = game;
    live = g.running and not g.over;
    set_class("root", "hud hud-live" if live else ("hud hud-over" if g.over else "hud hud-idle"));
    tl = int(Math.floor(g.time_left() + 0.999));
    secs = tl % 60;
    set_text("score", str(g.score));
    set_text("time", f"{tl // 60}:{'0' if secs < 10 else ''}{secs}");
    set_class("time", "hud-value hud-bad" if live and tl <= 15 else "hud-value");
    set_text("packs", f"{g.deliveries}/{MAX_DELIVERIES}");
    for i in range(START_LIVES) {
        set_class(f"life{i}", "hud-pip hud-on" if i < g.lives else "hud-pip");
    }
    hud_el["lives"].setAttribute("aria-label", f"{g.lives} lives");
    for i in range(MAX_WANTED) {
        set_class(f"star{i}", "hud-star hud-on" if i < g.wanted else "hud-star");
    }
    set_class(
        "wanted_card", "hud-card hud-wanted hud-hot" if g.wanted > 0 else "hud-card hud-wanted"
    );
    hud_el["wanted_card"].setAttribute("aria-label", f"Wanted level {g.wanted}");
    if g.chasing {
        why = f": {g.pursuit_reason}" if g.pursuit_reason != "" else "";
        set_text("status", f"Police in pursuit{why} · {int(Math.ceil(g.pursuit_left))}s");
        set_class("status", "hud-card hud-status hud-alert");
    } elif g.pickup is None and g.target is not None {
        set_text("status", "Deliver the package");
        set_class("status", "hud-card hud-status hud-carry");
    } else {
        set_text("status", "Find the package");
        set_class("status", "hud-card hud-status");
    }
    set_text(
        "weapon",
        f"{g.weapon[0].upper() + g.weapon[1:]} · {g.ammo}" if g.weapon != "" else "Unarmed",
    );
    set_class("weapon", "hud-value hud-armed" if g.weapon != "" else "hud-value hud-dim");
    spd = abs(g.speed);
    over_limit = spd > SPEED_LIMIT and not g.on_foot;
    set_text("speed", str(int(spd)));
    set_class("speed", "hud-value hud-big hud-bad" if over_limit else "hud-value hud-big");
    set_text("limit", "on foot" if g.on_foot else f"limit {int(SPEED_LIMIT)}");
    set_class("bar", "hud-bar-fill hud-bad" if over_limit else "hud-bar-fill");
    hud_el["bar"].style.width = f"{int(min(100.0, 100.0 * spd / TOP_SPEED))}%";
    dmg = int(g.damage());
    set_text("dmg_text", "wrecked" if dmg >= 100 else f"{dmg}%");
    set_class("dmg", "hud-bar-fill hud-dmg hud-bad" if dmg >= 60 else "hud-bar-fill hud-dmg");
    hud_el["dmg"].style.width = f"{dmg}%";
    if g.message_left > 0.0 and g.message != "" and live {
        set_text("toast", g.message);
        set_class("toast", "hud-toast hud-show");
    } else {
        set_class("toast", "hud-toast");
    }
    hint = "Shift  run   ·   C  camera" if g.on_foot else "Arrows  drive   ·   C  camera";
    ptxt = g.prompt();
    set_text("prompt", ptxt);
    hud_el["prompt"].hidden = ptxt == "";
    set_text("hint", hint);
    if live {
        set_class("banner", "hud-banner");
    } elif g.over {
        set_text("b_title", "Round over");
        set_text("b_line1", f"Score {g.score}  ·  {g.deliveries} deliveries");
        set_text("b_line2", "Press Enter to play again");
        set_class("banner", "hud-banner hud-show");
    } else {
        set_text("b_title", "Gridlock Courier");
        set_text("b_line1", "Press Enter to start a round");
        set_text(
            "b_line2", "Arrows drive  ·  E in or out of a car  ·  F fire  ·  Shift run  ·  C camera"
        );
        set_class("banner", "hud-banner hud-show");
    }
}

impl install(canvas: any, seed: int, round_end: any, submit: any) {
    game = make_game(seed);
    on_round_end = plain();
    js_set_item(on_round_end, "end", round_end);
    on_submit = submit;
    game_cv = canvas;
    hud_key = "";
    build_hud();
    mini_cv = js_global("document").querySelector("[data-testid=minimap]");
    build_minimap();
    fit_canvas();
    if init_gl(canvas) {
        build_city(game);
    }
    if soft_gl {
        res_scale = 0.75;
        fit_canvas();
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
    js_set_item(api, "debugCrash", lambda { debug_crash(); });
    js_set_item(api, "debugView", lambda (kind: any) { debug_view(kind); });
    js_set_item(api, "sceneStats", lambda -> any { return scene_stats(game); });
    js_set_item(api, "submitScore", lambda (n: any) -> any { return submit_score(n); });
    doc = js_global("document");
    doc.addEventListener("keydown", lambda (e: any) { on_key(e, True); });
    doc.addEventListener("keyup", lambda (e: any) { on_key(e, False); });
    doc.addEventListener("pointerdown", lambda (e: any) { unlock_audio(); });
    doc.addEventListener("click", lambda (e: any) { unlock_audio(); });
    js_global("window").addEventListener("resize", lambda (e: any) { on_resize(); });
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
    wide = 900.0 * Math.tan(FOV / 2.0) * view_aspect;
    for (fwd, lat) in [(900.0, wide), (900.0, -wide)] {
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
    for f in game.officers {
        c.fillStyle = "#9db8ff";
        c.fillRect(f.x * s - 1.5, f.y * s - 1.5, 3, 3);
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

impl pace(dt: float) {
    pace_frames += 1;
    if pace_frames <= 0 {
        pace_time = 0.0;
        return;
    }
    pace_time += dt;
    if pace_frames < 8 {
        return;
    }
    rate = float(pace_frames) / max(0.001, pace_time);
    pace_frames = 0;
    pace_time = 0.0;
    if rate < 21.0 and res_scale > 0.62 {
        res_scale = max(0.62, res_scale - 0.07);
        pace_frames = -2;
    } elif rate > 45.0 and res_scale < 1.0 {
        res_scale = min(1.0, res_scale + 0.07);
        pace_frames = -2;
    }
}
