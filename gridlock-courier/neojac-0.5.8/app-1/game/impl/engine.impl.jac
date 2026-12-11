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
    total = COLS * ROWS;
    self.road = [False] * total;
    self.tiles = [T_BLOCK] * total;
    cols: list[int] = [];
    rows: list[int] = [];
    river_c = -1;
    river_r = -1;
    c = 1 + gen.below(2);
    while c + 1 < COLS {
        cols.append(c);
        if river_c < 0 and c > COLS * 0.38 {
            river_c = c + 2;
            c += 2 + 8;
        } else {
            c += 6 + gen.below(3);
        }
    }
    r = 1 + gen.below(2);
    while r + 1 < ROWS {
        rows.append(r);
        if river_r < 0 and r > ROWS * 0.42 {
            river_r = r + 2;
            r += 2 + 6;
        } else {
            r += 5 + gen.below(3);
        }
    }
    road_row = [False] * ROWS;
    road_col = [False] * COLS;
    for col in cols {
        road_col[col] = True;
        road_col[col + 1] = True;
    }
    for row in rows {
        road_row[row] = True;
        road_row[row + 1] = True;
    }
    for row in range(ROWS) {
        for col in range(COLS) {
            if road_row[row] or road_col[col] {
                self.tiles[row * COLS + col] = T_ROAD;
            }
        }
    }
    if river_c >= 0 {
        off = 1 + gen.below(3);
        for row in range(ROWS) {
            if not road_row[row] and row > 0 and not road_row[row - 1] and gen.next() < 0.45 {
                off += 1 if gen.next() < 0.5 else -1;
                off = max(1, min(3, off));
            }
            for k in range(4) {
                col = river_c + off + k;
                if col >= 0 and col < COLS {
                    idx = row * COLS + col;
                    self.tiles[idx] = T_BRIDGE if self.tiles[idx] == T_ROAD else T_WATER;
                }
            }
        }
    }
    if river_r >= 0 {
        off = 1 + gen.below(2);
        for col in range(COLS) {
            if not road_col[col] and col > 0 and not road_col[col - 1] and gen.next() < 0.45 {
                off += 1 if gen.next() < 0.5 else -1;
                off = max(1, min(2, off));
            }
            for k in range(3) {
                row = river_r + off + k;
                if row >= 0 and row < ROWS {
                    idx = row * COLS + col;
                    if self.tiles[idx] == T_ROAD {
                        self.tiles[idx] = T_BRIDGE;
                    } elif self.tiles[idx] == T_BLOCK {
                        self.tiles[idx] = T_WATER;
                    }
                }
            }
        }
    }
    for i in range(total) {
        self.road[i] = self.tiles[i] == T_ROAD or self.tiles[i] == T_BRIDGE;
    }
    self.grid_cols = cols;
    self.grid_rows = rows;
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
    for k in range(POLICE_COUNT) {
        if len(far) == 0 {
            break;
        }
        pick = far[gen.below(len(far))];
        far = [p for p in far if Math.hypot(p.x - pick.x, p.y - pick.y) > 520.0];
        self.police.append(Police(x=pick.x, y=pick.y, home_x=pick.x, home_y=pick.y));
    }
    self.place_buildings(gen);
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
    self.rebound = False;
    self.stall = 0.0;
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
    self.wanted = 0;
    self.arrests = 0;
    self.pursuit_left = 0.0;
    self.pursuit_reason = "";
    self.was_speeding = False;
    self.officers = [];
    self.officer_time = 0.0;
    for p in self.police {
        p.parked = False;
        p.hits = 0;
        p.disabled = False;
    }
    self.ammo = 0;
    self.shots = 0;
    self.hits = 0;
    self.shot_left = 0.0;
    self.helis = [];
    self.heli_timer = 0.0;
    self.weapon = "";
    self.place_pickup();
    self.setup_cars();
    self.setup_people();
}

impl Game.is_road(col: int, row: int) -> bool {
    if col < 0 or row < 0 or col >= COLS or row >= ROWS {
        return False;
    }
    return self.road[row * COLS + col];
}

impl Game.tile_at(col: int, row: int) -> int {
    if col < 0 or row < 0 or col >= COLS or row >= ROWS {
        return T_BLOCK;
    }
    return self.tiles[row * COLS + col];
}

impl Game.terrain(px: float, py: float) -> str {
    if px < 0.0 or py < 0.0 or px >= WORLD_W or py >= WORLD_H {
        return "block";
    }
    t = self.tile_at(int(Math.floor(px / TILE)), int(Math.floor(py / TILE)));
    if t == T_ROAD {
        return "road";
    } elif t == T_BRIDGE {
        return "bridge";
    } elif t == T_WATER {
        return "water";
    }
    return "block";
}

impl Game.teleport(px: float, py: float, heading: float) {
    self.x = px;
    self.y = py;
    self.angle = heading;
    self.speed = 0.0;
    self.steer = 0.0;
    self.rebound = False;
    self.stall = 0.0;
    self.touching = False;
    self.map_age = 99.0;
    if not self.on_foot and self.car_idx >= 0 and self.car_idx < len(self.cars) {
        car = self.cars[self.car_idx];
        car.x = px;
        car.y = py;
        car.angle = heading;
        car.speed = 0.0;
    }
}

impl Game.blocked(px: float, py: float) -> bool {
    rad = self.radius();
    if px - rad < 0.0 or py - rad < 0.0 or px + rad > WORLD_W or py + rad > WORLD_H {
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

impl Game.overlap(px: float, py: float) -> float {
    rad = self.radius();
    depth = max(0.0, rad - px, rad - py, px + rad - WORLD_W, py + rad - WORLD_H);
    c0 = int(Math.floor((px - rad) / TILE));
    c1 = int(Math.floor((px + rad) / TILE));
    r0 = int(Math.floor((py - rad) / TILE));
    r1 = int(Math.floor((py + rad) / TILE));
    for row in range(r0, r1 + 1) {
        for col in range(c0, c1 + 1) {
            if not self.is_road(col, row) {
                nx = max(float(col * TILE), min(px, float((col + 1) * TILE)));
                ny = max(float(row * TILE), min(py, float((row + 1) * TILE)));
                depth = max(depth, rad - Math.hypot(px - nx, py - ny));
            }
        }
    }
    return depth;
}

impl Game.move_blocked(px: float, py: float, nx: float, ny: float) -> bool {
    if not self.blocked(nx, ny) {
        return False;
    }
    depth = self.overlap(px, py);
    if depth <= 0.0 {
        return True;
    }
    t = self.tile_at(int(Math.floor(nx / TILE)), int(Math.floor(ny / TILE)));
    if t != T_ROAD and t != T_BRIDGE {
        return True;
    }
    return self.overlap(nx, ny) > depth + 0.0001;
}

impl Game.road_spot(far_from: Point | None, min_dist: float) -> Point {
    best = Point(x=self.start_x, y=self.start_y);
    best_d = -1.0;
    for attempt in range(600) {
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
        near = True;
        if far_from is not None {
            near = Math.hypot(p.x - far_from.x, p.y - far_from.y) <= GOAL_MAX_DIST;
        }
        if d >= min_dist and near {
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
    if self.shot_left > 0.0 {
        self.shot_left -= dt;
    }
    if self.on_foot {
        self.walk(dt, keys);
    } else {
        self.drive(dt, keys);
        if self.car_idx >= 0 and self.car_idx < len(self.cars) {
            car = self.cars[self.car_idx];
            car.x = self.x;
            car.y = self.y;
            car.angle = self.angle;
            car.speed = self.speed;
        }
    }
    self.move_traffic(dt);
    self.move_people(dt);
    speeding = not self.on_foot and abs(self.speed) > SPEED_LIMIT;
    if speeding {
        was = self.was_speeding;
        self.was_speeding = True;
        if was and self.pursuit_left > 0.0 {
            self.pursuit_left = PURSUIT_SECONDS;
        } else {
            self.offence("speeding");
        }
    } else {
        self.was_speeding = False;
    }
    self.hit_things(dt);
    if self.pursuit_left > 0.0 {
        self.pursuit_left -= dt;
        if self.wreck_mode() {
            self.pursuit_left = max(self.pursuit_left, 5.0);
        }
        if self.pursuit_left <= 0.0 {
            self.end_pursuit();
            self.message = "You lost the police";
            self.message_left = 2.0;
        }
    }
    self.chasing = self.wanted > 0 or self.pursuit_left > 0.0;
    self.move_police(dt);
    self.move_helis(dt);
    self.move_officers(dt);
    if self.grace <= 0.0 and self.chasing and not self.wreck_mode() {
        for p in self.police {
            if not p.disabled and Math.hypot(p.x - self.x, p.y - self.y) < CATCH_RADIUS {
                if self.wanted > 0 and (self.on_foot or abs(self.speed) < ARREST_SPEED) {
                    self.arrest();
                    self.grace = GRACE_SECONDS * 2.0;
                } else {
                    self.catch_player();
                    self.grace = GRACE_SECONDS;
                }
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
            self.pick_up();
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

impl Game.damage -> float {
    if self.car_idx < 0 or self.car_idx >= len(self.cars) {
        return 0.0;
    }
    return self.cars[self.car_idx].damage;
}

impl Game.wrecked -> bool {
    return self.damage() >= 100.0;
}

impl Game.slow(amount: float) -> float {
    d = max(0.0, min(amount, self.slow_left));
    self.slow_left -= d;
    return d;
}

impl Game.turn_factor -> float {
    v = abs(self.speed);
    if v <= 0.0 {
        return 0.6;
    }
    if v < 30.0 {
        return 0.6 + 0.4 * v / 30.0;
    }
    if v <= TURN_EASY {
        return 1.0;
    }
    f = min(1.0, (v - TURN_EASY) / (TOP_SPEED - TURN_EASY));
    return 1.0 - (1.0 - TURN_FAST) * f;
}

impl Game.drive(dt: float, keys: Keys) {
    wrecked = self.wrecked();
    if self.stall > 0.0 {
        self.stall -= dt;
    }
    powered = not wrecked and self.stall <= 0.0;
    if self.rebound {
        d = self.slow(REBOUND_RATE * dt);
        if self.speed > self.bounce {
            self.speed = max(self.bounce, self.speed - d);
        } else {
            self.speed = min(self.bounce, self.speed + d);
        }
        if self.speed == self.bounce {
            self.rebound = False;
        }
    } elif powered and keys.up {
        if self.speed < 0.0 {
            self.speed = min(0.0, self.speed + self.slow(BRAKE * dt));
        } else {
            pull = ACCEL * max(0.0, 1.0 - self.speed / (TOP_SPEED * ACCEL_FADE));
            self.speed = min(TOP_SPEED, self.speed + pull * dt);
        }
    } elif powered and keys.down {
        if self.speed > 0.0 {
            self.speed = max(0.0, self.speed - self.slow(BRAKE * dt));
        } else {
            pull = REVERSE_ACCEL * max(0.0, 1.0 + self.speed / (REVERSE_SPEED * ACCEL_FADE));
            self.speed = max(-REVERSE_SPEED, self.speed - pull * dt);
        }
    } elif self.speed != 0.0 {
        drag = DRAG + DRAG_K * abs(self.speed);
        if wrecked {
            drag = drag * 3.0;
        }
        d = self.slow(drag * dt);
        if self.speed > 0.0 {
            self.speed = max(0.0, self.speed - d);
        } else {
            self.speed = min(0.0, self.speed + d);
        }
    }
    turn = 0.0;
    if keys.left {
        turn -= 1.0;
    }
    if keys.right {
        turn += 1.0;
    }
    if wrecked {
        turn = 0.0;
    }
    ds = turn - self.steer;
    step = STEER_RATE * dt;
    if abs(ds) <= step {
        self.steer = turn;
    } else {
        self.steer += step if ds > 0.0 else -step;
    }
    turn = self.steer;
    if turn != 0.0 and not (wrecked and self.speed == 0.0) {
        grip = self.turn_factor();
        factor = -grip if self.speed < 0.0 else grip;
        da = turn * TURN_RATE * dt * factor;
        room = self.turn_left * grip;
        da = max(-room, min(room, da));
        self.turn_left -= abs(da) / grip;
        self.angle += da;
    }
    if self.speed == 0.0 {
        return;
    }
    hit = False;
    nx = self.x + Math.cos(self.angle) * self.speed * dt;
    if self.move_blocked(self.x, self.y, nx, self.y) {
        hit = True;
    } else {
        self.x = nx;
    }
    ny = self.y + Math.sin(self.angle) * self.speed * dt;
    if self.move_blocked(self.x, self.y, self.x, ny) {
        hit = True;
    } else {
        self.y = ny;
    }
    if hit and not self.rebound {
        impact = abs(self.speed);
        counted = impact > BOUNCE_MIN or self.elapsed - self.last_hit > 1.0;
        if impact > BOUNCE_MIN {
            back = max(30.0, BOUNCE * impact);
            self.bounce = -back if self.speed > 0.0 else back;
            self.rebound = True;
            self.stall = STALL_SECONDS;
        } else {
            self.speed = 0.0;
        }
        if counted {
            self.collisions += 1;
            self.message = "Crash!";
            self.message_left = 0.8;
            if self.car_idx >= 0 and self.car_idx < len(self.cars) {
                car = self.cars[self.car_idx];
                dmg = max(1.0, CRASH_DAMAGE * Math.pow(impact / TOP_SPEED, 1.5));
                car.damage = min(100.0, car.damage + dmg);
                if car.damage >= 100.0 {
                    self.message = "Car wrecked! The police are coming";
                    self.message_left = 3.0;
                    self.offence("wrecked car");
                }
            }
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
        found = False;
        for rad in range(1, 4) {
            for dr in range(-rad, rad + 1) {
                for dc in range(-rad, rad + 1) {
                    if not found and self.is_road(sc + dc, sr + dr) {
                        sc = sc + dc;
                        sr = sr + dr;
                        found = True;
                    }
                }
            }
        }
        if not found {
            return;
        }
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
            p.parked = False;
        }
        return;
    }
    wreck = self.wreck_mode();
    self.map_age += dt;
    if self.map_age > 0.2 or len(self.dist_map) == 0 {
        self.build_map();
    }
    if len(self.dist_map) == 0 {
        return;
    }
    for p in self.police {
        if p.disabled {
            p.speed = 0.0;
            p.parked = False;
            continue;
        }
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
        p.parked = False;
        if wreck and here_d <= 2 and Math.hypot(self.x - p.x, self.y - p.y) < OFFICER_STOP {
            p.parked = True;
            p.speed = 0.0;
            da = Math.atan2(self.y - p.y, self.x - p.x) - p.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            if abs(da) < 1.2 {
                p.angle += da * (1.0 - Math.exp(-POLICE_TURN * dt));
            }
            continue;
        }
        dx = tx - p.x;
        dy = ty - p.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist > 0.001 {
            top = POLICE_SPEED + WANTED_POLICE_BOOST * self.wanted;
            p.speed = min(top, p.speed + POLICE_ACCEL * dt);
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
        if p.disabled {
            continue;
        }
        p.x = p.home_x;
        p.y = p.home_y;
        p.speed = 0.0;
        p.parked = False;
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
    self.pursuit_left = 0.0;
    self.pursuit_reason = "";
    self.officers = [];
}

impl Game.pick_up {
    pk = self.pickup;
    if pk is None {
        return;
    }
    self.pickup = None;
    self.picked_at = self.elapsed;
    self.target = self.road_spot(pk, 280.0);
    self.message = "Package picked up";
    self.message_left = 1.5;
}

impl Game.carrying -> bool {
    return self.pickup is None and self.target is not None;
}

impl Game.car_id -> int {
    if self.on_foot or self.car_idx < 0 or self.car_idx >= len(self.cars) {
        return -1;
    }
    return self.cars[self.car_idx].id;
}

impl Game.radius -> float {
    return FOOT_RADIUS if self.on_foot else CAR_RADIUS;
}

impl Game.lane_ok(x0: float, y0: float, x1: float, y1: float) -> bool {
    c0 = int(Math.floor(x0 / TILE));
    c1 = int(Math.floor(x1 / TILE));
    r0 = int(Math.floor(y0 / TILE));
    r1 = int(Math.floor(y1 / TILE));
    for row in range(r0, r1 + 1) {
        for col in range(c0, c1 + 1) {
            if self.tile_at(col, row) != T_ROAD {
                return False;
            }
        }
    }
    return True;
}

impl Game.free_spot(px: float, py: float, min_dist: float) -> bool {
    if Math.hypot(px - self.start_x, py - self.start_y) < 140.0 {
        return False;
    }
    for c in self.cars {
        if Math.hypot(px - c.x, py - c.y) < min_dist {
            return False;
        }
    }
    for p in self.police {
        if Math.hypot(px - p.home_x, py - p.home_y) < 60.0 {
            return False;
        }
    }
    for st in self.stores + [self.station] {
        if Math.hypot(px - st.x, py - st.y) < 56.0 {
            return False;
        }
    }
    return True;
}

impl Game.lane_point(ci: int, ri: int, dc: int, dr: int) -> Point {
    ix = float((self.grid_cols[ci] + 1) * TILE);
    iy = float((self.grid_rows[ri] + 1) * TILE);
    return Point(x=ix - dr * LANE, y=iy + dc * LANE);
}

impl Game.setup_cars {
    self.car_rng = Rng(state=(((abs(self.seed) % 2147483646) * 16807 + 32452843) % 2147483646) + 1);
    gen = self.car_rng;
    for i in range(4) {
        gen.next();
    }
    palette = [
        [0.95, 0.85, 0.20],
        [0.20, 0.62, 0.35],
        [0.92, 0.92, 0.94],
        [0.18, 0.20, 0.24],
        [0.55, 0.30, 0.70],
        [0.95, 0.55, 0.15],
        [0.35, 0.65, 0.90],
        [0.60, 0.62, 0.66],
        [0.55, 0.12, 0.18],
        [0.40, 0.30, 0.22],
    ];
    self.cars = [];
    self.cars.append(Car(id=0, x=self.x, y=self.y, angle=self.angle, color=[0.86, 0.20, 0.16]));
    self.car_idx = 0;
    self.on_foot = False;
    self.walk_phase = 0.0;
    cols = self.grid_cols;
    rows = self.grid_rows;
    next_id = 1;
    tries = 0;
    while next_id <= PARKED_COUNT and tries < 800 and len(cols) > 1 and len(rows) > 1 {
        tries += 1;
        horizontal = gen.next() < 0.5;
        side = 1.0 if gen.next() < 0.5 else -1.0;
        if horizontal {
            ri = gen.below(len(rows));
            ci = gen.below(len(cols) - 1);
            a = float((cols[ci] + 2) * TILE) + 40.0;
            b = float(cols[ci + 1] * TILE) - 40.0;
            if b <= a {
                continue;
            }
            x = a + gen.next() * (b - a);
            y = float((rows[ri] + 1) * TILE) + side * PARK_OFFSET;
            ang = 0.0 if side > 0.0 else Math.PI;
            if not self.lane_ok(x - 14.0, y - 8.0, x + 14.0, y + 8.0) {
                continue;
            }
        } else {
            ci = gen.below(len(cols));
            ri = gen.below(len(rows) - 1);
            a = float((rows[ri] + 2) * TILE) + 40.0;
            b = float(rows[ri + 1] * TILE) - 40.0;
            if b <= a {
                continue;
            }
            y = a + gen.next() * (b - a);
            x = float((cols[ci] + 1) * TILE) + side * PARK_OFFSET;
            ang = Math.PI / 2.0 if side < 0.0 else -Math.PI / 2.0;
            if not self.lane_ok(x - 8.0, y - 14.0, x + 8.0, y + 14.0) {
                continue;
            }
        }
        if not self.free_spot(x, y, 70.0) {
            continue;
        }
        self.cars.append(
            Car(id=next_id, x=x, y=y, angle=ang, color=palette[gen.below(len(palette))])
        );
        next_id += 1;
    }
    placed = 0;
    tries = 0;
    while placed < TRAFFIC_COUNT and tries < 400 and len(cols) > 1 and len(rows) > 1 {
        tries += 1;
        ci = gen.below(len(cols));
        ri = gen.below(len(rows));
        dirs: list[tuple[int, int]] = [];
        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            if ci + dc >= 0 and ci + dc < len(cols) and ri + dr >= 0 and ri + dr < len(rows) {
                dirs.append((dc, dr));
            }
        }
        (dc, dr) = dirs[gen.below(len(dirs))];
        p = self.lane_point(ci, ri, dc, dr);
        if not self.free_spot(p.x, p.y, 90.0) {
            continue;
        }
        if Math.hypot(p.x - self.start_x, p.y - self.start_y) < 260.0 {
            continue;
        }
        car = Car(
            id=next_id,
            x=p.x,
            y=p.y,
            angle=Math.atan2(float(dr), float(dc)),
            color=palette[gen.below(len(palette))],
            driving=True,
            ci=ci + dc,
            ri=ri + dr,
            dc=dc,
            dr=dr,
        );
        self.cars.append(car);
        next_id += 1;
        placed += 1;
    }
}

impl Game.choose_turn(car: Car) {
    opts: list[tuple[int, int]] = [];
    for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        if dc == -car.dc and dr == -car.dr {
            continue;
        }
        nc = car.ci + dc;
        nr = car.ri + dr;
        if nc >= 0 and nc < len(self.grid_cols) and nr >= 0 and nr < len(self.grid_rows) {
            opts.append((dc, dr));
        }
    }
    if len(opts) == 0 {
        opts.append((-car.dc, -car.dr));
    }
    (dc, dr) = opts[self.car_rng.below(len(opts))];
    car.dc = dc;
    car.dr = dr;
    car.ci += dc;
    car.ri += dr;
}

impl Game.move_traffic(dt: float) {
    for car in self.cars {
        if not car.driving {
            continue;
        }
        p = self.lane_point(car.ci, car.ri, car.dc, car.dr);
        dx = p.x - car.x;
        dy = p.y - car.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist < 6.0 {
            self.choose_turn(car);
            p = self.lane_point(car.ci, car.ri, car.dc, car.dr);
            dx = p.x - car.x;
            dy = p.y - car.y;
            dist = Math.sqrt(dx * dx + dy * dy);
        }
        if dist < 0.001 {
            continue;
        }
        hx = Math.cos(car.angle);
        hy = Math.sin(car.angle);
        blocked = False;
        if car.ghost > 0.0 {
            car.ghost -= dt;
        } else {
            obs: list[Point] = [Point(x=self.x, y=self.y)];
            for o in self.cars {
                if o is not car and not (not self.on_foot and o.id == self.car_id()) {
                    obs.append(Point(x=o.x, y=o.y));
                }
            }
            for q in self.police {
                obs.append(Point(x=q.x, y=q.y));
            }
            for pt in obs {
                rx = pt.x - car.x;
                ry = pt.y - car.y;
                fwd = rx * hx + ry * hy;
                if fwd > 0.0 and fwd < 36.0 and abs(rx * hy - ry * hx) < 11.0 {
                    blocked = True;
                    break;
                }
            }
        }
        if blocked {
            car.speed = max(0.0, car.speed - BRAKE * dt);
            car.stuck += dt;
            if car.stuck > 4.0 {
                car.ghost = 1.5;
                car.stuck = 0.0;
            }
        } else {
            car.stuck = 0.0;
            limit = TRAFFIC_SPEED;
            da = Math.atan2(dy, dx) - car.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            if abs(da) > 0.4 {
                limit = TRAFFIC_SPEED * 0.45;
            }
            if car.speed < limit {
                car.speed = min(limit, car.speed + TRAFFIC_ACCEL * dt);
            } else {
                car.speed = max(limit, car.speed - BRAKE * dt);
            }
        }
        da = Math.atan2(dy, dx) - car.angle;
        da = Math.atan2(Math.sin(da), Math.cos(da));
        car.angle += da * (1.0 - Math.exp(-6.0 * dt));
        stride = min(dist, car.speed * dt);
        car.x += dx / dist * stride;
        car.y += dy / dist * stride;
    }
}

impl Game.walk(dt: float, keys: Keys) {
    want = 0.0;
    if keys.up {
        want = RUN_SPEED if keys.shift else WALK_SPEED;
    } elif keys.down {
        want = -WALK_SPEED * 0.6;
    }
    if self.speed < want {
        self.speed = min(want, self.speed + FOOT_ACCEL * dt);
    } else {
        self.speed = max(want, self.speed - FOOT_ACCEL * dt);
    }
    turn = 0.0;
    if keys.left {
        turn -= 1.0;
    }
    if keys.right {
        turn += 1.0;
    }
    ds = turn - self.steer;
    step = STEER_RATE * 1.5 * dt;
    if abs(ds) <= step {
        self.steer = turn;
    } else {
        self.steer += step if ds > 0.0 else -step;
    }
    if self.steer != 0.0 {
        da = self.steer * FOOT_TURN * dt;
        da = max(-self.turn_left, min(self.turn_left, da));
        self.turn_left -= abs(da);
        self.angle += da;
    }
    if self.speed == 0.0 {
        return;
    }
    self.walk_phase += abs(self.speed) * dt * 0.16;
    nx = self.x + Math.cos(self.angle) * self.speed * dt;
    if not self.move_blocked(self.x, self.y, nx, self.y) {
        self.x = nx;
    }
    ny = self.y + Math.sin(self.angle) * self.speed * dt;
    if not self.move_blocked(self.x, self.y, self.x, ny) {
        self.y = ny;
    }
}

impl Game.near_car -> int {
    best = -1;
    best_d = ENTER_RADIUS;
    for i in range(len(self.cars)) {
        c = self.cars[i];
        d = Math.hypot(c.x - self.x, c.y - self.y);
        if d <= best_d {
            best_d = d;
            best = i;
        }
    }
    return best;
}

impl Game.toggle_car -> bool {
    if not self.running or self.over {
        return False;
    }
    if self.on_foot {
        k = self.near_car();
        if k < 0 {
            return False;
        }
        car = self.cars[k];
        stolen = car.driving or car.id != 0;
        car.driving = False;
        self.car_idx = k;
        self.on_foot = False;
        self.x = car.x;
        self.y = car.y;
        self.angle = car.angle;
        self.speed = 0.0;
        car.speed = 0.0;
        self.steer = 0.0;
        self.touching = False;
        self.map_age = 99.0;
        self.message = "Car stolen!" if stolen else "In the car";
        self.message_left = 1.2;
        if stolen {
            self.offence("car theft");
            self.raise_wanted(1);
        }
        return True;
    }
    car = self.cars[self.car_idx];
    car.x = self.x;
    car.y = self.y;
    car.angle = self.angle;
    car.speed = 0.0;
    self.on_foot = True;
    ca = Math.cos(self.angle);
    sa = Math.sin(self.angle);
    spot_x = self.x;
    spot_y = self.y;
    for (fwd, lat) in [
        (0.0, -18.0),
        (0.0, 18.0),
        (-22.0, 0.0),
        (22.0, 0.0),
        (0.0, -28.0),
        (0.0, 28.0),
    ] {
        px = self.x + ca * fwd - sa * lat;
        py = self.y + sa * fwd + ca * lat;
        if not self.blocked(px, py) {
            spot_x = px;
            spot_y = py;
            break;
        }
    }
    self.x = spot_x;
    self.y = spot_y;
    self.speed = 0.0;
    self.steer = 0.0;
    self.rebound = False;
    self.stall = 0.0;
    self.touching = False;
    self.chasing = False;
    self.map_age = 99.0;
    self.message = "On foot";
    self.message_left = 1.0;
    return True;
}

impl Game.place_buildings(gen: Rng) {
    cols = self.grid_cols;
    rows = self.grid_rows;
    spots: list[Store] = [];
    for ci in range(1, len(cols)) {
        col = cols[ci];
        for ri in range(len(rows) - 1) {
            r0 = rows[ri] + 2;
            r1 = rows[ri + 1] - 1;
            if r1 < r0 {
                continue;
            }
            row = (r0 + r1) // 2;
            ok = self.tile_at(col, row) == T_ROAD;
            for dr in [-1, 0, 1] {
                if self.tile_at(col - 1, row + dr) != T_BLOCK {
                    ok = False;
                }
            }
            if ok {
                spots.append(
                    Store(
                        x=float(col * TILE) + 4.0,
                        y=float(row * TILE) + TILE / 2.0,
                        col=col - 1,
                        row=row,
                    ),
                );
            }
        }
    }
    self.stores = [];
    self.station = Store(kind="police", x=self.start_x + 40.0, y=self.start_y, col=-1, row=-1);
    chosen: list[Store] = [];
    for k in range(3) {
        far: list[Store] = [];
        rest: list[Store] = [];
        for sp in spots {
            closest = 99999.0;
            for o in chosen {
                closest = min(closest, Math.hypot(sp.x - o.x, sp.y - o.y));
            }
            if closest > 480.0 {
                far.append(sp);
            } elif closest > 1.0 {
                rest.append(sp);
            }
        }
        if len(far) == 0 {
            far = rest;
        }
        if len(far) == 0 {
            break;
        }
        pick = far[gen.below(len(far))];
        chosen.append(pick);
    }
    for k in range(len(chosen)) {
        sp = chosen[k];
        if k == 0 {
            sp.kind = "police";
            self.station = sp;
        } else {
            sp.kind = "weapons";
            self.stores.append(sp);
        }
    }
}

impl Game.corner(ci: int, ri: int, sx: int, sy: int) -> Point {
    return Point(
        x=float((self.grid_cols[ci] + 1) * TILE) + sx * SIDEWALK,
        y=float((self.grid_rows[ri] + 1) * TILE) + sy * SIDEWALK,
    );
}

impl Game.next_corner(p: Person) {
    nc = len(self.grid_cols);
    nr = len(self.grid_rows);
    opts: list[tuple[int, int, int, int]] = [];
    if p.ci + p.sx >= 0 and p.ci + p.sx < nc {
        opts.append((p.ci + p.sx, p.ri, -p.sx, p.sy));
        opts.append((p.ci + p.sx, p.ri, -p.sx, p.sy));
    }
    if p.ri + p.sy >= 0 and p.ri + p.sy < nr {
        opts.append((p.ci, p.ri + p.sy, p.sx, -p.sy));
        opts.append((p.ci, p.ri + p.sy, p.sx, -p.sy));
    }
    opts.append((p.ci, p.ri, -p.sx, p.sy));
    opts.append((p.ci, p.ri, p.sx, -p.sy));
    keep = [
        o
        for o in opts
        if not (o[0] == p.pci and o[1] == p.pri and o[2] == p.psx and o[3] == p.psy)
    ];
    if len(keep) > 0 {
        opts = keep;
    }
    (ci, ri, sx, sy) = opts[self.people_rng.below(len(opts))];
    p.pci = p.ci;
    p.pri = p.ri;
    p.psx = p.sx;
    p.psy = p.sy;
    p.ci = ci;
    p.ri = ri;
    p.sx = sx;
    p.sy = sy;
}

impl Game.setup_people {
    self.people_rng = Rng(
        state=(((abs(self.seed) % 2147483646) * 69621 + 7777777) % 2147483646) + 1
    );
    gen = self.people_rng;
    for i in range(3) {
        gen.next();
    }
    self.people = [];
    if len(self.grid_cols) < 2 or len(self.grid_rows) < 2 {
        return;
    }
    shirts = [
        [0.85, 0.25, 0.30],
        [0.25, 0.55, 0.85],
        [0.30, 0.70, 0.40],
        [0.92, 0.92, 0.90],
        [0.65, 0.40, 0.75],
        [0.95, 0.75, 0.25],
        [0.20, 0.22, 0.26],
        [0.90, 0.50, 0.65],
    ];
    pants = [[0.16, 0.22, 0.40], [0.25, 0.25, 0.27], [0.45, 0.35, 0.25], [0.12, 0.12, 0.14]];
    for i in range(PEOPLE_COUNT) {
        ci = gen.below(len(self.grid_cols));
        ri = gen.below(len(self.grid_rows));
        sx = 1 if gen.next() < 0.5 else -1;
        sy = 1 if gen.next() < 0.5 else -1;
        p = Person(
            ci=ci,
            ri=ri,
            sx=sx,
            sy=sy,
            pci=ci,
            pri=ri,
            psx=sx,
            psy=sy,
            speed=22.0 + gen.next() * 14.0,
            phase=gen.next() * 6.0,
            shirt=shirts[gen.below(len(shirts))],
            pants=pants[gen.below(len(pants))],
        );
        self.next_corner(p);
        a = self.corner(p.pci, p.pri, p.psx, p.psy);
        b = self.corner(p.ci, p.ri, p.sx, p.sy);
        f = gen.next() * 0.8;
        p.x = a.x + (b.x - a.x) * f;
        p.y = a.y + (b.y - a.y) * f;
        p.angle = Math.atan2(b.y - a.y, b.x - a.x);
        p.pace = p.speed;
        self.people.append(p);
    }
}

impl Game.move_people(dt: float) {
    for p in self.people {
        t = self.corner(p.ci, p.ri, p.sx, p.sy);
        dx = t.x - p.x;
        dy = t.y - p.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist < 3.0 {
            self.next_corner(p);
            t = self.corner(p.ci, p.ri, p.sx, p.sy);
            dx = t.x - p.x;
            dy = t.y - p.y;
            dist = Math.sqrt(dx * dx + dy * dy);
        }
        if dist < 0.001 {
            continue;
        }
        da = Math.atan2(dy, dx) - p.angle;
        da = Math.atan2(Math.sin(da), Math.cos(da));
        p.angle += da * (1.0 - Math.exp(-7.0 * dt));
        want = p.speed * (0.45 if abs(da) > 0.5 else 1.0);
        if p.flee > 0.0 {
            p.flee -= dt;
            want = max(want, 92.0);
        }
        if p.pace < want {
            p.pace = min(want, p.pace + (260.0 if p.flee > 0.0 else 70.0) * dt);
        } else {
            p.pace = max(want, p.pace - 90.0 * dt);
        }
        stride = min(dist, p.pace * dt);
        p.x += dx / dist * stride;
        p.y += dy / dist * stride;
        p.phase += p.pace * dt * 0.16;
    }
}

impl Game.raise_wanted(level: int) {
    if self.wanted < level {
        self.set_wanted(level);
    }
}

impl Game.set_wanted(level: int) {
    level = max(0, min(MAX_WANTED, level));
    self.wanted = level;
    if level < 3 {
        self.helis = [];
    }
    self.map_age = 99.0;
    if level <= 0 {
        self.pursuit_left = 0.0;
        self.pursuit_reason = "";
        self.officers = [];
    } elif self.pursuit_left <= 0.0 {
        self.pursuit_left = PURSUIT_SECONDS;
        self.pursuit_reason = "wanted";
    }
    self.chasing = self.wanted > 0;
}

impl Game.arrest {
    if not self.running or self.over {
        return;
    }
    self.lives -= 1;
    self.arrests += 1;
    self.wanted = 0;
    self.pursuit_left = 0.0;
    self.pursuit_reason = "";
    self.was_speeding = False;
    self.officers = [];
    self.helis = [];
    self.heli_timer = 0.0;
    self.weapon = "";
    self.ammo = 0;
    self.chasing = False;
    for p in self.police {
        if p.disabled {
            continue;
        }
        p.x = p.home_x;
        p.y = p.home_y;
        p.speed = 0.0;
        p.parked = False;
    }
    st = self.station;
    sx = float((st.col + 1) * TILE) + 21.0;
    sy = st.y;
    if st.col < 0 {
        sx = self.start_x;
        sy = self.start_y;
    }
    if len(self.cars) > 0 {
        car = self.cars[0];
        car.driving = False;
        car.speed = 0.0;
        car.damage = 0.0;
        self.car_idx = 0;
    }
    self.on_foot = False;
    self.teleport(sx, sy, Math.PI / 2.0);
    self.message = "Busted! Released at the police station";
    self.message_left = 2.0;
    if self.lives <= 0 {
        self.lives = 0;
        self.end_round();
    }
}

impl Game.move_helis(dt: float) {
    want = 0;
    if self.wanted >= 3 {
        want = min(3, self.wanted - 2);
    }
    while len(self.helis) > want {
        self.helis.pop();
    }
    if len(self.helis) < want {
        if self.heli_timer <= 0.0 {
            a = self.people_rng.next() * Math.PI * 2.0;
            hx = max(-120.0, min(WORLD_W + 120.0, self.x + Math.cos(a) * HELI_SPAWN_DIST));
            hy = max(-120.0, min(WORLD_H + 120.0, self.y + Math.sin(a) * HELI_SPAWN_DIST));
            self.helis.append(
                Heli(
                    x=hx,
                    y=hy,
                    angle=a + Math.PI,
                    vx=-Math.cos(a) * HELI_SPEED * 0.6,
                    vy=-Math.sin(a) * HELI_SPEED * 0.6,
                    orbit=len(self.helis) * 2.1,
                ),
            );
            self.heli_timer = 1.0;
        } else {
            self.heli_timer -= dt;
        }
    } else {
        self.heli_timer = 0.0;
    }
    for h in self.helis {
        h.orbit += dt * 0.8;
        tx = self.x + Math.cos(h.orbit) * 70.0;
        ty = self.y + Math.sin(h.orbit) * 70.0;
        dx = tx - h.x;
        dy = ty - h.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        wx = 0.0;
        wy = 0.0;
        if dist > 0.001 {
            top = min(HELI_SPEED, 20.0 + dist * 2.0);
            wx = dx / dist * top - Math.sin(h.orbit) * 56.0;
            wy = dy / dist * top + Math.cos(h.orbit) * 56.0;
        }
        ax = wx - h.vx;
        ay = wy - h.vy;
        need = Math.sqrt(ax * ax + ay * ay);
        push = HELI_ACCEL * dt;
        if need > push {
            ax = ax / need * push;
            ay = ay / need * push;
        }
        h.vx += ax;
        h.vy += ay;
        h.x += h.vx * dt;
        h.y += h.vy * dt;
        h.speed = Math.sqrt(h.vx * h.vx + h.vy * h.vy);
        if h.speed > 5.0 {
            da = Math.atan2(h.vy, h.vx) - h.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            h.angle += da * (1.0 - Math.exp(-3.0 * dt));
        }
    }
}

impl Game.near_store -> int {
    if not self.on_foot {
        return -1;
    }
    for k in range(len(self.stores)) {
        st = self.stores[k];
        if Math.hypot(st.x - self.x, st.y - self.y) <= STORE_RADIUS {
            return k;
        }
    }
    return -1;
}

impl Game.steal_weapon(k: int) -> bool {
    if not self.running or self.over or k < 0 or k >= len(self.stores) {
        return False;
    }
    self.weapon = self.store_weapon();
    self.ammo = 8 if self.weapon == "shotgun" else 12;
    self.offence("armed robbery");
    self.raise_wanted(2);
    self.message = f"Stole a {self.weapon}!";
    self.message_left = 1.5;
    return True;
}

impl Game.use_key -> bool {
    if not self.running or self.over {
        return False;
    }
    k = self.near_store();
    if k >= 0 {
        return self.steal_weapon(k);
    }
    return self.toggle_car();
}

impl Game.pursuit_active -> bool {
    return self.pursuit_left > 0.0;
}

impl Game.wreck_mode -> bool {
    return self.running and not self.over and not self.on_foot and self.wrecked();
}

impl Game.offence(reason: str) {
    if not self.running or self.over {
        return;
    }
    if self.pursuit_left <= 0.0 {
        self.map_age = 99.0;
        self.grace = max(self.grace, RESPONSE_SECONDS);
    }
    self.pursuit_left = PURSUIT_SECONDS;
    self.pursuit_reason = reason;
    if self.wanted < 1 {
        self.wanted = 1;
    }
    self.chasing = True;
}

impl Game.end_pursuit {
    self.pursuit_left = 0.0;
    self.pursuit_reason = "";
    self.wanted = 0;
    self.helis = [];
    self.heli_timer = 0.0;
    self.officers = [];
    self.chasing = False;
}

impl Game.wreck_car {
    if not self.running or self.over {
        return;
    }
    if self.car_idx < 0 or self.car_idx >= len(self.cars) {
        return;
    }
    car = self.cars[self.car_idx];
    car.damage = 100.0;
    car.speed = 0.0;
    if not self.on_foot {
        self.speed = 0.0;
        self.steer = 0.0;
        self.rebound = False;
    }
    self.message = "Car wrecked! The police are coming";
    self.message_left = 3.0;
    self.offence("wrecked car");
}

impl Game.hit_things(dt: float) {
    mine = self.car_id();
    fade = Math.exp(-3.0 * dt);
    v = abs(self.speed);
    driving = not self.on_foot and v > HIT_SPEED;
    dirn = 1.0 if self.speed >= 0.0 else -1.0;
    mx = Math.cos(self.angle) * dirn;
    my = Math.sin(self.angle) * dirn;
    for o in self.cars {
        if o.hit_cd > 0.0 {
            o.hit_cd -= dt;
        }
        if o.push_x != 0.0 or o.push_y != 0.0 {
            nx = o.x + o.push_x * dt;
            ny = o.y + o.push_y * dt;
            if o.id != mine and not self.blocked(nx, ny) {
                o.x = nx;
                o.y = ny;
            }
            o.push_x = o.push_x * fade;
            o.push_y = o.push_y * fade;
            if abs(o.push_x) + abs(o.push_y) < 2.0 {
                o.push_x = 0.0;
                o.push_y = 0.0;
            }
        }
        if not driving or o.id == mine or o.hit_cd > 0.0 {
            continue;
        }
        rx = self.x - o.x;
        ry = self.y - o.y;
        if abs(rx) > 20.0 or abs(ry) > 20.0 {
            continue;
        }
        ca = Math.cos(o.angle);
        sa = Math.sin(o.angle);
        if abs(rx * ca + ry * sa) < 16.0 and abs(ry * ca - rx * sa) < 9.5 {
            if (-rx) * mx + (-ry) * my < 0.0 {
                continue;
            }
            o.hit_cd = 1.2;
            o.push_x = mx * v * 1.1;
            o.push_y = my * v * 1.1;
            if o.driving {
                o.speed = 0.0;
            }
            if self.blocked(o.x + mx * 6.0, o.y + my * 6.0) and not self.rebound {
                self.bounce = -dirn * max(30.0, BOUNCE * v);
                self.rebound = True;
                self.stall = STALL_SECONDS;
            } else {
                lose = self.slow(v * 0.3);
                self.speed -= lose * dirn;
            }
            self.message = "You hit a car!";
            self.message_left = 1.2;
            self.offence("hit a car");
            if self.car_idx >= 0 and self.car_idx < len(self.cars) {
                car = self.cars[self.car_idx];
                car.damage = min(
                    100.0, car.damage + max(1.0, HIT_DAMAGE * Math.pow(v / TOP_SPEED, 1.5))
                );
                if car.damage >= 100.0 {
                    self.message = "Car wrecked! The police are coming";
                    self.message_left = 3.0;
                    self.offence("wrecked car");
                }
            }
        }
    }
    for q in self.people {
        if q.hit_cd > 0.0 {
            q.hit_cd -= dt;
        }
        if q.push_x != 0.0 or q.push_y != 0.0 {
            q.x += q.push_x * dt;
            q.y += q.push_y * dt;
            q.push_x = q.push_x * fade;
            q.push_y = q.push_y * fade;
            if abs(q.push_x) + abs(q.push_y) < 2.0 {
                q.push_x = 0.0;
                q.push_y = 0.0;
            }
        }
        if not driving or q.hit_cd > 0.0 {
            continue;
        }
        if Math.hypot(q.x - self.x, q.y - self.y) < CAR_RADIUS + 2.0 {
            q.hit_cd = 1.5;
            push = min(140.0, v) * 0.8 + 20.0;
            q.push_x = mx * push;
            q.push_y = my * push;
            self.message = "You hit a person!";
            self.message_left = 1.2;
            self.offence("hit a person");
        }
    }
}

impl Game.move_officers(dt: float) {
    if not self.wreck_mode() or not self.chasing {
        self.officers = [];
        return;
    }
    if len(self.officers) == 0 {
        if self.grace > 0.0 or abs(self.speed) >= ARREST_SPEED {
            return;
        }
        best: Police | None = None;
        best_d = 99999.0;
        for p in self.police {
            d = Math.hypot(p.x - self.x, p.y - self.y);
            if not p.disabled and (p.parked or d < CATCH_RADIUS * 2.0) and d < best_d {
                best_d = d;
                best = p;
            }
        }
        if best is None {
            return;
        }
        ca = Math.cos(best.angle);
        sa = Math.sin(best.angle);
        for side in [-1.0, 1.0] {
            self.officers.append(
                Officer(
                    x=best.x - sa * 8.0 * side,
                    y=best.y + ca * 8.0 * side,
                    angle=best.angle,
                    side=side,
                ),
            );
        }
        self.officer_time = 0.0;
        self.message = "Officers are coming to arrest you";
        self.message_left = 2.5;
        return;
    }
    self.officer_time += dt;
    ha = Math.cos(self.angle);
    hb = Math.sin(self.angle);
    arrived = 0;
    for o in self.officers {
        tx = self.x - hb * OFFICER_REACH * o.side;
        ty = self.y + ha * OFFICER_REACH * o.side;
        dx = tx - o.x;
        dy = ty - o.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist < 1.5 {
            arrived += 1;
            da = Math.atan2(self.y - o.y, self.x - o.x) - o.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            o.angle += da * (1.0 - Math.exp(-8.0 * dt));
            continue;
        }
        pace = max(OFFICER_SPEED, dist / max(0.2, 6.0 - self.officer_time));
        stride = min(dist, pace * dt);
        o.x += dx / dist * stride;
        o.y += dy / dist * stride;
        da = Math.atan2(dy, dx) - o.angle;
        da = Math.atan2(Math.sin(da), Math.cos(da));
        o.angle += da * (1.0 - Math.exp(-8.0 * dt));
        o.phase += pace * dt * 0.16;
    }
    if arrived > 0 and self.officer_time >= ARREST_WALK {
        self.arrest();
        self.grace = GRACE_SECONDS * 2.0;
    }
}

impl Game.store_weapon -> str {
    arms = ["pistol", "shotgun", "rifle"];
    return arms[min(len(arms) - 1, self.arrests + self.wanted) % len(arms)];
}

impl Game.can_fire -> bool {
    return self.running and not self.over and self.weapon != "" and self.ammo > 0;
}

impl Game.shot_reach(tx: float, ty: float, rad: float) -> float {
    dx = tx - self.x;
    dy = ty - self.y;
    d = Math.sqrt(dx * dx + dy * dy);
    if d > SHOT_RANGE or d < 0.001 {
        return -1.0;
    }
    ca = Math.cos(self.angle);
    sa = Math.sin(self.angle);
    along = dx * ca + dy * sa;
    if along <= 0.0 {
        return -1.0;
    }
    side = abs(dy * ca - dx * sa);
    if Math.atan2(side, along) <= SHOT_ARC or side <= rad {
        return d;
    }
    return -1.0;
}

impl Game.fire -> bool {
    if not self.can_fire() {
        return False;
    }
    self.ammo -= 1;
    self.shots += 1;
    ca = Math.cos(self.angle);
    sa = Math.sin(self.angle);
    mine = self.car_id();
    best = SHOT_RANGE + 1.0;
    kind = "";
    idx = -1;
    for i in range(len(self.cars)) {
        c = self.cars[i];
        if c.id == mine {
            continue;
        }
        d = self.shot_reach(c.x, c.y, CAR_RADIUS);
        if d >= 0.0 and d < best {
            best = d;
            kind = "car";
            idx = i;
        }
    }
    for i in range(len(self.police)) {
        p = self.police[i];
        d = self.shot_reach(p.x, p.y, CAR_RADIUS);
        if d >= 0.0 and d < best {
            best = d;
            kind = "police";
            idx = i;
        }
    }
    for i in range(len(self.people)) {
        q = self.people[i];
        d = self.shot_reach(q.x, q.y, FOOT_RADIUS);
        if d >= 0.0 and d < best {
            best = d;
            kind = "person";
            idx = i;
        }
    }
    self.message = "Shots fired!";
    if kind == "car" {
        c = self.cars[idx];
        c.damage = min(100.0, c.damage + 15.0);
        c.push_x = ca * 30.0;
        c.push_y = sa * 30.0;
        if c.driving {
            c.speed = 0.0;
        }
        self.message = "You shot a car!";
    } elif kind == "police" {
        p = self.police[idx];
        p.hits += 1;
        self.message = "You shot a police car!";
        if p.hits >= POLICE_HITS {
            if not p.disabled {
                self.message = "Police car disabled!";
            }
            p.disabled = True;
            p.speed = 0.0;
            p.parked = False;
        }
    } elif kind == "person" {
        q = self.people[idx];
        q.flee = FLEE_SECONDS;
        q.hit_cd = 1.5;
        q.push_x = ca * 45.0;
        q.push_y = sa * 45.0;
        t = self.corner(q.ci, q.ri, q.sx, q.sy);
        if (t.x - q.x) * (self.x - q.x) + (t.y - q.y) * (self.y - q.y) > 0.0 {
            (q.ci, q.pci) = (q.pci, q.ci);
            (q.ri, q.pri) = (q.pri, q.ri);
            (q.sx, q.psx) = (q.psx, q.sx);
            (q.sy, q.psy) = (q.psy, q.sy);
        }
        self.message = "You shot at a person! They ran";
    }
    if kind != "" {
        self.hits += 1;
    }
    self.message_left = 1.2;
    self.shot_left = SHOT_FLASH;
    self.shot_x = self.x;
    self.shot_y = self.y;
    self.shot_angle = self.angle;
    self.shot_len = best if kind != "" else SHOT_RANGE;
    level = min(MAX_WANTED, self.wanted + 1);
    self.offence("shots fired");
    self.set_wanted(level);
    return True;
}

impl Game.prompt -> str {
    if not self.running or self.over {
        return "";
    }
    parts: list[str] = [];
    if not self.on_foot {
        parts.append("Press E to get out");
    } elif self.near_store() >= 0 {
        parts.append(f"Press E to take the {self.store_weapon()}");
    } elif self.near_car() >= 0 {
        parts.append("Press E to get in");
    }
    if self.can_fire() {
        parts.append("Press F to fire");
    }
    return "  ·  ".join(parts);
}
