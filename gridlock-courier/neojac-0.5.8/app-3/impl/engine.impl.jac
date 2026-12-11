impl Rng.next -> float {
    self.s = (self.s * 48271) % 2147483647;
    return (self.s - 1) / 2147483646.0;
}

impl Rng.upto(n: int) -> int {
    k = int(self.next() * n);
    return k if k < n else n - 1;
}

impl tile_of(v: float) -> int {
    return int(v / TILE) if v >= 0.0 else -1;
}

impl center(c: int) -> float {
    return (c + 0.5) * TILE;
}

impl dist(ax: float, ay: float, qx: float, qy: float) -> float {
    return ((ax - qx) * (ax - qx) + (ay - qy) * (ay - qy)) ** 0.5;
}

impl lines(rng: Rng, count: int) -> list[int] {
    found: list[int] = [];
    at = rng.upto(2);
    while at + 1 <= count - 1 {
        found.append(at);
        at = at + 2 + 3 + rng.upto(3);
    }
    return found;
}

impl Game.setup(seed: int) {
    self.seed = seed;
    self.build_city();
    self.reset_round();
}

impl Game.build_city {
    self.norm = self.seed % 2147483646 + 1;
    city_rng = Rng(s=self.norm);
    for i in range(5) {
        city_rng.next();
    }
    cols = lines(city_rng, COLS);
    rows = lines(city_rng, ROWS);
    self.make_rivers(city_rng);
    vmin = COLS;
    vmax = 0;
    for v in self.river_v {
        vmin = min(vmin, v);
        vmax = max(vmax, v + 2);
    }
    hmin = ROWS;
    hmax = 0;
    for v in self.river_h {
        hmin = min(hmin, v);
        hmax = max(hmax, v + 2);
    }
    self.road_cols = [rc for rc in cols if rc + 1 < vmin - 1 or rc > vmax + 1];
    self.road_rows = [rr for rr in rows if rr + 1 < hmin - 1 or rr > hmax + 1];
    grid: list[int] = [];
    shade: list[int] = [];
    for r in range(ROWS) {
        for c in range(COLS) {
            road = False;
            for rc in self.road_cols {
                if c == rc or c == rc + 1 {
                    road = True;
                }
            }
            for rr in self.road_rows {
                if r == rr or r == rr + 1 {
                    road = True;
                }
            }
            grid.append(1 if road else 0);
            shade.append(city_rng.upto(6));
        }
    }
    band_of: list[int] = [-1 for i in range(ROWS)];
    for rr in self.road_rows {
        band_of[rr] = rr;
        band_of[rr + 1] = rr;
    }
    for r in range(ROWS) {
        lo = self.river_v[r];
        hi = lo + 2;
        if band_of[r] >= 0 {
            rr = band_of[r];
            lo = min(self.river_v[rr], self.river_v[rr + 1]);
            hi = max(self.river_v[rr], self.river_v[rr + 1]) + 2;
        }
        for c in range(lo, hi + 1) {
            grid[r * COLS + c] = 2 if grid[r * COLS + c] == 1 else 3;
        }
    }
    cband: list[int] = [-1 for i in range(COLS)];
    for rc in self.road_cols {
        cband[rc] = rc;
        cband[rc + 1] = rc;
    }
    for c in range(COLS) {
        lo = self.river_h[c];
        hi = lo + 2;
        if cband[c] >= 0 {
            rc = cband[c];
            lo = min(self.river_h[rc], self.river_h[rc + 1]);
            hi = max(self.river_h[rc], self.river_h[rc + 1]) + 2;
        }
        for r in range(lo, hi + 1) {
            grid[r * COLS + c] = 2 if grid[r * COLS + c] == 1 else 3;
        }
    }
    mid = self.road_rows[int(len(self.road_rows) / 2)];
    hmid = (hmin + hmax) / 2.0;
    vmid = (vmin + vmax) / 2.0;
    top = [rr for rr in self.road_rows if rr < hmid];
    bot = [rr for rr in self.road_rows if rr > hmid];
    cand = [rr for rr in (top if len(top) >= 2 else []) + (bot if len(bot) >= 2 else []) if rr != mid];
    if len(cand) > 0 {
        rr = cand[city_rng.upto(len(cand))];
        for r in [rr, rr + 1] {
            for c in range(COLS) {
                if grid[r * COLS + c] == 2 {
                    grid[r * COLS + c] = 3;
                }
            }
        }
    }
    lef = [rc for rc in self.road_cols if rc < vmid];
    rig = [rc for rc in self.road_cols if rc > vmid];
    cand = [rc for rc in (lef if len(lef) >= 2 else []) + (rig if len(rig) >= 2 else [])];
    if len(cand) > 0 {
        rc = cand[city_rng.upto(len(cand))];
        for c in [rc, rc + 1] {
            for r in range(ROWS) {
                if grid[r * COLS + c] == 2 {
                    grid[r * COLS + c] = 3;
                }
            }
        }
    }
    self.grid = grid;
    self.shade = shade;
    self.start_y = (mid + 1) * TILE;
    self.start_x = (self.road_cols[0] + 1) * TILE;
    self.spots_rng = Rng(s=(self.norm * 7 + 3) % 2147483647 + 1);
    starts: list[Spot] = [];
    home = [Spot(x=self.start_x, y=self.start_y)];
    for i in range(COPS) {
        s = self.pick_spot(home + starts, 420.0);
        starts.append(s);
    }
    self.cop_starts = starts;
    self.place_sites();
}

impl Game.make_rivers(rng: Rng) {
    base = int(COLS * 0.36) + rng.upto(int(COLS * 0.26));
    off = 0;
    last = 0;
    rv: list[int] = [];
    for r in range(ROWS) {
        if r - last >= 3 and rng.next() < 0.35 {
            step = 1 if rng.next() < 0.5 else -1;
            if abs(off + step) > 2 {
                step = 0 - step;
            }
            off = off + step;
            last = r;
        }
        rv.append(base + off);
    }
    self.river_v = rv;
    base = int(ROWS * 0.28) + rng.upto(int(ROWS * 0.4));
    off = 0;
    last = 0;
    rh: list[int] = [];
    for c in range(COLS) {
        if c - last >= 3 and rng.next() < 0.3 {
            step = 1 if rng.next() < 0.5 else -1;
            if abs(off + step) > 2 {
                step = 0 - step;
            }
            off = off + step;
            last = c;
        }
        rh.append(base + off);
    }
    self.river_h = rh;
}

impl Game.cell(c: int, r: int) -> int {
    if c < 0 or r < 0 or c >= COLS or r >= ROWS {
        return -1;
    }
    return self.grid[r * COLS + c];
}

impl Game.terrain(px: float, py: float) -> str {
    if not (px >= 0.0 and py >= 0.0 and px < W and py < H) {
        return "block";
    }
    v = self.cell(tile_of(px), tile_of(py));
    if v == 1 {
        return "road";
    }
    if v == 2 {
        return "bridge";
    }
    if v == 3 {
        return "water";
    }
    return "block";
}

impl Game.teleport(px: float, py: float, heading: float) {
    self.advance(performance.now());
    self.x = px;
    self.y = py;
    self.angle = heading;
    self.speed = 0.0;
    self.touching = False;
    self.sync_car();
    self.cam_x = px;
    self.cam_y = py;
    self.cam_yaw = heading;
    self.frame_angle = heading;
    self.hud_sig = "";
}

impl Game.markers -> list[dict[str, any]] {
    self.advance(performance.now());
    out: list[dict[str, any]] = [{"kind": "player", "x": self.x, "y": self.y}];
    for car in self.cars {
        if car.id != self.car_id {
            out.append({"kind": "car", "x": car.x, "y": car.y});
        }
    }
    for cop in self.cops {
        out.append({"kind": "police", "x": cop.x, "y": cop.y});
    }
    for p in self.people {
        out.append({"kind": "person", "x": p.x, "y": p.y});
    }
    for h in self.helis {
        out.append({"kind": "helicopter", "x": h.x, "y": h.y});
    }
    return out;
}

impl Game.is_road(c: int, r: int) -> bool {
    if c < 0 or r < 0 or c >= COLS or r >= ROWS {
        return False;
    }
    v = self.grid[r * COLS + c];
    return v == 1 or v == 2;
}

impl Game.solid(qx: float, qy: float) -> bool {
    if qx < 0.0 or qy < 0.0 or qx >= W or qy >= H {
        return True;
    }
    return not self.is_road(tile_of(qx), tile_of(qy));
}

impl Game.move_blocked(px: float, py: float, nx: float, ny: float) -> bool {
    if self.solid(nx, ny) {
        return True;
    }
    d = dist(px, py, nx, ny);
    if d <= 0.0 {
        return False;
    }
    ux = (nx - px) / d;
    uy = (ny - py) / d;
    if self.solid(nx + ux * CAR_R, ny + uy * CAR_R) {
        return True;
    }
    return False;
}

impl Game.blocked(px: float, py: float) -> bool {
    for k in range(9) {
        ox = 0.0;
        oy = 0.0;
        if k > 0 {
            a = (k - 1) * PI / 4.0;
            ox = CAR_R * Math.cos(a);
            oy = CAR_R * Math.sin(a);
        }
        qx = px + ox;
        qy = py + oy;
        if qx < 0.0 or qy < 0.0 or qx >= W or qy >= H {
            return True;
        }
        if not self.is_road(tile_of(qx), tile_of(qy)) {
            return True;
        }
    }
    return False;
}

impl Game.road_spots -> list[Spot] {
    found: list[Spot] = [];
    for r in range(ROWS) {
        for c in range(COLS) {
            if r >= 1 and self.grid[r * COLS + c] == 1 {
                found.append(Spot(x=center(c), y=center(r)));
            }
        }
    }
    return found;
}

impl Game.pick_spot(away: list[Spot], gap: float) -> Spot {
    spots = self.road_spots();
    best = spots[0];
    best_d = -1.0;
    for tries in range(60) {
        s = spots[self.spots_rng.upto(len(spots))];
        near = 99999.0;
        for a in away {
            d = dist(s.x, s.y, a.x, a.y);
            if d < near {
                near = d;
            }
        }
        if near >= gap {
            return s;
        }
        if near > best_d {
            best_d = near;
            best = s;
        }
    }
    return best;
}

impl Game.pick_near(away: list[Spot], gap: float, far: float) -> Spot {
    spots = self.road_spots();
    o = away[0];
    best = spots[0];
    best_d = -1.0;
    for tries in range(80) {
        s = spots[self.spots_rng.upto(len(spots))];
        near = 99999.0;
        for a in away {
            d = dist(s.x, s.y, a.x, a.y);
            if d < near {
                near = d;
            }
        }
        if near >= gap and dist(s.x, s.y, o.x, o.y) <= far {
            return s;
        }
        if near >= gap and best_d < 0.0 {
            best_d = near;
            best = s;
        }
    }
    if best_d < 0.0 {
        return self.pick_spot(away, gap);
    }
    return best;
}

impl Game.reset_round {
    self.spots_rng = Rng(s=(self.norm * 13 + 11) % 2147483647 + 1);
    self.x = self.start_x;
    self.y = self.start_y;
    self.angle = 0.0;
    self.speed = 0.0;
    self.score = 0;
    self.t = 0.0;
    self.lives = START_LIVES;
    self.deliveries = 0;
    self.collisions = 0;
    self.touching = False;
    self.grace = 0.0;
    self.flash = 0.0;
    self.flash_text = "";
    self.target = None;
    self.picked_at = 0.0;
    self.pickup = self.pick_near([Spot(x=self.x, y=self.y)], 220.0, 900.0);
    cops: list[Cop] = [];
    for s in self.cop_starts {
        cops.append(
            Cop(
                x=s.x,
                y=s.y,
                hx=s.x,
                hy=s.y,
                tx=s.x,
                ty=s.y,
                home=self.flood(tile_of(s.x), tile_of(s.y)),
            ),
        );
    }
    self.cops = cops;
    self.spawn_cars();
    self.wanted = 0;
    self.arrests = 0;
    self.weapon = "";
    self.steals = 0;
    self.helis = [];
    self.heli_rng = Rng(s=(self.norm * 53 + 17) % 2147483647 + 1);
    self.spawn_people();
    self.chase_field = [];
    self.field_age = 99.0;
    self.chasing = False;
    self.cam_yaw = self.angle;
    self.frame_angle = self.angle;
    self.cam_x = self.x;
    self.cam_y = self.y;
}

impl Game.start {
    self.audio.unlock();
    self.reset_round();
    self.running = True;
    self.over = False;
    self.started = True;
    self.last_ms = performance.now();
    self.acc = 0.0;
}

impl Game.finish {
    self.advance(performance.now());
    if self.running {
        self.end_round();
    } elif not self.over {
        self.over = True;
    }
}

impl Game.end_round {
    if not self.running {
        return;
    }
    self.running = False;
    self.over = True;
    self.speed = 0.0;
    self.chasing = False;
    self.update_sound();
    if self.on_over is not None {
        js_promise(self.on_over(self.score));
    }
}

impl Game.catch_car {
    if not self.running {
        return;
    }
    self.lives = self.lives - 1;
    for cop in self.cops {
        cop.x = cop.hx;
        cop.y = cop.hy;
        cop.tx = cop.hx;
        cop.ty = cop.hy;
    }
    self.grace = GRACE;
    self.chasing = False;
    self.flash = 1.5;
    self.flash_text = "CAUGHT!  -1 life";
    if self.lives <= 0 {
        self.lives = 0;
        self.end_round();
    }
}

impl Game.key_down(k: str) -> bool {
    return self.keys.get(k, False) or self.held.get(k, 0) > 0;
}

impl Game.advance(now: float) {
    if self.last_ms < 0.0 {
        self.last_ms = now;
        return;
    }
    gap = (now - self.last_ms) / 1000.0;
    self.last_ms = now;
    if gap <= 0.0 {
        self.update_sound();
        return;
    }
    if gap > 1.0 {
        gap = 1.0;
    }
    n = int(Math.ceil(gap / STEP));
    if n < 1 {
        n = 1;
    }
    dt = gap / n;
    for i in range(n) {
        self.step(dt);
    }
    da = self.angle - self.frame_angle;
    if da > MAX_TURN_STEP {
        self.angle = self.frame_angle + MAX_TURN_STEP;
    } elif da < 0.0 - MAX_TURN_STEP {
        self.angle = self.frame_angle - MAX_TURN_STEP;
    }
    self.update_sound();
}

impl Game.step(dt: float) {
    if self.flash > 0.0 {
        self.flash = self.flash - dt;
    }
    self.step_input();
    self.follow_camera(dt);
    self.step_people(dt);
    if not self.running {
        return;
    }
    self.t = self.t + dt;
    if self.t >= ROUND_SECONDS {
        self.t = ROUND_SECONDS;
        self.end_round();
        return;
    }
    if self.on_foot {
        self.step_foot(dt);
    } else {
        self.step_car(dt);
        self.sync_car();
    }
    self.step_traffic(dt);
    self.step_goals();
    self.step_police(dt);
    if self.running {
        self.step_helis(dt);
    }
}

impl Game.step_car(dt: float) {
    up = self.key_down("ArrowUp");
    down = self.key_down("ArrowDown");
    left = self.key_down("ArrowLeft");
    right = self.key_down("ArrowRight");
    v = self.speed;
    if up and not down {
        if v < 0.0 {
            v = v + BRAKE * dt;
        } else {
            v = v + ACCEL * dt;
        }
    } elif down and not up {
        if v > 0.0 {
            v = v - BRAKE * dt;
            if v < 0.0 {
                v = 0.0;
            }
        } else {
            v = v - ACCEL * 0.6 * dt;
        }
    } elif v > 0.0 {
        v = v - DRAG * dt;
        if v < 0.0 {
            v = 0.0;
        }
    } elif v < 0.0 {
        v = v + DRAG * dt;
        if v > 0.0 {
            v = 0.0;
        }
    }
    if v > MAX_FWD {
        v = MAX_FWD;
    }
    if v < -MAX_REV {
        v = -MAX_REV;
    }
    turn = 0.0;
    if left {
        turn = turn - 1.0;
    }
    if right {
        turn = turn + 1.0;
    }
    if turn != 0.0 {
        sign = -1.0 if v < 0.0 else 1.0;
        self.angle = self.angle + turn * sign * TURN * dt;
    }
    self.speed = v;
    if v == 0.0 {
        return;
    }
    nx = self.x + Math.cos(self.angle) * v * dt;
    ny = self.y + Math.sin(self.angle) * v * dt;
    if self.move_blocked(self.x, self.y, nx, ny) {
        if not self.touching {
            self.collisions = self.collisions + 1;
            self.flash = 0.6;
            self.flash_text = "CRASH!";
        }
        self.touching = True;
        self.speed = 0.0;
    } else {
        self.x = nx;
        self.y = ny;
        self.touching = False;
    }
}

impl Game.step_goals {
    p = self.pickup;
    if p is not None {
        if dist(self.x, self.y, p.x, p.y) <= GRAB_R {
            self.grab_package();
        }
        return;
    }
    g = self.target;
    if g is not None and dist(self.x, self.y, g.x, g.y) <= GRAB_R {
        secs = int(self.t - self.picked_at);
        bonus = 50 - 5 * secs;
        if bonus < 0 {
            bonus = 0;
        }
        self.target = None;
        if self.deliveries < MAX_DELIVERIES {
            self.deliveries = self.deliveries + 1;
            self.score = self.score + 100 + bonus;
            self.last_gain = 100 + bonus;
            self.flash = 1.2;
            self.flash_text = f"DELIVERED  +{100 + bonus}";
        }
        if self.deliveries < MAX_DELIVERIES {
            self.pickup = self.pick_near([g, Spot(x=self.x, y=self.y)], 220.0, 900.0);
        }
    }
}

impl Game.flood(sc: int, sr: int) -> list[int] {
    field: list[int] = [];
    for i in range(COLS * ROWS) {
        field.append(-1);
    }
    if not self.is_road(sc, sr) {
        return field;
    }
    field[sr * COLS + sc] = 0;
    queue: list[int] = [sr * COLS + sc];
    head = 0;
    while head < len(queue) {
        cur = queue[head];
        head = head + 1;
        c = cur % COLS;
        r = int(cur / COLS);
        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            nc = c + dc;
            nr = r + dr;
            if self.is_road(nc, nr) and field[nr * COLS + nc] < 0 {
                field[nr * COLS + nc] = field[cur] + 1;
                queue.append(nr * COLS + nc);
            }
        }
    }
    return field;
}

impl Game.move_cop(cop: Cop, field: list[int], sp: float, dt: float) {
    budget = sp * dt;
    guard = 0;
    while budget > 0.0 and guard < 4 {
        guard = guard + 1;
        d = dist(cop.x, cop.y, cop.tx, cop.ty);
        if d < 0.5 {
            c = tile_of(cop.x);
            r = tile_of(cop.y);
            here_d = field[r * COLS + c] if self.is_road(c, r) else -1;
            best_c = c;
            best_r = r;
            best_v = here_d;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                nc = c + dc;
                nr = r + dr;
                if self.is_road(nc, nr) {
                    v = field[nr * COLS + nc];
                    if v >= 0 and (best_v < 0 or v < best_v) {
                        best_v = v;
                        best_c = nc;
                        best_r = nr;
                    }
                }
            }
            if best_c == c and best_r == r {
                return;
            }
            cop.tx = center(best_c);
            cop.ty = center(best_r);
            d = dist(cop.x, cop.y, cop.tx, cop.ty);
        }
        if d <= budget {
            cop.x = cop.tx;
            cop.y = cop.ty;
            budget = budget - d;
        } else {
            cop.x = cop.x + (cop.tx - cop.x) / d * budget;
            cop.y = cop.y + (cop.ty - cop.y) / d * budget;
            budget = 0.0;
        }
    }
}

impl Game.step_police(dt: float) {
    if self.grace > 0.0 {
        self.grace = self.grace - dt;
    }
    speeding = abs(self.speed) > LIMIT and not self.on_foot;
    chasing = (speeding or self.wanted > 0) and self.grace <= 0.0;
    self.chasing = chasing;
    hunt = POLICE_SPEED;
    if self.wanted > 0 {
        hunt = max(POLICE_SPEED, HUNT_SPEED + 12.0 * self.wanted);
    }
    if chasing {
        self.field_age = self.field_age + dt;
        if self.field_age > 0.2 or len(self.chase_field) == 0 {
            self.chase_field = self.flood(tile_of(self.x), tile_of(self.y));
            self.field_age = 0.0;
        }
    }
    for cop in self.cops {
        if chasing {
            if tile_of(cop.x) == tile_of(self.x) and tile_of(cop.y) == tile_of(self.y) {
                d = dist(cop.x, cop.y, self.x, self.y);
                step = hunt * dt;
                if d > step {
                    cop.x = cop.x + (self.x - cop.x) / d * step;
                    cop.y = cop.y + (self.y - cop.y) / d * step;
                }
                cop.tx = cop.x;
                cop.ty = cop.y;
            } else {
                self.move_cop(cop, self.chase_field, hunt, dt);
            }
        } elif dist(cop.x, cop.y, cop.hx, cop.hy) > 0.5 {
            self.move_cop(cop, cop.home, POLICE_HOME_SPEED, dt);
        }
    }
    self.turn_cops(dt);
    for cop in self.cops {
        if self.running and dist(cop.x, cop.y, self.x, self.y) < CATCH_R {
            if self.wanted > 0 and (self.on_foot or abs(self.speed) < ARREST_SPEED) {
                self.arrest();
                return;
            }
            if speeding and self.grace <= 0.0 {
                self.catch_car();
                return;
            }
        }
    }
}

impl Game.state -> dict[str, any] {
    self.advance(performance.now());
    pk: any = JsNull;
    tg: any = JsNull;
    p = self.pickup;
    if p is not None {
        pk = {"x": p.x, "y": p.y};
    }
    g = self.target;
    if g is not None {
        tg = {"x": g.x, "y": g.y};
    }
    cops: list[dict[str, float]] = [];
    for cop in self.cops {
        cops.append({"x": cop.x, "y": cop.y});
    }
    left = ROUND_SECONDS - self.t;
    cam = self.camera_pos();
    cars: list[dict[str, any]] = [];
    for car in self.cars {
        cars.append({"id": car.id, "x": car.x, "y": car.y, "occupied": car.occupied, "heading": car.ang, "parked": not car.driving});
    }
    cid: any = JsNull;
    if not self.on_foot and self.car_id >= 0 {
        cid = self.car_id;
    }
    return {
        "x": self.x,
        "y": self.y,
        "speed": abs(self.speed),
        "score": self.score,
        "timeLeft": left,
        "lives": self.lives,
        "deliveries": self.deliveries,
        "over": self.over,
        "running": self.running,
        "collisions": self.collisions,
        "pickup": pk,
        "target": tg,
        "police": cops,
        "speedLimit": LIMIT,
        "seed": self.seed,
        "world": {"width": W, "height": H},
        "heading": self.angle,
        "camera": {"x": cam[0], "y": cam[1], "z": cam[2]},
        "chasing": self.chasing and self.running,
        "sound": {"engine": self.audio.engine_on, "siren": self.audio.siren_on},
        "onFoot": self.on_foot,
        "carId": cid,
        "cars": cars,
        "carrying": self.target is not None,
        "cameraMode": self.cam_mode,
        "cameraDistance": self.camera_distance(),
        "people": [{"x": p.x, "y": p.y} for p in self.people],
        "wanted": self.wanted,
        "arrests": self.arrests,
        "helicopters": [{"x": h.x, "y": h.y, "z": HELI_ALT} for h in self.helis],
        "stores": [{"kind": s.kind, "x": s.x, "y": s.y} for s in self.stores],
        "stations": [{"x": s.x, "y": s.y} for s in self.stations],
        "weapon": self.weapon if self.weapon != "" else JsNull,
    };
}

impl Game.draw_city {
    g: any = self.city.getContext("2d");
    roofs = ["#6b7385", "#7d6a83", "#5f7b76", "#8a7660", "#697a90", "#766f68"];
    for r in range(ROWS) {
        for c in range(COLS) {
            v = self.cell(c, r);
            col = "#2b2f38";
            if v == 1 {
                col = "#c9ccd4";
            } elif v == 2 {
                col = "#e8c36a";
            } elif v == 3 {
                col = "#2f86e0";
            } elif self.site_at(c, r) is not None {
                col = "#ff8c1a" if len([q for q in self.stores if q.bc == c and q.br == r]) > 0 else "#3d6bff";
            } elif near_water(self, c, r) {
                col = "#3f8a48";
            } else {
                col = roofs[self.shade[r * COLS + c]];
            }
            g.fillStyle = col;
            g.fillRect(c * 4, r * 4, 4, 4);
        }
    }
}

impl Game.draw_hud {
    g = self.ctx;
    g.clearRect(0, 0, 960, 640);
    g.fillStyle = "rgba(10,12,18,0.72)";
    g.fillRect(0, 0, 960, 34);
    g.font = "bold 16px sans-serif";
    g.textBaseline = "middle";
    g.textAlign = "left";
    left = ROUND_SECONDS - self.t;
    g.fillStyle = "#ff6b5a" if left < 15.0 and self.running else "#f4f4f4";
    g.fillText(f"TIME {int(Math.ceil(left))}", 14, 17);
    g.fillStyle = "#f4f4f4";
    g.fillText("LIVES", 120, 17);
    for i in range(START_LIVES) {
        g.fillStyle = "#ff4d6d" if i < self.lives else "#555a66";
        g.beginPath();
        g.arc(186 + i * 20, 17, 7, 0, PI * 2);
        g.fill();
    }
    g.fillStyle = "#ffd34d";
    g.fillText(f"SCORE {self.score}", 270, 17);
    g.fillStyle = "#f4f4f4";
    g.fillText(f"DELIVERIES {self.deliveries}/{MAX_DELIVERIES}", 420, 17);
    kmh = int(abs(self.speed) / 2.0);
    over_limit = abs(self.speed) > LIMIT;
    g.fillStyle = "#ff4d4d" if over_limit else "#9be7a8";
    g.fillText(f"SPEED {kmh}  LIMIT {int(LIMIT / 2.0)}", 640, 17);
    g.textAlign = "right";
    g.fillStyle = "#9aa3b5";
    g.fillText(f"SEED {self.seed}", 948, 17);
    g.textAlign = "left";
    g.fillStyle = "rgba(10,12,18,0.66)";
    g.fillRect(0, 612, 690, 28);
    g.font = "bold 14px sans-serif";
    g.fillStyle = "#9be7a8" if self.on_foot else "#f4f4f4";
    where = "ON FOOT  -  arrows walk, Shift runs, E gets in a car" if self.on_foot else "IN CAR  -  E gets out";
    if self.near_store() is not None {
        where = "ON FOOT  -  E steals a weapon from the store";
    }
    if self.target is not None {
        where = where + "  -  carrying package";
    }
    g.fillText(where, 12, 626);
    g.textAlign = "right";
    g.fillStyle = "#9aa3b5";
    g.fillText("C camera: " + ("first person" if self.cam_mode == "first" else "chase"), 680, 626);
    self.draw_wanted();
    g.font = "bold 16px sans-serif";
    g.textAlign = "center";
    if self.flash > 0.0 and self.flash_text != "" {
        g.font = "bold 28px sans-serif";
        g.fillStyle = "rgba(0,0,0,0.55)";
        g.fillRect(330, 290, 300, 50);
        g.fillStyle = "#ffffff";
        g.fillText(self.flash_text, 480, 316);
    }
    if not self.running {
        g.fillStyle = "rgba(8,10,16,0.72)";
        g.fillRect(180, 210, 600, 220);
        g.fillStyle = "#ffd34d";
        g.font = "bold 40px sans-serif";
        g.fillText("ROUND OVER" if self.over else "GRIDLOCK COURIER", 480, 262);
        g.font = "18px sans-serif";
        g.fillStyle = "#f4f4f4";
        if self.over {
            g.fillText(f"Score {self.score}  -  {self.deliveries} deliveries", 480, 312);
        } else {
            g.fillText("Pick up packages and deliver them before time runs out.", 480, 312);
        }
        g.fillText("Arrows drive.  Stay under the limit or the police give chase.", 480, 344);
        g.fillStyle = "#9be7a8";
        g.fillText("Press Enter or the Start button to play", 480, 392);
    }
    g.textAlign = "left";
}

impl Game.turn_cops(dt: float) {
    k = 1.0 - Math.exp(0.0 - 10.0 * dt);
    for cop in self.cops {
        want = cop.ang;
        if self.chasing {
            if dist(cop.x, cop.y, self.x, self.y) > 1.0 {
                want = Math.atan2(self.y - cop.y, self.x - cop.x);
            }
        } elif dist(cop.x, cop.y, cop.tx, cop.ty) > 0.5 {
            want = Math.atan2(cop.ty - cop.y, cop.tx - cop.x);
        }
        d = want - cop.ang;
        while d > PI {
            d = d - 2.0 * PI;
        }
        while d < 0.0 - PI {
            d = d + 2.0 * PI;
        }
        cop.ang = cop.ang + d * k;
    }
}
