impl is_block(c: int, r: int) -> bool {
    if c < 0 or r < 0 or c >= COLS or r >= ROWS {
        return False;
    }
    g = world.grid[r * COLS + c];
    return g == 1 or g == 2;
}

impl place_cars(w: World) {
    rng = Rng(s=mix_seed(w.seed + 4241));
    w.traffic_rng = Rng(s=mix_seed(w.seed + 911));
    w.cars = [Car(id=0, x=w.car_x, y=w.car_y, angle=w.angle, driver=1, color=0)];
    w.car_id = 0;
    w.on_foot = False;
    w.walk_phase = 0.0;
    taken: list[Spot] = [];
    cands: list[list[float]] = [];
    for t in w.road_tiles {
        c = t % COLS;
        r = t // COLS;
        cx = c * TILE + TILE / 2.0;
        cy = r * TILE + TILE / 2.0;
        lb = is_block(c - 1, r);
        rb = is_block(c + 1, r);
        ub = is_block(c, r - 1);
        db = is_block(c, r + 1);
        if lb != rb and not solid_at(c, r - 1) and not solid_at(c, r + 1) {
            cands.append([cx - 6.0 if lb else cx + 6.0, cy, 1.5707963 if rng.next() < 0.5 else -1.5707963]);
        } elif ub != db and not solid_at(c - 1, r) and not solid_at(c + 1, r) {
            cands.append([cx, cy - 6.0 if ub else cy + 6.0, 0.0 if rng.next() < 0.5 else 3.1415926]);
        }
    }
    next_id = 1;
    placed = 0;
    tries = 0;
    while placed < PARKED_COUNT and tries < 600 and len(cands) > 0 {
        tries = tries + 1;
        cand = cands[rng.below(len(cands))];
        x = cand[0];
        y = cand[1];
        ok = (x - w.car_x) * (x - w.car_x) + (y - w.car_y) * (y - w.car_y) >= 170.0 * 170.0;
        for s in taken {
            if (s.x - x) * (s.x - x) + (s.y - y) * (s.y - y) < 120.0 * 120.0 {
                ok = False;
            }
        }
        if ok and not blocked(x, y) {
            taken.append(Spot(x=x, y=y));
            w.cars.append(Car(id=next_id, x=x, y=y, angle=cand[2], color=1 + rng.below(len(CAR_COLORS) - 1)));
            next_id = next_id + 1;
            placed = placed + 1;
        }
    }
    placed = 0;
    tries = 0;
    while placed < TRAFFIC_COUNT and tries < 600 {
        tries = tries + 1;
        t = w.road_tiles[rng.below(len(w.road_tiles))];
        spot = tile_center(t);
        ok = (spot.x - w.car_x) * (spot.x - w.car_x) + (spot.y - w.car_y) * (spot.y - w.car_y) >= 220.0 * 220.0;
        for s in taken {
            if (s.x - spot.x) * (s.x - spot.x) + (s.y - spot.y) * (s.y - spot.y) < 70.0 * 70.0 {
                ok = False;
            }
        }
        if ok {
            taken.append(spot);
            w.cars.append(
                Car(
                    id=next_id,
                    x=spot.x,
                    y=spot.y,
                    tx=spot.x,
                    ty=spot.y,
                    angle=rng.below(4) * 1.5707963,
                    traffic=True,
                    driver=2,
                    color=1 + rng.below(len(CAR_COLORS) - 1),
                    cruise=70.0 + rng.next() * 30.0,
                ),
            );
            next_id = next_id + 1;
            placed = placed + 1;
        }
    }
}

impl player_car -> Car | None {
    w = world;
    if w.on_foot or w.car_id < 0 or w.car_id >= len(w.cars) {
        return None;
    }
    return w.cars[w.car_id];
}

impl sync_player_car {
    w = world;
    k = player_car();
    if k is not None {
        k.x = w.car_x;
        k.y = w.car_y;
        k.angle = w.angle;
        k.speed = w.speed;
    }
}

impl nearest_free_car -> Car | None {
    w = world;
    best: Car | None = None;
    best_d = ENTER_DIST * ENTER_DIST;
    for k in w.cars {
        if k.driver != 0 {
            continue;
        }
        dx = k.x - w.car_x;
        dy = k.y - w.car_y;
        d = dx * dx + dy * dy;
        if d <= best_d {
            best = k;
            best_d = d;
        }
    }
    return best;
}

impl toggle_car {
    w = world;
    if w.over {
        return;
    }
    if w.on_foot {
        k = nearest_free_car();
        shop = nearest_store();
        if shop is not None and (w.weapon == "" or k is None) {
            steal_weapon(shop);
            return;
        }
        if k is None {
            show_message("No free car close enough.", 1.2);
            return;
        }
        k.driver = 1;
        k.speed = 0.0;
        k.traffic = False;
        w.on_foot = False;
        w.car_id = k.id;
        w.car_x = k.x;
        w.car_y = k.y;
        w.angle = k.angle;
        w.speed = 0.0;
        w.steer = 0.0;
        w.touching = False;
        w.car_dist_tile = -1;
        if k.id != 0 and not k.stolen {
            k.stolen = True;
            raise_wanted(1);
            show_message("Car stolen! Wanted level " + str(w.wanted) + "." + (" The package is still with you." if w.carrying else ""), 1.8);
        }
    } else {
        k = player_car();
        if k is not None {
            k.driver = 0;
            k.speed = 0.0;
            k.x = w.car_x;
            k.y = w.car_y;
            k.angle = w.angle;
        }
        ca = Math.cos(w.angle);
        sa = Math.sin(w.angle);
        ex = w.car_x;
        ey = w.car_y;
        for (al, lat) in [(0.0, -20.0), (0.0, 20.0), (-24.0, 0.0), (24.0, 0.0), (0.0, -28.0), (0.0, 28.0), (-16.0, -18.0), (-16.0, 18.0), (16.0, -18.0), (16.0, 18.0)] {
            px = w.car_x + ca * al - sa * lat;
            py = w.car_y + sa * al + ca * lat;
            if not blocked_r(px, py, FOOT_R) {
                ex = px;
                ey = py;
                break;
            }
        }
        w.car_x = ex;
        w.car_y = ey;
        w.on_foot = True;
        w.car_id = -1;
        w.speed = 0.0;
        w.steer = 0.0;
        w.touching = False;
    }
    update_camera(0.0, cam_mode == "first");
}

impl toggle_camera {
    cam_mode = "chase" if cam_mode == "first" else "first";
    update_camera(0.0, True);
}

impl camera_distance -> float {
    w = world;
    ref_y = 8.0 if w.on_foot else 6.0;
    dx = cam_x - w.car_x;
    dy = cam_y - ref_y;
    dz = cam_z - w.car_y;
    return Math.sqrt(dx * dx + dy * dy + dz * dz);
}

impl step_foot(dt: float) {
    w = world;
    up = key_down("ArrowUp");
    down = key_down("ArrowDown");
    left = key_down("ArrowLeft");
    right = key_down("ArrowRight");
    top = RUN_SPEED if key_down("Shift") else WALK_SPEED;
    want = 0.0;
    if up and not down {
        want = top;
    } elif down and not up {
        want = -top * 0.6;
    }
    dv = want - w.speed;
    lim = FOOT_ACCEL * dt;
    if dv > lim {
        dv = lim;
    } elif dv < -lim {
        dv = -lim;
    }
    w.speed = w.speed + dv;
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
    w.angle = w.angle + w.steer * FOOT_TURN * dt;
    if w.speed != 0.0 {
        nx = w.car_x + Math.cos(w.angle) * w.speed * dt;
        ny = w.car_y + Math.sin(w.angle) * w.speed * dt;
        if not blocked_r(nx, ny, FOOT_R) {
            w.car_x = nx;
            w.car_y = ny;
        } elif not blocked_r(nx, w.car_y, FOOT_R) {
            w.car_x = nx;
        } elif not blocked_r(w.car_x, ny, FOOT_R) {
            w.car_y = ny;
        }
        w.walk_phase = w.walk_phase + abs(w.speed) * dt * 0.2;
    }
}

impl move_traffic(car: Car, dt: float) {
    w = world;
    dx = car.tx - car.x;
    dy = car.ty - car.y;
    if dx * dx + dy * dy < 1.0 {
        cur_tile = tile_of(car.x, car.y);
        c = cur_tile % COLS;
        r = cur_tile // COLS;
        fc = c;
        fr = r - 1;
        if car.from_tile >= 0 {
            fc = c + (c - car.from_tile % COLS);
            fr = r + (r - car.from_tile // COLS);
        } else {
            fc = c + int(Math.round(Math.cos(car.angle)));
            fr = r + int(Math.round(Math.sin(car.angle)));
        }
        straight = -1;
        if not solid_at(fc, fr) {
            straight = fr * COLS + fc;
        }
        opts: list[int] = [];
        side_solid = False;
        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            nc = c + dc;
            nr = r + dr;
            ni = nr * COLS + nc;
            if solid_at(nc, nr) {
                if nc != fc and nr != fr {
                    side_solid = True;
                }
                continue;
            }
            if ni != car.from_tile {
                opts.append(ni);
            }
        }
        nxt = -1;
        if straight >= 0 and straight != car.from_tile and (side_solid or w.traffic_rng.next() < 0.55) {
            nxt = straight;
        } elif len(opts) > 0 {
            nxt = opts[w.traffic_rng.below(len(opts))];
        } elif car.from_tile >= 0 {
            nxt = car.from_tile;
        }
        if nxt >= 0 {
            car.from_tile = cur_tile;
            spot = tile_center(nxt);
            car.tx = spot.x;
            car.ty = spot.y;
        }
        dx = car.tx - car.x;
        dy = car.ty - car.y;
    }
    want = car.cruise;
    fx = Math.cos(car.angle);
    fy = Math.sin(car.angle);
    rx = w.car_x - car.x;
    ry = w.car_y - car.y;
    along = rx * fx + ry * fy;
    if along > 0 and along < 36.0 and abs(rx * fy - ry * fx) < 15.0 {
        want = 0.0;
    }
    for o in w.cars {
        if o.id == car.id or o.driver != 2 {
            continue;
        }
        ox = o.x - car.x;
        oy = o.y - car.y;
        al = ox * fx + oy * fy;
        if al > 0 and al < 30.0 and abs(ox * fy - oy * fx) < 12.0 and Math.cos(o.angle - car.angle) > 0.3 {
            want = 0.0;
        }
    }
    if car.speed < want {
        car.speed = min(want, car.speed + 110.0 * dt);
    } else {
        car.speed = max(want, car.speed - 320.0 * dt);
    }
    d = Math.sqrt(dx * dx + dy * dy);
    if d > 0.5 {
        target = Math.atan2(dy, dx);
        hd = Math.atan2(Math.sin(target - car.angle), Math.cos(target - car.angle));
        car.angle = car.angle + hd * (1.0 - Math.exp(-9.0 * dt));
    }
    budget = car.speed * dt;
    if d <= budget {
        car.x = car.tx;
        car.y = car.ty;
    } elif d > 0.001 {
        car.x = car.x + dx / d * budget;
        car.y = car.y + dy / d * budget;
    }
}

impl pick_up {
    w = world;
    w.carrying = True;
    w.picked_at = w.elapsed;
    w.target = tile_center(spot_tile(pick_rng, Spot(x=w.car_x, y=w.car_y), 260.0, 900.0));
    show_message("Package picked up! Deliver it to the green target.", 2.0);
}

impl debug_pickup {
    if not world.carrying and not world.over {
        pick_up();
    }
}

impl car_js(c: Car) -> any {
    return Object.fromEntries([("id", c.id), ("x", c.x), ("y", c.y), ("occupied", c.driver != 0)]);
}

impl rgb_css(c: list[float]) -> str {
    return "rgb(" + str(int(c[0] * 255)) + "," + str(int(c[1] * 255)) + "," + str(int(c[2] * 255)) + ")";
}
