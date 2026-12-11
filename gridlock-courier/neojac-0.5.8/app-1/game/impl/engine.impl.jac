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
    self.chasing = self.wanted > 0 or (not self.on_foot and abs(self.speed) > SPEED_LIMIT);
    self.move_police(dt);
    self.move_helis(dt);
    if self.grace <= 0.0 and self.chasing {
        for p in self.police {
            if Math.hypot(p.x - self.x, p.y - self.y) < CATCH_RADIUS {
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
        da = turn * TURN_RATE * dt * factor;
        da = max(-self.turn_left, min(self.turn_left, da));
        self.turn_left -= abs(da);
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
        self.people.append(p);
    }
}

impl Game.move_people(dt: float) {
    for p in self.people {
        t = self.corner(p.ci, p.ri, p.sx, p.sy);
        dx = t.x - p.x;
        dy = t.y - p.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        stride = p.speed * dt;
        if dist <= stride or dist < 0.001 {
            p.x = t.x;
            p.y = t.y;
            self.next_corner(p);
            t = self.corner(p.ci, p.ri, p.sx, p.sy);
            dx = t.x - p.x;
            dy = t.y - p.y;
            dist = Math.sqrt(dx * dx + dy * dy);
            stride = max(0.0, stride - dist);
            stride = 0.0;
        } else {
            p.x += dx / dist * stride;
            p.y += dy / dist * stride;
        }
        if dist > 0.001 {
            da = Math.atan2(dy, dx) - p.angle;
            da = Math.atan2(Math.sin(da), Math.cos(da));
            p.angle += da * (1.0 - Math.exp(-10.0 * dt));
        }
        p.phase += p.speed * dt * 0.16;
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
    self.chasing = self.wanted > 0 or (not self.on_foot and abs(self.speed) > SPEED_LIMIT);
}

impl Game.arrest {
    if not self.running or self.over {
        return;
    }
    self.lives -= 1;
    self.arrests += 1;
    self.wanted = 0;
    self.helis = [];
    self.heli_timer = 0.0;
    self.weapon = "";
    self.chasing = False;
    for p in self.police {
        p.x = p.home_x;
        p.y = p.home_y;
        p.speed = 0.0;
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
            self.helis.append(Heli(x=hx, y=hy, angle=a + Math.PI, orbit=len(self.helis) * 2.1));
            self.heli_timer = 1.0;
        } else {
            self.heli_timer -= dt;
        }
    } else {
        self.heli_timer = 0.0;
    }
    for h in self.helis {
        h.orbit += dt * 0.9;
        tx = self.x + Math.cos(h.orbit) * 22.0;
        ty = self.y + Math.sin(h.orbit) * 22.0;
        dx = tx - h.x;
        dy = ty - h.y;
        dist = Math.sqrt(dx * dx + dy * dy);
        if dist < 0.001 {
            continue;
        }
        top = min(HELI_SPEED, 30.0 + dist * 2.5);
        if h.speed < top {
            h.speed = min(top, h.speed + HELI_ACCEL * dt);
        } else {
            h.speed = max(top, h.speed - HELI_ACCEL * dt);
        }
        stride = min(dist, h.speed * dt);
        h.x += dx / dist * stride;
        h.y += dy / dist * stride;
        da = Math.atan2(dy, dx) - h.angle;
        da = Math.atan2(Math.sin(da), Math.cos(da));
        h.angle += da * (1.0 - Math.exp(-3.0 * dt));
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
    arms = ["pistol", "shotgun", "rifle"];
    self.weapon = arms[min(len(arms) - 1, self.arrests + self.wanted) % len(arms)];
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
