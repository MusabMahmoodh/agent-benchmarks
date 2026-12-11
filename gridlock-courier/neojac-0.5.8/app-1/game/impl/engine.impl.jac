impl Rng.next -> float {
    self.state = (self.state * 48271) % 2147483647;
    return self.state / 2147483647.0;
}

impl Rng.below(n: int) -> int {
    k = int(Math.floor(self.next() * n));
    if k >= n {
        k = n - 1;
    }
    return k;
}

impl make_game(seed: int) -> Game {
    g = Game(seed=seed);
    g.build_city();
    g.reset_round();
    return g;
}

impl Game.build_city {
    gen = Rng(state=(abs(self.seed) % 2147483646) + 1);
    for i in range(5) {
        gen.next();
    }
    self.road = [False] * (COLS * ROWS);
    cols: list[int] = [];
    rows: list[int] = [];
    c = 1 + gen.below(2);
    while c + 1 < COLS {
        cols.append(c);
        c += 6 + gen.below(3);
    }
    r = 1 + gen.below(2);
    while r + 1 < ROWS {
        rows.append(r);
        r += 5 + gen.below(3);
    }
    for col in cols {
        for row in range(ROWS) {
            self.road[row * COLS + col] = True;
            self.road[row * COLS + col + 1] = True;
        }
    }
    for row in rows {
        for col in range(COLS) {
            self.road[row * COLS + col] = True;
            self.road[(row + 1) * COLS + col] = True;
        }
    }
    self.intersections = [];
    for row in rows {
        for col in cols {
            self.intersections.append(Point(x=float((col + 1) * TILE), y=float((row + 1) * TILE)));
        }
    }
    self.start_x = float((cols[0] + 1) * TILE);
    self.start_y = float((rows[len(rows) - 1] + 1) * TILE);
    start = Point(x=self.start_x, y=self.start_y);
    far = [p for p in self.intersections if Math.hypot(p.x - start.x, p.y - start.y) > 380.0];
    self.police = [];
    for k in range(2) {
        if len(far) == 0 {
            break;
        }
        pick = far[gen.below(len(far))];
        far = [p for p in far if Math.hypot(p.x - pick.x, p.y - pick.y) > 150.0];
        self.police.append(Police(x=pick.x, y=pick.y, home_x=pick.x, home_y=pick.y));
    }
}

impl Game.reset_round {
    self.rng = Rng(state=((abs(self.seed) * 7919 + 104729) % 2147483646) + 1);
    for i in range(3) {
        self.rng.next();
    }
    self.x = self.start_x;
    self.y = self.start_y;
    self.angle = -Math.PI / 2.0;
    self.speed = 0.0;
    self.steer = 0.0;
    self.score = 0;
    self.elapsed = 0.0;
    self.lives = START_LIVES;
    self.deliveries = 0;
    self.over = False;
    self.ended = False;
    self.collisions = 0;
    self.touching = False;
    self.last_hit = -10.0;
    self.target = None;
    self.picked_at = 0.0;
    self.chasing = False;
    self.grace = 0.0;
    self.dist_map = [];
    self.map_age = 99.0;
    self.last_points = 0;
    self.message = "";
    self.message_left = 0.0;
    for p in self.police {
        p.x = p.home_x;
        p.y = p.home_y;
        p.angle = 0.0;
        p.speed = 0.0;
    }
    self.place_pickup();
}

impl Game.is_road(col: int, row: int) -> bool {
    if col < 0 or row < 0 or col >= COLS or row >= ROWS {
        return False;
    }
    return self.road[row * COLS + col];
}

impl Game.blocked(px: float, py: float) -> bool {
    rad = CAR_RADIUS;
    if px - rad < 0.0 or py - rad < 0.0 or px + rad > WIDTH or py + rad > HEIGHT {
        return True;
    }
    c0 = int(Math.floor((px - rad) / TILE));
    c1 = int(Math.floor((px + rad) / TILE));
    r0 = int(Math.floor((py - rad) / TILE));
    r1 = int(Math.floor((py + rad) / TILE));
    for row in range(r0, r1 + 1) {
        for col in range(c0, c1 + 1) {
            if not self.is_road(col, row) {
                nx = max(float(col * TILE), min(px, float((col + 1) * TILE)));
                ny = max(float(row * TILE), min(py, float((row + 1) * TILE)));
                if Math.hypot(px - nx, py - ny) < rad {
                    return True;
                }
            }
        }
    }
    return False;
}

impl Game.road_spot(far_from: Point | None, min_dist: float) -> Point {
    best = Point(x=self.start_x, y=self.start_y);
    best_d = -1.0;
    for attempt in range(300) {
        col = self.rng.below(COLS);
        row = self.rng.below(ROWS);
        if not self.is_road(col, row) {
            continue;
        }
        p = Point(x=col * TILE + TILE / 2.0, y=row * TILE + TILE / 2.0);
        d = 9999.0;
        if far_from is not None {
            d = Math.hypot(p.x - far_from.x, p.y - far_from.y);
        }
        d = min(d, Math.hypot(p.x - self.x, p.y - self.y) * 2.0);
        if d >= min_dist {
            return p;
        }
        if d > best_d {
            best_d = d;
            best = p;
        }
    }
    return best;
}

impl Game.place_pickup {
    self.pickup = self.road_spot(Point(x=self.x, y=self.y), 240.0);
}

impl Game.time_left -> float {
    return max(0.0, ROUND_SECONDS - self.elapsed);
}

impl Game.step(dt: float, keys: Keys) {
    if self.message_left > 0.0 {
        self.message_left -= dt;
    }
    if not self.running or self.over {
        return;
    }
    self.elapsed += dt;
    if self.grace > 0.0 {
        self.grace -= dt;
    }
    self.drive(dt, keys);
    self.chasing = abs(self.speed) > SPEED_LIMIT;
    self.move_police(dt);
    if self.grace <= 0.0 {
        for p in self.police {
            if Math.hypot(p.x - self.x, p.y - self.y) < CATCH_RADIUS {
                self.catch_player();
                self.grace = GRACE_SECONDS;
                break;
            }
        }
    }
    if self.over {
        return;
    }
    pk = self.pickup;
    tg = self.target;
    if pk is not None {
        if Math.hypot(pk.x - self.x, pk.y - self.y) < REACH_RADIUS {
            self.pickup = None;
            self.picked_at = self.elapsed;
            self.target = self.road_spot(pk, 280.0);
            self.message = "Package picked up";
            self.message_left = 1.5;
        }
    } elif tg is not None {
        if Math.hypot(tg.x - self.x, tg.y - self.y) < REACH_RADIUS {
            s = int(Math.floor(self.elapsed - self.picked_at));
            pts = 100 + max(0, 50 - 5 * s);
            self.target = None;
            if self.deliveries < MAX_DELIVERIES {
                self.score += pts;
                self.deliveries += 1;
                self.last_points = pts;
                self.message = f"Delivered +{pts}";
                self.message_left = 2.0;
            }
            if self.deliveries < MAX_DELIVERIES {
                self.place_pickup();
            } else {
                self.message = "All 30 packages delivered";
                self.message_left = 3.0;
            }
        }
    }
    if self.elapsed >= ROUND_SECONDS {
        self.elapsed = ROUND_SECONDS;
        self.end_round();
    }
}

impl Game.drive(dt: float, keys: Keys) {
    if keys.up {
        if self.speed < 0.0 {
            self.speed = min(0.0, self.speed + BRAKE * dt);
        } else {
            self.speed = min(TOP_SPEED, self.speed + ACCEL * dt);
        }
    } elif keys.down {
        if self.speed > 0.0 {
            self.speed = max(0.0, self.speed - BRAKE * dt);
        } else {
            self.speed = max(-REVERSE_SPEED, self.speed - ACCEL * 0.6 * dt);
        }
    } elif self.speed > 0.0 {
        self.speed = max(0.0, self.speed - DRAG * dt);
    } elif self.speed < 0.0 {
        self.speed = min(0.0, self.speed + DRAG * dt);
    }
    turn = 0.0;
    if keys.left {
        turn -= 1.0;
    }
    if keys.right {
        turn += 1.0;
    }
    ds = turn - self.steer;
    step = STEER_RATE * dt;
    if abs(ds) <= step {
        self.steer = turn;
    } else {
        self.steer += step if ds > 0.0 else -step;
    }
    turn = self.steer;
    if turn != 0.0 {
        factor = 0.6;
        if self.speed < 0.0 {
            factor = -1.0;
        } elif self.speed > 0.0 {
            factor = 1.0;
        }
        self.angle += turn * TURN_RATE * dt * factor;
    }
    if self.speed == 0.0 {
        return;
    }
    hit = False;
    nx = self.x + Math.cos(self.angle) * self.speed * dt;
    if self.blocked(nx, self.y) {
        hit = True;
    } else {
        self.x = nx;
    }
    ny = self.y + Math.sin(self.angle) * self.speed * dt;
    if self.blocked(self.x, ny) {
        hit = True;
    } else {
        self.y = ny;
    }
    if hit {
        impact = abs(self.speed);
        self.speed = 0.0;
        if impact > 20.0 or self.elapsed - self.last_hit > 1.0 {
            self.collisions += 1;
            self.message = "Crash!";
            self.message_left = 0.8;
        }
        self.last_hit = self.elapsed;
    }
    self.touching = hit;
}

impl Game.build_map {
    total = COLS * ROWS;
    self.dist_map = [-1] * total;
    sc = int(Math.floor(self.x / TILE));
    sr = int(Math.floor(self.y / TILE));
    if not self.is_road(sc, sr) {
        return;
    }
    queue: list[int] = [sr * COLS + sc];
    self.dist_map[sr * COLS + sc] = 0;
    head = 0;
    while head < len(queue) {
        cur = queue[head];
        head += 1;
        cc = cur % COLS;
        cr = cur // COLS;
        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            nc = cc + dc;
            nr = cr + dr;
            if self.is_road(nc, nr) and self.dist_map[nr * COLS + nc] < 0 {
                self.dist_map[nr * COLS + nc] = self.dist_map[cur] + 1;
                queue.append(nr * COLS + nc);
            }
        }
    }
    self.map_age = 0.0;
}

impl Game.move_police(dt: float) {
    if not self.chasing {
        for p in self.police {
            p.speed = max(0.0, p.speed - POLICE_ACCEL * dt);
        }
        return;
    }
    self.map_age += dt;
    if self.map_age > 0.2 or len(self.dist_map) == 0 {
        self.build_map();
    }
    if len(self.dist_map) == 0 {
        return;
    }
    for p in self.police {
        pc = int(Math.floor(p.x / TILE));
        pr = int(Math.floor(p.y / TILE));
        tx = self.x;
        ty = self.y;
        here_d = -1;
        if self.is_road(pc, pr) {
            here_d = self.dist_map[pr * COLS + pc];
        }
        if here_d > 1 {
            best_d = here_d;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                nc = pc + dc;
                nr = pr + dr;
                if self.is_road(nc, nr) {
                    d = self.dist_map[nr * COLS + nc];
                    if d >= 0 and d < best_d {
                        best_d = d;
                        tx = nc * TILE + TILE / 2.0;
                        ty = nr * TILE + TILE / 2.0;
                    }
                }
            }
        }
        dx = tx - p.x;
        dy = ty - p.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist > 0.001 {
            p.speed = min(POLICE_SPEED, p.speed + POLICE_ACCEL * dt);
            stride = min(dist, p.speed * dt);
            p.x += dx / dist * stride;
            p.y += dy / dist * stride;
            da = Math.atan2(dy, dx) - p.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            p.angle += da * (1.0 - Math.exp(-POLICE_TURN * dt));
        }
    }
}

impl Game.catch_player {
    if not self.running or self.over {
        return;
    }
    self.lives -= 1;
    for p in self.police {
        p.x = p.home_x;
        p.y = p.home_y;
        p.speed = 0.0;
    }
    self.message = "Caught by the police!";
    self.message_left = 1.5;
    if self.lives <= 0 {
        self.lives = 0;
        self.end_round();
    }
}

impl Game.end_round {
    if self.over {
        return;
    }
    self.over = True;
    self.running = False;
    self.chasing = False;
}
