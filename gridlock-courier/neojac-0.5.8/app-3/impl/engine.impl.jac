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
    self.road_cols = lines(city_rng, COLS);
    self.road_rows = lines(city_rng, ROWS);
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
    self.grid = grid;
    self.shade = shade;
    mid = self.road_rows[int(len(self.road_rows) / 2)];
    self.start_y = (mid + 1) * TILE;
    self.start_x = (self.road_cols[0] + 1) * TILE;
    self.spots_rng = Rng(s=(self.norm * 7 + 3) % 2147483647 + 1);
    starts: list[Spot] = [];
    home = [Spot(x=self.start_x, y=self.start_y)];
    for i in range(3) {
        s = self.pick_spot(home + starts, 330.0);
        starts.append(s);
    }
    self.cop_starts = starts;
}

impl Game.is_road(c: int, r: int) -> bool {
    if c < 0 or r < 0 or c >= COLS or r >= ROWS {
        return False;
    }
    return self.grid[r * COLS + c] == 1;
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
            if r >= 1 and self.is_road(c, r) {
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
    self.pickup = self.pick_spot([Spot(x=self.x, y=self.y)], 220.0);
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
    self.chase_field = [];
    self.field_age = 99.0;
}

impl Game.start {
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
        return;
    }
    if gap > 1.0 {
        gap = 1.0;
    }
    self.acc = self.acc + gap;
    while self.acc >= STEP {
        self.acc = self.acc - STEP;
        self.step(STEP);
    }
}

impl Game.step(dt: float) {
    if self.flash > 0.0 {
        self.flash = self.flash - dt;
    }
    if not self.running {
        return;
    }
    self.t = self.t + dt;
    if self.t >= ROUND_SECONDS {
        self.t = ROUND_SECONDS;
        self.end_round();
        return;
    }
    self.step_car(dt);
    self.step_goals();
    self.step_police(dt);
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
    if self.blocked(nx, ny) {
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
            self.pickup = None;
            self.picked_at = self.t;
            self.target = self.pick_spot([p, Spot(x=self.x, y=self.y)], 260.0);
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
            self.pickup = self.pick_spot([g, Spot(x=self.x, y=self.y)], 220.0);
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
    chasing = abs(self.speed) > LIMIT and self.grace <= 0.0;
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
                step = POLICE_SPEED * dt;
                if d > step {
                    cop.x = cop.x + (self.x - cop.x) / d * step;
                    cop.y = cop.y + (self.y - cop.y) / d * step;
                }
                cop.tx = cop.x;
                cop.ty = cop.y;
            } else {
                self.move_cop(cop, self.chase_field, POLICE_SPEED, dt);
            }
        } elif dist(cop.x, cop.y, cop.hx, cop.hy) > 0.5 {
            self.move_cop(cop, cop.home, POLICE_HOME_SPEED, dt);
        }
    }
    for cop in self.cops {
        if self.running and dist(cop.x, cop.y, self.x, self.y) < CATCH_R {
            self.catch_car();
            return;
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
    };
}

impl Game.attach(canvas: any) {
    self.canvas = canvas;
    self.ctx = canvas.getContext("2d");
    self.city = document.createElement("canvas");
    self.city.width = 960;
    self.city.height = 640;
    self.draw_city();
}

impl Game.draw_city {
    g: any = self.city.getContext("2d");
    roofs = ["#5b6475", "#6d5a73", "#4f6b66", "#7a6650", "#596a80", "#665f58"];
    g.fillStyle = "#3a3f47";
    g.fillRect(0, 0, 960, 640);
    for r in range(ROWS) {
        for c in range(COLS) {
            if not self.is_road(c, r) {
                px = c * TILE;
                py = r * TILE;
                g.fillStyle = "#2b3a2e";
                g.fillRect(px, py, TILE, TILE);
                g.fillStyle = roofs[self.shade[r * COLS + c]];
                g.fillRect(px + 3, py + 3, TILE - 6, TILE - 6);
                g.fillStyle = "rgba(255,255,255,0.08)";
                g.fillRect(px + 3, py + 3, TILE - 6, 5);
                g.fillStyle = "rgba(0,0,0,0.25)";
                g.fillRect(px + 7, py + 12, 7, 7);
                g.fillRect(px + 18, py + 12, 7, 7);
            }
        }
    }
    g.strokeStyle = "rgba(240,220,120,0.55)";
    g.lineWidth = 2;
    g.setLineDash([10, 12]);
    for rr in self.road_rows {
        y = (rr + 1) * TILE;
        g.beginPath();
        g.moveTo(0, y);
        g.lineTo(960, y);
        g.stroke();
    }
    for rc in self.road_cols {
        x = (rc + 1) * TILE;
        g.beginPath();
        g.moveTo(x, 0);
        g.lineTo(x, 640);
        g.stroke();
    }
    g.setLineDash([]);
    g.fillStyle = "#3a3f47";
    for rr in self.road_rows {
        for rc in self.road_cols {
            g.fillRect(rc * TILE + 4, rr * TILE + 4, TILE * 2 - 8, TILE * 2 - 8);
        }
    }
    g.strokeStyle = "rgba(255,255,255,0.35)";
    g.lineWidth = 3;
    g.strokeRect(1.5, 1.5, 957, 637);
}

impl Game.draw_car(px: float, py: float, ang: float, body: str, roof: str) {
    g = self.ctx;
    g.save();
    g.translate(px, py);
    g.rotate(ang);
    g.fillStyle = "rgba(0,0,0,0.35)";
    g.fillRect(-12, -6, 26, 16);
    g.fillStyle = body;
    g.fillRect(-13, -8, 26, 16);
    g.fillStyle = roof;
    g.fillRect(-5, -6, 10, 12);
    g.fillStyle = "#fff6b0";
    g.fillRect(10, -7, 3, 4);
    g.fillRect(10, 3, 3, 4);
    g.restore();
}

impl Game.draw {
    if self.ctx is None {
        return;
    }
    self.advance(performance.now());
    g = self.ctx;
    g.drawImage(self.city, 0, 0);
    now = performance.now() / 1000.0;
    pulse = 0.5 + 0.5 * Math.sin(now * 6.0);
    p = self.pickup;
    if p is not None {
        g.fillStyle = f"rgba(255,200,40,{0.25 + 0.25 * pulse})";
        g.beginPath();
        g.arc(p.x, p.y, 16 + 4 * pulse, 0, PI * 2);
        g.fill();
        g.fillStyle = "#c8862a";
        g.fillRect(p.x - 8, p.y - 8, 16, 16);
        g.strokeStyle = "#5a3a10";
        g.lineWidth = 2;
        g.strokeRect(p.x - 8, p.y - 8, 16, 16);
        g.beginPath();
        g.moveTo(p.x - 8, p.y);
        g.lineTo(p.x + 8, p.y);
        g.stroke();
    }
    tg = self.target;
    if tg is not None {
        g.fillStyle = f"rgba(60,230,120,{0.2 + 0.25 * pulse})";
        g.beginPath();
        g.arc(tg.x, tg.y, 18 + 4 * pulse, 0, PI * 2);
        g.fill();
        g.strokeStyle = "#3ce678";
        g.lineWidth = 3;
        g.beginPath();
        g.arc(tg.x, tg.y, 10, 0, PI * 2);
        g.stroke();
        g.fillStyle = "#3ce678";
        g.beginPath();
        g.arc(tg.x, tg.y, 4, 0, PI * 2);
        g.fill();
    }
    chasing = self.running and abs(self.speed) > LIMIT and self.grace <= 0.0;
    blink = int(now * 8.0) % 2 == 0;
    for cop in self.cops {
        ang = Math.atan2(self.y - cop.y, self.x - cop.x) if chasing else 0.0;
        self.draw_car(cop.x, cop.y, ang, "#1c2a6b", "#f2f2f2");
        if chasing {
            g.fillStyle = "#ff3030" if blink else "#3060ff";
            g.beginPath();
            g.arc(cop.x, cop.y - 2, 4, 0, PI * 2);
            g.fill();
        }
    }
    body = "#e0402a" if not self.touching else "#ff8a6a";
    self.draw_car(
        self.x, self.y, self.angle, body, "#ffd34d" if self.target is not None else "#7a1d12"
    );
    goal = self.target if self.target is not None else self.pickup;
    if goal is not None and self.running {
        a = Math.atan2(goal.y - self.y, goal.x - self.x);
        ax = self.x + Math.cos(a) * 26.0;
        ay = self.y + Math.sin(a) * 26.0;
        g.save();
        g.translate(ax, ay);
        g.rotate(a);
        g.fillStyle = "#3ce678" if self.target is not None else "#ffc828";
        g.beginPath();
        g.moveTo(7, 0);
        g.lineTo(-5, -5);
        g.lineTo(-5, 5);
        g.closePath();
        g.fill();
        g.restore();
    }
    self.draw_hud();
}

impl Game.draw_hud {
    g = self.ctx;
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
