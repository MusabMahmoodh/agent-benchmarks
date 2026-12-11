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

impl axis_layout(rng: Rng, n: int, choices: list[int], river_w: int) -> list[int] {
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
    river = -1;
    if river_w > 0 and k >= 3 {
        river = 1 + rng.below(k - 2);
        delta = river_w - sizes[river];
        sizes[river] = river_w;
        guard = 0;
        while delta != 0 and guard < 2000 {
            guard = guard + 1;
            j = rng.below(k);
            if j == river {
                continue;
            }
            if delta > 0 and sizes[j] > 2 {
                sizes[j] = sizes[j] - 1;
                delta = delta - 1;
            } elif delta < 0 and sizes[j] < 6 {
                sizes[j] = sizes[j] + 1;
                delta = delta + 1;
            }
        }
    }
    marks = [0 for i in range(n)];
    pos = 2;
    for bi in range(k) {
        for q in range(sizes[bi]) {
            if pos + q < n {
                marks[pos + q] = 2 if bi == river else 1;
            }
        }
        pos = pos + sizes[bi] + 2;
    }
    return marks;
}

impl add_rivers(w: World, cols: list[int], rows: list[int]) {
    for (marks, other, vertical) in [(rows, cols, True), (cols, rows, False)] {
        if 2 not in other {
            continue;
        }
        split = len(marks);
        for i in range(len(marks)) {
            if marks[i] == 2 and split == len(marks) {
                split = i;
            }
        }
        lines: list[int] = [];
        for i in range(len(marks)) {
            if marks[i] == 0 and (i == 0 or marks[i - 1] != 0) {
                lines.append(i);
            }
        }
        lines_a = [i for i in lines if i < split];
        lines_b = [i for i in lines if i > split];
        for group in [lines_a, lines_b] {
            if len(group) == 0 {
                continue;
            }
            keep = [w.rng.next() < 0.6 for g in group];
            if True not in keep {
                keep[w.rng.below(len(group))] = True;
            }
            for gi in range(len(group)) {
                if not keep[gi] {
                    continue;
                }
                for line in [group[gi], group[gi] + 1] {
                    for j in range(len(other)) {
                        if other[j] != 2 {
                            continue;
                        }
                        idx = line * COLS + j if vertical else j * COLS + line;
                        if w.grid[idx] == WATER {
                            w.grid[idx] = 0;
                            w.bridge[idx] = True;
                        }
                    }
                }
            }
        }
    }
}

impl build_city(w: World) {
    cols = axis_layout(w.rng, COLS, [9, 10, 10, 11], 3 + w.rng.below(2));
    rows = axis_layout(w.rng, ROWS, [6, 7, 7, 8], 3 + w.rng.below(2));
    w.grid = [];
    w.shade = [];
    w.bridge = [];
    w.road_tiles = [];
    for r in range(ROWS) {
        for c in range(COLS) {
            if cols[c] == 2 or rows[r] == 2 {
                w.grid.append(WATER);
            } elif cols[c] == 0 or rows[r] == 0 {
                w.grid.append(0);
            } else {
                w.grid.append(1);
            }
            w.shade.append(0);
            w.bridge.append(False);
        }
    }
    add_rivers(w, cols, rows);
    for i in range(COLS * ROWS) {
        if w.grid[i] == 0 and not w.bridge[i] {
            w.road_tiles.append(i);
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

impl terrain_at(x: float, y: float) -> str {
    if not (x >= 0.0 and y >= 0.0 and x < WIDTH and y < HEIGHT) {
        return "block";
    }
    i = int(y // TILE) * COLS + int(x // TILE);
    g = world.grid[i];
    if g == WATER {
        return "water";
    }
    if g == 0 {
        return "bridge" if world.bridge[i] else "road";
    }
    return "block";
}

impl near_bridge(c: int, r: int) -> bool {
    for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        nc = c + dc;
        nr = r + dr;
        if nc >= 0 and nr >= 0 and nc < COLS and nr < ROWS and world.bridge[nr * COLS + nc] {
            return True;
        }
    }
    return False;
}

impl spot_tile(rng: Rng, origin: Spot, min_px: float, max_px: float) -> int {
    tiles = world.road_tiles;
    for attempt in range(120) {
        cand = tiles[rng.below(len(tiles))];
        spot = tile_center(cand);
        dx = origin.x - spot.x;
        dy = origin.y - spot.y;
        d2 = dx * dx + dy * dy;
        if d2 >= min_px * min_px and d2 <= max_px * max_px {
            return cand;
        }
    }
    return far_road_tile(rng, [origin], min_px);
}

impl teleport(x: any, y: any, heading: any) {
    w = world;
    nx = float(x);
    ny = float(y);
    if globalThis.isFinite(nx) and globalThis.isFinite(ny) {
        w.car_x = nx;
        w.car_y = ny;
    }
    h = float(heading) if heading is not None else 0.0;
    w.angle = h if globalThis.isFinite(h) else 0.0;
    w.speed = 0.0;
    w.steer = 0.0;
    w.touching = False;
    w.car_dist_tile = -1;
    sync_player_car();
    update_camera(0.0, True);
}

impl minimap_markers -> any {
    w = world;
    out = [Object.fromEntries([("kind", "player"), ("x", w.car_x), ("y", w.car_y)])];
    for c in w.cops {
        out.append(Object.fromEntries([("kind", "police"), ("x", c.x), ("y", c.y)]));
    }
    for k in w.cars {
        if w.on_foot or k.id != w.car_id {
            out.append(Object.fromEntries([("kind", "car"), ("x", k.x), ("y", k.y)]));
        }
    }
    for p in w.people {
        out.append(Object.fromEntries([("kind", "person"), ("x", p.x), ("y", p.y)]));
    }
    for h in w.helis {
        out.append(Object.fromEntries([("kind", "helicopter"), ("x", h.x), ("y", h.y)]));
    }
    for s in w.stores {
        out.append(Object.fromEntries([("kind", "store"), ("x", s.x), ("y", s.y)]));
    }
    out.append(Object.fromEntries([("kind", "station"), ("x", w.station.x), ("y", w.station.y)]));
    return js_array(out);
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
    return blocked_r(x, y, CAR_R);
}

impl blocked_r(x: float, y: float, size: float) -> bool {
    if x - size < 0 or y - size < 0 or x + size > WIDTH or y + size > HEIGHT {
        return True;
    }
    c0 = int((x - size) // TILE);
    c1 = int((x + size) // TILE);
    r0 = int((y - size) // TILE);
    r1 = int((y + size) // TILE);
    for r in range(r0, r1 + 1) {
        for c in range(c0, c1 + 1) {
            if solid_at(c, r) {
                rad = size;
                if c >= 0 and r >= 0 and c < COLS and r < ROWS and world.grid[r * COLS + c] == WATER and near_bridge(c, r) {
                    rad = min(size, DECK_R);
                }
                left = c * TILE * 1.0;
                top = r * TILE * 1.0;
                nx = min(max(x, left), left + TILE);
                ny = min(max(y, top), top + TILE);
                dx = x - nx;
                dy = y - ny;
                if dx * dx + dy * dy < rad * rad {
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
    world_gen = world_gen + 1;
    cam_ready = False;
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
    place_cars(w);
    place_extras(w);
    pick_rng = Rng(s=mix_seed(seed + 7919));
    w.pickup = tile_center(spot_tile(pick_rng, start, 200.0, 700.0));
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
    w.steer = 0.0;
    w.started = True;
    w.running = True;
    w.over = False;
    w.last_sent = -1;
    show_message("Go! Pick up the yellow package.", 2.5);
    update_camera(0.0, True);
    start_audio();
    update_audio();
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
        try {
            await resp.text();
        } except Exception {
            status = status;
        }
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
    update_audio();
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
    budget = (POLICE_SPEED + (12.0 * world.wanted if chase_car else 0.0)) * dt;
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
    if d > 0.5 {
        want = Math.atan2(dy, dx);
        hd = Math.atan2(Math.sin(want - cop.heading), Math.cos(want - cop.heading));
        cop.heading = cop.heading + hd * (1.0 - Math.exp(-10.0 * dt));
    }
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
    if w.on_foot {
        step_foot(dt);
    } else {
        step_car(dt);
    }
    step_rest(dt);
}

impl step_car(dt: float) {
    w = world;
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
    ds = turn - w.steer;
    max_ds = STEER_RATE * dt;
    if ds > max_ds {
        ds = max_ds;
    } elif ds < -max_ds {
        ds = -max_ds;
    }
    w.steer = w.steer + ds;
    if w.steer != 0.0 and w.speed != 0.0 {
        grip = min(1.0, abs(w.speed) / 60.0);
        sign = 1.0 if w.speed > 0 else -1.0;
        w.angle = w.angle + w.steer * TURN_RATE * grip * sign * dt;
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
    sync_player_car();
}

impl step_rest(dt: float) {
    w = world;
    for k in w.cars {
        if k.traffic and k.driver == 2 {
            move_traffic(k, dt);
        }
    }
    if not w.carrying {
        dx = w.car_x - w.pickup.x;
        dy = w.car_y - w.pickup.y;
        if dx * dx + dy * dy <= REACH_DIST * REACH_DIST {
            pick_up();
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
            w.pickup = tile_center(spot_tile(pick_rng, Spot(x=w.car_x, y=w.car_y), 200.0, 700.0));
            show_message("Delivered! +" + str(100 + bonus), 1.6);
        }
    }
    step_people(dt);
    if w.wanted > 0 {
        w.chasing = True;
    } else {
        w.chasing = (not w.on_foot) and abs(w.speed) > SPEED_LIMIT;
    }
    car_dist: list[int] = [];
    if w.chasing {
        car_tile = tile_of(w.car_x, w.car_y);
        if car_tile != w.car_dist_tile or len(w.car_dist) == 0 {
            w.car_dist = distances_from(car_tile);
            w.car_dist_tile = car_tile;
        }
        car_dist = w.car_dist;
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
        if w.wanted > 0 {
            if w.on_foot or abs(w.speed) < ARREST_SPEED {
                arrest_player();
            }
        } else {
            catch_player();
        }
    }
    if w.running {
        update_wanted(dt);
        step_helis(dt);
    }
    if w.elapsed >= ROUND_SECONDS {
        w.elapsed = ROUND_SECONDS;
        end_round();
    }
}

impl time_left -> float {
    return max(0.0, ROUND_SECONDS - world.elapsed);
}

impl frame(ts: any) {
    last_frame = performance.now();
    tick();
    window.requestAnimationFrame(frame);
}

impl watchdog {
    if performance.now() - last_frame > 250.0 {
        tick();
    }
}

impl tick {
    now: float = performance.now();
    dt = (now - last_tick) / 1000.0;
    last_tick = now;
    if dt > MAX_FRAME_DT {
        if world.running {
            world.elapsed = world.elapsed + min(dt - MAX_FRAME_DT, 1.0);
        }
        dt = MAX_FRAME_DT;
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
    update_camera(dt, not cam_ready);
    update_audio();
    last_draw = now;
    draw();
    draw_minimap();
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
        ("heading", w.angle),
        ("world", Object.fromEntries([("width", WIDTH), ("height", HEIGHT)])),
        ("camera", Object.fromEntries([("x", cam_x), ("y", cam_y), ("z", cam_z)])),
        ("sound", Object.fromEntries([("engine", engine_on), ("siren", siren_on)])),
        ("onFoot", w.on_foot),
        ("carId", JsNull if w.on_foot else w.car_id),
        ("cars", js_array([car_js(k) for k in w.cars])),
        ("carrying", w.carrying),
        ("cameraMode", cam_mode),
        ("cameraDistance", camera_distance()),
        ("people", js_array([point_js(Spot(x=p.x, y=p.y)) for p in w.people])),
        ("wanted", w.wanted),
        ("arrests", w.arrests),
        ("helicopters", js_array([point_js(Spot(x=h.x, y=h.y)) for h in w.helis])),
        ("stores", js_array([Object.fromEntries([("kind", s.kind), ("x", s.x), ("y", s.y)]) for s in w.stores])),
        ("station", point_js(Spot(x=w.station.x, y=w.station.y))),
        ("weapon", JsNull if w.weapon == "" else w.weapon),
    ]);
}

impl press_key(key: any, ms: any) -> any {
    names: list[str] = [];
    if Array.isArray(key) {
        for k in key {
            names.append(key_name(k));
        }
    } else {
        names.append(key_name(key));
    }
    wait_ms = float(ms) if ms is not None else 0.0;
    if not globalThis.isFinite(wait_ms) or wait_ms < 0 {
        wait_ms = 0.0;
    }
    start_audio();
    for name in names {
        was_down = key_down(name);
        pressed[name] = pressed.get(name, 0) + 1;
        if not was_down {
            key_action(name);
        }
    }
    waiter: any = Promise.withResolvers();
    setTimeout(
        lambda {
            for name in names {
                pressed[name] = max(0, pressed.get(name, 0) - 1);
            }
            waiter.resolve(True);
        },
        wait_ms,
    );
    return waiter.promise;
}

impl key_name(raw: any) -> str {
    name = str(raw);
    if len(name) == 1 {
        return name.lower();
    }
    return name;
}

impl key_action(name: str) {
    if name == "e" {
        toggle_car();
    } elif name == "c" {
        toggle_camera();
    }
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
    start_audio();
    if typing_in(e) {
        return;
    }
    if is_arrow(name) {
        e.preventDefault();
        held[name] = True;
    } elif name == "Shift" {
        held[name] = True;
    } elif name == "e" or name == "E" or name == "c" or name == "C" {
        e.preventDefault();
        k = name.lower();
        if not e.repeat and not key_down(k) {
            held[k] = True;
            key_action(k);
        }
        held[k] = True;
    } elif name == "Enter" and (not world.running) {
        e.preventDefault();
        start_round();
    }
}

impl on_key_up(e: any) {
    name = str(e.key);
    if is_arrow(name) or name == "Shift" {
        held[name] = False;
    } elif name == "e" or name == "E" or name == "c" or name == "C" {
        held[name.lower()] = False;
    }
}

impl set_signed_in(flag: bool) {
    signed_in = flag;
}

impl set_score_hook(hook: any) {
    score_hook = hook;
}

impl attach_canvas(canvas: any) {
    init_gl(canvas);
    update_camera(0.0, True);
    draw();
    attach_minimap(document.getElementById("minimap"));
}

impl install_game {
    seed = read_seed();
    if seed is None {
        base_seed = int(Math.floor(Math.random() * 1000000));
    } else {
        base_seed = seed;
    }
    new_world(base_seed);
    update_camera(0.0, True);
    last_tick = performance.now();
    window.addEventListener("keydown", on_key_down);
    window.addEventListener("keyup", on_key_up);
    window.addEventListener("blur", lambda { held.clear(); });
    window.addEventListener("pointerdown", lambda { start_audio(); });
    window.addEventListener("click", lambda { start_audio(); });
    api = Object.fromEntries([
        ("start", lambda { start_round(); }),
        ("press", lambda (key: any, ms: any) -> any { press_key(key, ms) }),
        ("state", lambda -> any { game_state() }),
        ("finish", lambda { end_round(); }),
        ("debugCatch", lambda { police_catch(); }),
        ("debugWanted", lambda (n: any) { set_wanted(int(Math.round(float(n))) if globalThis.isFinite(float(n)) else 0); }),
        ("submitScore", lambda (n: any) -> any { send_score(n) }),
        ("terrain", lambda (x: any, y: any) -> any { terrain_at(float(x), float(y)) }),
        ("minimap", lambda -> any { minimap_markers() }),
        ("debugTeleport", lambda (x: any, y: any, h: any) { teleport(x, y, h); }),
        ("debugPickup", lambda { debug_pickup(); }),
    ]);
    setattr(window as any, "game", api);
    last_frame = performance.now();
    window.requestAnimationFrame(frame);
    setInterval(watchdog, 100);
}
