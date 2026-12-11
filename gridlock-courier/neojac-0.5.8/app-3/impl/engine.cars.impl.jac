glob CAR_COLS: list[list[float]] = [
        [0.2, 0.55, 0.85], [0.92, 0.92, 0.9], [0.25, 0.7, 0.35], [0.95, 0.75, 0.15],
        [0.55, 0.3, 0.7], [0.15, 0.17, 0.2], [0.7, 0.72, 0.76], [0.1, 0.6, 0.62]
    ];

impl Game.spawn_cars {
    rng = Rng(s=(self.norm * 31 + 7) % 2147483647 + 1);
    rng.next();
    spots = self.road_spots();
    cars: list[Car] = [
        Car(id=1, x=self.start_x, y=self.start_y, ang=0.0, occupied=True, col=[0.88, 0.25, 0.16])
    ];
    taken: list[Spot] = [Spot(x=self.start_x, y=self.start_y)];
    total = PARKED + TRAFFIC;
    for i in range(total) {
        driving = i >= PARKED;
        gap = 200.0 if driving else 70.0;
        best = spots[rng.upto(len(spots))];
        for tries in range(50) {
            s = spots[rng.upto(len(spots))];
            ok = dist(s.x, s.y, self.start_x, self.start_y) >= gap;
            for t in taken {
                if dist(s.x, s.y, t.x, t.y) < 60.0 {
                    ok = False;
                }
            }
            best = s;
            if ok {
                break;
            }
        }
        taken.append(best);
        c = tile_of(best.x);
        r = tile_of(best.y);
        ang = 0.0;
        if self.is_road(c, r - 1) and self.is_road(c, r + 1) and not (self.is_road(c - 1, r) and self.is_road(c + 1, r)) {
            ang = PI / 2.0;
        }
        if rng.next() < 0.5 {
            ang = ang + PI;
        }
        car = Car(
            id=i + 2,
            x=best.x,
            y=best.y,
            ang=ang,
            tx=best.x,
            ty=best.y,
            col=CAR_COLS[i % len(CAR_COLS)],
        );
        if driving {
            car.driving = True;
            car.occupied = True;
            car.speed = TRAFFIC_SPEED;
            car.dc = int(Math.round(Math.cos(ang)));
            car.dr = int(Math.round(Math.sin(ang)));
        }
        cars.append(car);
    }
    self.traffic_rng = Rng(s=(self.norm * 17 + 5) % 2147483647 + 1);
    self.cars = cars;
    self.car_id = 1;
    self.on_foot = False;
    self.walk_phase = 0.0;
}

impl Game.player_car -> Car | None {
    if self.on_foot {
        return None;
    }
    for car in self.cars {
        if car.id == self.car_id {
            return car;
        }
    }
    return None;
}

impl Game.sync_car {
    car = self.player_car();
    if car is not None {
        car.x = self.x;
        car.y = self.y;
        car.ang = self.angle;
        car.speed = self.speed;
    }
}

impl Game.step_input {
    e = self.key_down("e");
    if e and not self.e_was and self.running {
        st = self.near_store();
        if st is not None {
            self.steal_weapon(st);
        } else {
            self.toggle_car();
        }
    }
    self.e_was = e;
    c = self.key_down("c");
    if c and not self.c_was {
        self.toggle_camera();
    }
    self.c_was = c;
}

impl Game.toggle_camera {
    self.cam_mode = "first" if self.cam_mode == "chase" else "chase";
    if self.cam_mode == "first" {
        self.cam_blend = 1.0;
    }
    self.hud_sig = "";
}

impl Game.toggle_car {
    if self.on_foot {
        self.enter_car();
    } else {
        self.exit_car();
    }
    self.hud_sig = "";
}

impl Game.exit_car {
    car = self.player_car();
    if car is None {
        return;
    }
    car.x = self.x;
    car.y = self.y;
    car.ang = self.angle;
    car.speed = 0.0;
    car.occupied = False;
    car.driving = False;
    c = Math.cos(self.angle);
    s = Math.sin(self.angle);
    offs: list[list[float]] = [
        [0.0, -20.0], [0.0, 20.0], [-26.0, 0.0], [26.0, 0.0],
        [0.0, -32.0], [0.0, 32.0], [-36.0, 0.0], [36.0, 0.0]
    ];
    px = self.x;
    py = self.y;
    for o in offs {
        qx = self.x + c * o[0] - s * o[1];
        qy = self.y + s * o[0] + c * o[1];
        if not self.foot_blocked(qx, qy) {
            px = qx;
            py = qy;
            break;
        }
    }
    self.x = px;
    self.y = py;
    self.speed = 0.0;
    self.touching = False;
    self.on_foot = True;
    self.car_id = -1;
    self.walk_phase = 0.0;
}

impl Game.enter_car -> bool {
    best: Car | None = None;
    best_d = ENTER_R;
    for car in self.cars {
        if not car.occupied {
            d = dist(car.x, car.y, self.x, self.y);
            if d <= best_d {
                best_d = d;
                best = car;
            }
        }
    }
    if best is None {
        best_d = ENTER_R * 0.8;
        for car in self.cars {
            if car.driving {
                d = dist(car.x, car.y, self.x, self.y);
                if d <= best_d {
                    best_d = d;
                    best = car;
                }
            }
        }
    }
    if best is None {
        return False;
    }
    if best.id != 1 {
        self.raise_wanted(1);
    }
    best.occupied = True;
    best.driving = False;
    best.speed = 0.0;
    self.car_id = best.id;
    self.on_foot = False;
    self.x = best.x;
    self.y = best.y;
    self.angle = best.ang;
    self.frame_angle = best.ang;
    self.speed = 0.0;
    self.touching = False;
    if self.blocked(self.x, self.y) {
        self.touching = True;
    }
    return True;
}

impl Game.foot_blocked(px: float, py: float) -> bool {
    if self.solid(px, py) {
        return True;
    }
    for k in range(4) {
        a = k * PI / 2.0 + PI / 4.0;
        if self.solid(px + FOOT_R * Math.cos(a), py + FOOT_R * Math.sin(a)) {
            return True;
        }
    }
    return False;
}

impl Game.step_foot(dt: float) {
    up = self.key_down("ArrowUp");
    down = self.key_down("ArrowDown");
    left = self.key_down("ArrowLeft");
    right = self.key_down("ArrowRight");
    fast = self.key_down("Shift");
    turn = 0.0;
    if left {
        turn = turn - 1.0;
    }
    if right {
        turn = turn + 1.0;
    }
    self.angle = self.angle + turn * FOOT_TURN * dt;
    want = 0.0;
    if up and not down {
        want = RUN if fast else WALK;
    } elif down and not up {
        want = 0.0 - WALK * 0.6;
    }
    v = self.speed;
    stepv = FOOT_ACCEL * dt;
    if v < want {
        v = min(want, v + stepv);
    } elif v > want {
        v = max(want, v - stepv);
    }
    self.speed = v;
    if v == 0.0 {
        return;
    }
    self.walk_phase = self.walk_phase + abs(v) * dt * 0.28;
    nx = self.x + Math.cos(self.angle) * v * dt;
    ny = self.y + Math.sin(self.angle) * v * dt;
    if not self.foot_blocked(nx, ny) {
        self.x = nx;
        self.y = ny;
    } elif not self.foot_blocked(nx, self.y) {
        self.x = nx;
    } elif not self.foot_blocked(self.x, ny) {
        self.y = ny;
    }
}

impl Game.choose_dir(car: Car) -> bool {
    c = tile_of(car.x);
    r = tile_of(car.y);
    opts: list[list[int]] = [];
    straight = False;
    for d in [[1, 0], [-1, 0], [0, 1], [0, -1]] {
        if d[0] == 0 - car.dc and d[1] == 0 - car.dr and (car.dc != 0 or car.dr != 0) {
            continue;
        }
        if self.is_road(c + d[0], r + d[1]) {
            opts.append(d);
            if d[0] == car.dc and d[1] == car.dr {
                straight = True;
            }
        }
    }
    pick: list[int] = [0, 0];
    if len(opts) == 0 {
        if self.is_road(c - car.dc, r - car.dr) and (car.dc != 0 or car.dr != 0) {
            pick = [0 - car.dc, 0 - car.dr];
        } else {
            return False;
        }
    } elif straight and self.traffic_rng.next() < 0.8 {
        pick = [car.dc, car.dr];
    } else {
        pick = opts[self.traffic_rng.upto(len(opts))];
    }
    car.dc = pick[0];
    car.dr = pick[1];
    car.tx = center(c + pick[0]);
    car.ty = center(r + pick[1]);
    return True;
}

impl Game.step_traffic(dt: float) {
    k = 1.0 - Math.exp(0.0 - 8.0 * dt);
    for car in self.cars {
        if not car.driving {
            continue;
        }
        hx = Math.cos(car.ang);
        hy = Math.sin(car.ang);
        dx = self.x - car.x;
        dy = self.y - car.y;
        ahead = dx * hx + dy * hy;
        side = abs(dy * hx - dx * hy);
        want = TRAFFIC_SPEED;
        if ahead > 0.0 and ahead < 36.0 and side < 18.0 {
            want = 0.0;
        }
        if car.speed < want {
            car.speed = min(want, car.speed + 120.0 * dt);
        } else {
            car.speed = max(want, car.speed - 260.0 * dt);
        }
        budget = car.speed * dt;
        guard = 0;
        while budget > 0.0 and guard < 4 {
            guard = guard + 1;
            d = dist(car.x, car.y, car.tx, car.ty);
            if d < 0.5 {
                car.x = car.tx;
                car.y = car.ty;
                if not self.choose_dir(car) {
                    car.speed = 0.0;
                    break;
                }
                d = dist(car.x, car.y, car.tx, car.ty);
            }
            if d <= budget {
                car.x = car.tx;
                car.y = car.ty;
                budget = budget - d;
            } else {
                car.x = car.x + (car.tx - car.x) / d * budget;
                car.y = car.y + (car.ty - car.y) / d * budget;
                budget = 0.0;
            }
        }
        wa = Math.atan2(car.dr, car.dc);
        da = wa - car.ang;
        while da > PI {
            da = da - 2.0 * PI;
        }
        while da < 0.0 - PI {
            da = da + 2.0 * PI;
        }
        car.ang = car.ang + da * k;
    }
}

impl Game.grab_package {
    p = self.pickup;
    if p is None {
        return;
    }
    self.pickup = None;
    self.picked_at = self.t;
    self.target = self.pick_near([p, Spot(x=self.x, y=self.y)], 260.0, 1000.0);
    self.hud_sig = "";
}

impl Game.debug_pickup {
    self.advance(performance.now());
    if not self.running {
        return;
    }
    self.grab_package();
}

impl Game.camera_view -> list[float] {
    cb = Math.cos(self.cam_yaw);
    sb = Math.sin(self.cam_yaw);
    ce = [
        self.cam_x - cb * self.cam_back, self.cam_h, self.cam_y - sb * self.cam_back,
        self.cam_x + cb * 45.0, 0.0, self.cam_y + sb * 45.0
    ];
    b = self.cam_blend;
    if b <= 0.0 {
        return ce;
    }
    c = Math.cos(self.angle);
    s = Math.sin(self.angle);
    fe: list[float] = [];
    if self.on_foot {
        ex = self.x + c * 2.0;
        ey = self.y + s * 2.0;
        fe = [ex, 15.0, ey, ex + c * 100.0, 11.0, ey + s * 100.0];
    } else {
        lx = -1.0;
        lz = -3.4;
        ex = self.x + c * lx - s * lz;
        ey = self.y + s * lx + c * lz;
        fe = [ex, 13.6, ey, ex + c * 100.0, 9.0, ey + s * 100.0];
    }
    if b >= 1.0 {
        return fe;
    }
    out: list[float] = [];
    for i in range(6) {
        out.append(ce[i] + (fe[i] - ce[i]) * b);
    }
    return out;
}

impl Game.camera_distance -> float {
    v = self.camera_view();
    return dist(v[0], v[2], self.x, self.y);
}

impl Game.draw_person(px: float, py: float, ang: float, phase: float, carry: bool) {
    sc = self.scene;
    if sc is None {
        return;
    }
    c = Math.cos(ang);
    s = Math.sin(ang);
    swing = Math.sin(phase) * 2.2 if abs(self.speed) > 1.0 else 0.0;
    skin = [0.93, 0.76, 0.6];
    shirt = [0.15, 0.75, 0.85];
    pants = [0.18, 0.2, 0.32];
    parts: list[list[any]] = [
        [swing, 3.5, 1.6, 2.4, 7.0, 2.2, pants],
        [0.0 - swing, 3.5, -1.6, 2.4, 7.0, 2.2, pants],
        [0.0, 10.5, 0.0, 3.6, 7.0, 6.0, shirt],
        [0.0, 15.8, 0.0, 3.6, 3.6, 3.6, skin],
        [0.0, 17.6, 0.0, 3.9, 1.2, 3.9, [0.25, 0.16, 0.1]]
    ];
    if carry {
        parts.append([3.6, 10.5, 0.0, 6.0, 6.0, 6.0, [0.78, 0.53, 0.2]]);
        parts.append([2.0, 10.5, 3.4, 4.0, 1.8, 1.8, shirt]);
        parts.append([2.0, 10.5, -3.4, 4.0, 1.8, 1.8, shirt]);
    } else {
        parts.append([0.0 - swing, 10.0, 3.6, 1.8, 6.0, 1.6, shirt]);
        parts.append([swing, 10.0, -3.6, 1.8, 6.0, 1.6, shirt]);
    }
    for p in parts {
        lx: float = p[0];
        lz: float = p[2];
        sc.box(px + c * lx - s * lz, p[1], py + s * lx + c * lz, c, s, p[3], p[4], p[5], p[6], 0.0);
    }
}
