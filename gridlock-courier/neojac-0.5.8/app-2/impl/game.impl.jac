impl Rng.next -> float {
    self.s = (self.s * 48271) % 2147483647;
    return self.s / 2147483647.0;
}

impl Rng.below(n: int) -> int {
    v = int(self.next() * n);
    if v >= n {
        v = n - 1;
    }
    return v;
}

impl mix_seed(n: int) -> int {
    m = n % 1000003;
    if m < 0 {
        m = m + 1000003;
    }
    s = (m * 2654435 + 12345) % 2147483647;
    if s <= 0 {
        s = s + 2147483646;
    }
    r = Rng(s=s);
    for i in range(8) {
        r.next();
    }
    return r.s;
}

impl read_seed -> int | None {
    query: str = window.location.search;
    if query.startswith("?") {
        query = query[1:];
    }
    for part in query.split("&") {
        bits = part.split("=");
        if len(bits) == 2 and bits[0] == "seed" {
            text = bits[1].strip();
            digits = text[1:] if text.startswith("-") else text;
            if len(digits) > 0 and len(digits) < 16 and digits.isdigit() {
                return int(text);
            }
        }
    }
    return None;
}

impl axis_roads(rng: Rng, n: int, choices: list[int]) -> list[bool] {
    k = choices[rng.below(len(choices))];
    total = n - 2 - 2 * k;
    sizes = [total // k for i in range(k)];
    extra = total - (total // k) * k;
    while extra > 0 {
        i = rng.below(k);
        if sizes[i] < 6 {
            sizes[i] = sizes[i] + 1;
            extra = extra - 1;
        }
    }
    for j in range(k * 2) {
        a = rng.below(k);
        b = rng.below(k);
        if a != b and sizes[a] > 2 and sizes[b] < 6 {
            sizes[a] = sizes[a] - 1;
            sizes[b] = sizes[b] + 1;
        }
    }
    roads = [False for i in range(n)];
    pos = 0;
    roads[0] = True;
    roads[1] = True;
    pos = 2;
    for size in sizes {
        pos = pos + size;
        roads[pos] = True;
        roads[pos + 1] = True;
        pos = pos + 2;
    }
    return roads;
}

impl build_city(w: World) {
    cols = axis_roads(w.rng, COLS, [4, 5, 5, 6]);
    rows = axis_roads(w.rng, ROWS, [3, 3, 4]);
    w.grid = [];
    w.shade = [];
    w.road_tiles = [];
    for r in range(ROWS) {
        for c in range(COLS) {
            if cols[c] or rows[r] {
                w.grid.append(0);
                w.road_tiles.append(r * COLS + c);
            } else {
                w.grid.append(1);
            }
            w.shade.append(0);
        }
    }
    block_id = 0;
    for r in range(ROWS) {
        for c in range(COLS) {
            i = r * COLS + c;
            if w.grid[i] == 1 and w.shade[i] == 0 {
                block_id = block_id + 1;
                kind = 1 + w.rng.below(6);
                if w.rng.next() < 0.15 {
                    kind = 9;
                }
                rr = r;
                while rr < ROWS and w.grid[rr * COLS + c] == 1 {
                    cc = c;
                    while cc < COLS and w.grid[rr * COLS + cc] == 1 {
                        w.shade[rr * COLS + cc] = kind;
                        if kind == 9 {
                            w.grid[rr * COLS + cc] = 2;
                        }
                        cc = cc + 1;
                    }
                    rr = rr + 1;
                }
            }
        }
    }
}

impl tile_center(i: int) -> Spot {
    return Spot(x=(i % COLS) * TILE + TILE / 2.0, y=(i // COLS) * TILE + TILE / 2.0);
}

impl tile_of(x: float, y: float) -> int {
    c = int(x // TILE);
    r = int(y // TILE);
    if c < 0 {
        c = 0;
    }
    if c >= COLS {
        c = COLS - 1;
    }
    if r < 0 {
        r = 0;
    }
    if r >= ROWS {
        r = ROWS - 1;
    }
    return r * COLS + c;
}

impl solid_at(c: int, r: int) -> bool {
    if c < 0 or r < 0 or c >= COLS or r >= ROWS {
        return True;
    }
    return world.grid[r * COLS + c] != 0;
}

impl blocked(x: float, y: float) -> bool {
    if x - CAR_R < 0 or y - CAR_R < 0 or x + CAR_R > WIDTH or y + CAR_R > HEIGHT {
        return True;
    }
    c0 = int((x - CAR_R) // TILE);
    c1 = int((x + CAR_R) // TILE);
    r0 = int((y - CAR_R) // TILE);
    r1 = int((y + CAR_R) // TILE);
    for r in range(r0, r1 + 1) {
        for c in range(c0, c1 + 1) {
            if solid_at(c, r) {
                left = c * TILE * 1.0;
                top = r * TILE * 1.0;
                nx = min(max(x, left), left + TILE);
                ny = min(max(y, top), top + TILE);
                dx = x - nx;
                dy = y - ny;
                if dx * dx + dy * dy < CAR_R * CAR_R {
                    return True;
                }
            }
        }
    }
    return False;
}

impl distances_from(start: int) -> list[int] {
    dist = [-1 for i in range(COLS * ROWS)];
    if world.grid[start] != 0 {
        return dist;
    }
    dist[start] = 0;
    queue = [start];
    head = 0;
    while head < len(queue) {
        cur = queue[head];
        head = head + 1;
        c = cur % COLS;
        r = cur // COLS;
        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            nc = c + dc;
            nr = r + dr;
            if not solid_at(nc, nr) {
                ni = nr * COLS + nc;
                if dist[ni] < 0 {
                    dist[ni] = dist[cur] + 1;
                    queue.append(ni);
                }
            }
        }
    }
    return dist;
}

impl far_road_tile(rng: Rng, avoid: list[Spot], min_px: float) -> int {
    tiles = world.road_tiles;
    best = tiles[rng.below(len(tiles))];
    for attempt in range(60) {
        cand = tiles[rng.below(len(tiles))];
        spot = tile_center(cand);
        ok = True;
        for a in avoid {
            dx = a.x - spot.x;
            dy = a.y - spot.y;
            if dx * dx + dy * dy < min_px * min_px {
                ok = False;
            }
        }
        if ok {
            return cand;
        }
        best = cand;
    }
    return best;
}

impl cop_home_tile(rng: Rng, avoid: list[Spot]) -> int {
    for attempt in range(40) {
        cand = far_road_tile(rng, avoid, 380.0);
        if cand % COLS >= 2 and cand // COLS >= 2 {
            return cand;
        }
    }
    return far_road_tile(rng, avoid, 300.0);
}

impl new_world(seed: int) -> World {
    w = World(seed=seed, rng=Rng(s=mix_seed(seed)));
    world = w;
    build_city(w);
    w.car_x = 32.0;
    w.car_y = 32.0;
    w.angle = 0.0;
    start = Spot(x=w.car_x, y=w.car_y);
    w.cops = [];
    homes: list[Spot] = [start];
    for i in range(POLICE_COUNT) {
        t = cop_home_tile(w.rng, homes);
        spot = tile_center(t);
        homes.append(spot);
        w.cops.append(
            Cop(
                x=spot.x,
                y=spot.y,
                home_x=spot.x,
                home_y=spot.y,
                tx=spot.x,
                ty=spot.y,
                home_dist=distances_from(t),
            ),
        );
    }
    pick_rng = Rng(s=mix_seed(seed + 7919));
    w.pickup = tile_center(far_road_tile(pick_rng, [start], 200.0));
    w.target = Spot();
    w.carrying = False;
    return w;
}

impl reset_cops {
    for cop in world.cops {
        cop.x = cop.home_x;
        cop.y = cop.home_y;
        cop.tx = cop.home_x;
        cop.ty = cop.home_y;
    }
}

impl show_message(text: str, seconds: float) {
    world.message = text;
    world.message_until = world.elapsed + seconds;
}

impl start_round {
    w = new_world(base_seed);
    w.lives = START_LIVES;
    w.score = 0;
    w.deliveries = 0;
    w.collisions = 0;
    w.elapsed = 0.0;
    w.speed = 0.0;
    w.started = True;
    w.running = True;
    w.over = False;
    w.last_sent = -1;
    show_message("Go! Pick up the yellow package.", 2.5);
}

impl send_score(points: any) -> int {
    body = JSON.stringify(Object.fromEntries([("score", points)]));
    headers = Object.fromEntries([("Content-Type", "application/json")]);
    opts = Object.fromEntries([
        ("method", "POST"),
        ("headers", headers),
        ("body", body),
        ("credentials", "same-origin"),
    ]);
    status = 0;
    try {
        resp: any = await fetch("/api/score", opts);
        status = int(resp.status);
    } except Exception {
        status = 0;
    }
    if score_hook is not None {
        await score_hook();
    }
    return status;
}

impl end_round {
    if world.over {
        return;
    }
    world.running = False;
    world.over = True;
    world.chasing = False;
    world.speed = 0.0;
    if signed_in and world.last_sent < 0 {
        world.last_sent = world.score;
        pending = Promise.resolve(send_score(world.score));
    }
}

impl catch_player {
    if not world.started or world.over {
        return;
    }
    world.lives = world.lives - 1;
    world.grace_until = world.elapsed + 3.0;
    reset_cops();
    world.chasing = False;
    if world.lives <= 0 {
        world.lives = 0;
        end_round();
    } else {
        show_message("Caught! " + str(world.lives) + " lives left.", 2.0);
    }
}

impl key_down(name: str) -> bool {
    return held.get(name, False) or pressed.get(name, 0) > 0;
}

impl move_cop(cop: Cop, dist: list[int], chase_car: bool, dt: float) {
    goal_x = world.car_x if chase_car else cop.home_x;
    goal_y = world.car_y if chase_car else cop.home_y;
    here_tile = tile_of(cop.x, cop.y);
    budget = POLICE_SPEED * dt;
    if dist[here_tile] <= 1 or tile_of(goal_x, goal_y) == here_tile {
        cop.tx = goal_x;
        cop.ty = goal_y;
    } else {
        dx = cop.tx - cop.x;
        dy = cop.ty - cop.y;
        if dx * dx + dy * dy < 1.0 or dist[tile_of(cop.tx, cop.ty)] < 0 {
            best = here_tile;
            best_d = dist[here_tile];
            c = here_tile % COLS;
            r = here_tile // COLS;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                nc = c + dc;
                nr = r + dr;
                if not solid_at(nc, nr) {
                    ni = nr * COLS + nc;
                    if dist[ni] >= 0 and dist[ni] < best_d {
                        best = ni;
                        best_d = dist[ni];
                    }
                }
            }
            spot = tile_center(best);
            cop.tx = spot.x;
            cop.ty = spot.y;
        }
    }
    dx = cop.tx - cop.x;
    dy = cop.ty - cop.y;
    d = Math.sqrt(dx * dx + dy * dy);
    if d <= budget or d < 0.001 {
        cop.x = cop.tx;
        cop.y = cop.ty;
    } else {
        cop.x = cop.x + dx / d * budget;
        cop.y = cop.y + dy / d * budget;
    }
}

impl step(dt: float) {
    w = world;
    w.elapsed = w.elapsed + dt;
    w.flash = w.flash + dt;
    up = key_down("ArrowUp");
    down = key_down("ArrowDown");
    left = key_down("ArrowLeft");
    right = key_down("ArrowRight");
    if up {
        if w.speed < 0 {
            w.speed = min(0.0, w.speed + BRAKE * dt);
        } else {
            w.speed = w.speed + ACCEL * dt;
        }
    }
    if down {
        if w.speed > 0 {
            w.speed = max(0.0, w.speed - BRAKE * dt);
        } else {
            w.speed = w.speed - ACCEL * 0.6 * dt;
        }
    }
    if not up and not down {
        if w.speed > 0 {
            w.speed = max(0.0, w.speed - DRAG * dt);
        } elif w.speed < 0 {
            w.speed = min(0.0, w.speed + DRAG * dt);
        }
    }
    w.speed = min(MAX_SPEED, max(-REVERSE_MAX, w.speed));
    turn = 0.0;
    if left {
        turn = turn - 1.0;
    }
    if right {
        turn = turn + 1.0;
    }
    if turn != 0.0 and w.speed != 0.0 {
        grip = min(1.0, abs(w.speed) / 60.0);
        sign = 1.0 if w.speed > 0 else -1.0;
        w.angle = w.angle + turn * TURN_RATE * grip * sign * dt;
    }
    if w.speed != 0.0 {
        nx = w.car_x + Math.cos(w.angle) * w.speed * dt;
        ny = w.car_y + Math.sin(w.angle) * w.speed * dt;
        if blocked(nx, ny) {
            if not w.touching {
                w.collisions = w.collisions + 1;
            }
            w.touching = True;
            w.speed = 0.0;
        } else {
            w.car_x = nx;
            w.car_y = ny;
            if abs(w.speed) >= 30.0 {
                w.touching = False;
            }
        }
    }
    if not w.carrying {
        dx = w.car_x - w.pickup.x;
        dy = w.car_y - w.pickup.y;
        if dx * dx + dy * dy <= REACH_DIST * REACH_DIST {
            w.carrying = True;
            w.picked_at = w.elapsed;
            w.target = tile_center(far_road_tile(pick_rng, [Spot(x=w.car_x, y=w.car_y)], 260.0));
            show_message("Package on board! Deliver it to the green target.", 2.0);
        }
    } else {
        dx = w.car_x - w.target.x;
        dy = w.car_y - w.target.y;
        if dx * dx + dy * dy <= REACH_DIST * REACH_DIST {
            secs = int(w.elapsed - w.picked_at);
            bonus = max(0, 50 - 5 * secs);
            if w.deliveries < MAX_DELIVERIES {
                w.score = w.score + 100 + bonus;
            }
            w.deliveries = w.deliveries + 1;
            w.carrying = False;
            w.pickup = tile_center(far_road_tile(pick_rng, [Spot(x=w.car_x, y=w.car_y)], 200.0));
            show_message("Delivered! +" + str(100 + bonus), 1.6);
        }
    }
    w.chasing = abs(w.speed) > SPEED_LIMIT;
    car_dist: list[int] = [];
    if w.chasing {
        car_dist = distances_from(tile_of(w.car_x, w.car_y));
    }
    caught = False;
    for cop in w.cops {
        if w.chasing {
            move_cop(cop, car_dist, True, dt);
        } else {
            move_cop(cop, cop.home_dist, False, dt);
        }
        dx = cop.x - w.car_x;
        dy = cop.y - w.car_y;
        if dx * dx + dy * dy < CATCH_DIST * CATCH_DIST {
            caught = w.elapsed >= w.grace_until;
        }
    }
    if caught {
        catch_player();
    }
    if w.elapsed >= ROUND_SECONDS {
        w.elapsed = ROUND_SECONDS;
        end_round();
    }
}

impl time_left -> float {
    return max(0.0, ROUND_SECONDS - world.elapsed);
}

impl block_color(kind: int) -> str {
    colors = ["#8d99ae", "#b5838d", "#6d6875", "#a68a64", "#7f5539", "#5e6472", "#9a8c98"];
    return colors[kind % len(colors)];
}

impl draw_car(x: float, y: float, angle: float, body: str, roof: str) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(angle);
    ctx.fillStyle = "rgba(0,0,0,0.35)";
    ctx.fillRect(-10, -6, 22, 14);
    ctx.fillStyle = body;
    ctx.fillRect(-11, -7, 22, 14);
    ctx.fillStyle = roof;
    ctx.fillRect(-4, -5, 9, 10);
    ctx.fillStyle = "#cfe8ff";
    ctx.fillRect(5, -5, 3, 10);
    ctx.fillStyle = "#fff7b0";
    ctx.fillRect(9, -6, 2, 3);
    ctx.fillRect(9, 3, 2, 3);
    ctx.restore();
}

impl draw {
    if ctx is None {
        return;
    }
    w = world;
    ctx.fillStyle = "#3a3d42";
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
    for r in range(ROWS) {
        for c in range(COLS) {
            i = r * COLS + c;
            x = c * TILE;
            y = r * TILE;
            if w.grid[i] == 0 {
                continue;
            }
            if w.grid[i] == 2 {
                ctx.fillStyle = "#4f7d3a";
                ctx.fillRect(x, y, TILE, TILE);
                if (r * 7 + c * 3) % 4 == 0 {
                    ctx.fillStyle = "#2f5d2a";
                    ctx.beginPath();
                    ctx.arc(x + 16, y + 16, 9, 0, 6.2832);
                    ctx.fill();
                }
            } else {
                ctx.fillStyle = "#b9b4a8";
                ctx.fillRect(x, y, TILE, TILE);
                ctx.fillStyle = block_color(w.shade[i]);
                ctx.fillRect(x + 3, y + 3, TILE - 6, TILE - 6);
                ctx.fillStyle = "rgba(255,255,255,0.18)";
                ctx.fillRect(x + 6, y + 6, TILE - 18, 5);
            }
        }
    }
    ctx.fillStyle = "#d8c76a";
    for r in range(ROWS) {
        for c in range(COLS) {
            if w.grid[r * COLS + c] != 0 {
                continue;
            }
            if c + 1 < COLS
                and w.grid[r * COLS + c + 1] == 0
                and (c % 2 == 0)
                and solid_at(c, r - 1)
                and not solid_at(c, r + 1)
            {
                ctx.fillRect(c * TILE + 6, r * TILE + TILE - 1, 18, 2);
            }
            if r + 1 < ROWS
                and w.grid[(r + 1) * COLS + c] == 0
                and (r % 2 == 0)
                and solid_at(c - 1, r)
                and not solid_at(c + 1, r)
            {
                ctx.fillRect(c * TILE + TILE - 1, r * TILE + 6, 2, 18);
            }
        }
    }
    pulse = 4.0 + 3.0 * Math.sin(w.flash * 6.0);
    if not w.carrying {
        ctx.fillStyle = "rgba(255,214,10,0.35)";
        ctx.beginPath();
        ctx.arc(w.pickup.x, w.pickup.y, 14 + pulse, 0, 6.2832);
        ctx.fill();
        ctx.fillStyle = "#ffd60a";
        ctx.fillRect(w.pickup.x - 8, w.pickup.y - 8, 16, 16);
        ctx.strokeStyle = "#7a5c00";
        ctx.lineWidth = 2;
        ctx.strokeRect(w.pickup.x - 8, w.pickup.y - 8, 16, 16);
        ctx.beginPath();
        ctx.moveTo(w.pickup.x, w.pickup.y - 8);
        ctx.lineTo(w.pickup.x, w.pickup.y + 8);
        ctx.stroke();
    } else {
        ctx.strokeStyle = "#38e07b";
        ctx.lineWidth = 4;
        ctx.beginPath();
        ctx.arc(w.target.x, w.target.y, 10 + pulse, 0, 6.2832);
        ctx.stroke();
        ctx.fillStyle = "#38e07b";
        ctx.beginPath();
        ctx.arc(w.target.x, w.target.y, 6, 0, 6.2832);
        ctx.fill();
    }
    for cop in w.cops {
        blink = int(w.flash * 8) % 2 == 0;
        ang = Math.atan2(world.car_y - cop.y, world.car_x - cop.x) if w.chasing else 0.0;
        draw_car(cop.x, cop.y, ang, "#1d3557", "#f1faee");
        if w.chasing {
            ctx.fillStyle = "#ff3b3b" if blink else "#3b7bff";
            ctx.beginPath();
            ctx.arc(cop.x, cop.y, 4, 0, 6.2832);
            ctx.fill();
        }
    }
    if w.elapsed >= w.grace_until or int(w.flash * 10) % 2 == 0 {
        draw_car(w.car_x, w.car_y, w.angle, "#e63946", "#ffb4a2");
    }
    ctx.fillStyle = "rgba(10,12,20,0.5)";
    ctx.fillRect(0, 0, WIDTH, 30);
    ctx.font = "bold 16px sans-serif";
    ctx.textBaseline = "middle";
    ctx.fillStyle = "#ffffff";
    ctx.fillText("Score " + str(w.score), 12, 15);
    ctx.fillText("Time " + str(int(Math.ceil(time_left()))), 140, 15);
    ctx.fillText("Lives " + ("♥ " * w.lives), 250, 15);
    ctx.fillText("Delivered " + str(w.deliveries), 380, 15);
    kmh = int(abs(w.speed) * 0.4);
    ctx.fillStyle = "#ff5c5c" if w.chasing else "#ffffff";
    ctx.fillText("Speed " + str(kmh) + " / limit " + str(int(SPEED_LIMIT * 0.4)), 520, 15);
    ctx.fillStyle = "#ffd60a" if not w.carrying else "#38e07b";
    ctx.fillText("Carrying" if w.carrying else "Find the package", 790, 15);
    overlay = "";
    sub = "";
    if not w.started {
        overlay = "Gridlock Courier";
        sub = "Press Enter or the Start button. Arrows drive. Keep under the limit!";
    } elif w.over {
        overlay = "Round over: " + str(w.score) + " points";
        sub = "Press Enter or Start to drive again.";
    } elif w.message != "" and w.elapsed < w.message_until {
        ctx.fillStyle = "rgba(10,12,20,0.6)";
        ctx.fillRect(WIDTH / 2 - 260, HEIGHT - 52, 520, 34);
        ctx.fillStyle = "#ffffff";
        ctx.textAlign = "center";
        ctx.fillText(w.message, WIDTH / 2, HEIGHT - 35);
        ctx.textAlign = "left";
    }
    if overlay != "" {
        ctx.fillStyle = "rgba(10,12,20,0.7)";
        ctx.fillRect(WIDTH / 2 - 330, HEIGHT / 2 - 60, 660, 120);
        ctx.textAlign = "center";
        ctx.fillStyle = "#ffd60a";
        ctx.font = "bold 32px sans-serif";
        ctx.fillText(overlay, WIDTH / 2, HEIGHT / 2 - 18);
        ctx.fillStyle = "#ffffff";
        ctx.font = "16px sans-serif";
        ctx.fillText(sub, WIDTH / 2, HEIGHT / 2 + 24);
        ctx.textAlign = "left";
    }
}

impl tick {
    now: float = performance.now();
    dt = (now - last_tick) / 1000.0;
    last_tick = now;
    if dt > 0.25 {
        dt = 0.25;
    }
    if dt < 0 {
        dt = 0.0;
    }
    if world.running {
        n = int(Math.ceil(dt / STEP));
        if n > 0 {
            part = dt / n;
            for i in range(n) {
                if world.running {
                    step(part);
                }
            }
        }
    }
    draw();
}

impl point_js(s: Spot | None) -> any {
    if s is None {
        return JsNull;
    }
    return Object.fromEntries([("x", s.x), ("y", s.y)]);
}

impl game_state -> any {
    w = world;
    cops = js_array([point_js(Spot(x=c.x, y=c.y)) for c in w.cops]);
    pickup = point_js(None) if w.carrying else point_js(w.pickup);
    target = point_js(w.target) if w.carrying else point_js(None);
    return Object.fromEntries([
        ("x", w.car_x),
        ("y", w.car_y),
        ("speed", w.speed),
        ("score", w.score),
        ("timeLeft", time_left()),
        ("lives", w.lives),
        ("deliveries", w.deliveries),
        ("over", w.over),
        ("collisions", w.collisions),
        ("pickup", pickup),
        ("target", target),
        ("police", cops),
        ("running", w.running),
        ("chasing", w.chasing),
        ("speedLimit", SPEED_LIMIT),
    ]);
}

impl press_key(key: any, ms: any) -> any {
    name = str(key);
    wait_ms = float(ms) if ms is not None else 0.0;
    pressed[name] = pressed.get(name, 0) + 1;
    waiter: any = Promise.withResolvers();
    setTimeout(
        lambda {
            pressed[name] = max(0, pressed.get(name, 0) - 1);
            waiter.resolve(True);
        },
        wait_ms,
    );
    return waiter.promise;
}

impl is_arrow(name: str) -> bool {
    return name == "ArrowUp" or name == "ArrowDown" or name == "ArrowLeft" or name == "ArrowRight";
}

impl typing_in(e: any) -> bool {
    t: any = e.target;
    if not t {
        return False;
    }
    tag = str(t.tagName or "");
    return tag == "INPUT" or tag == "TEXTAREA" or tag == "BUTTON";
}

impl on_key_down(e: any) {
    name = str(e.key);
    if typing_in(e) {
        return;
    }
    if is_arrow(name) {
        e.preventDefault();
        held[name] = True;
    } elif name == "Enter" and (not world.running) {
        e.preventDefault();
        start_round();
    }
}

impl on_key_up(e: any) {
    name = str(e.key);
    if is_arrow(name) {
        held[name] = False;
    }
}

impl set_signed_in(flag: bool) {
    signed_in = flag;
}

impl set_score_hook(hook: any) {
    score_hook = hook;
}

impl attach_canvas(canvas: any) {
    ctx = canvas.getContext("2d");
    draw();
}

impl install_game {
    seed = read_seed();
    if seed is None {
        base_seed = int(Math.floor(Math.random() * 1000000));
    } else {
        base_seed = seed;
    }
    new_world(base_seed);
    last_tick = performance.now();
    window.addEventListener("keydown", on_key_down);
    window.addEventListener("keyup", on_key_up);
    window.addEventListener("blur", lambda { held.clear(); });
    api = Object.fromEntries([
        ("start", lambda { start_round(); }),
        ("press", lambda (key: any, ms: any) -> any { press_key(key, ms) }),
        ("state", lambda -> any { game_state() }),
        ("finish", lambda { end_round(); }),
        ("debugCatch", lambda { catch_player(); }),
        ("submitScore", lambda (n: any) -> any { send_score(n) }),
    ]);
    setattr(window as any, "game", api);
    setInterval(tick, 16);
}
