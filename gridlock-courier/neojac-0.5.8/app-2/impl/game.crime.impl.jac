impl door_candidates(w: World) -> list[Store] {
    out: list[Store] = [];
    for t in w.road_tiles {
        c = t % COLS;
        r = t // COLS;
        if solid_at(c - 1, r) or solid_at(c + 1, r) {
            continue;
        }
        ub = is_block(c, r - 1);
        db = is_block(c, r + 1);
        if ub == db {
            continue;
        }
        if world.grid[(r - 1) * COLS + c if ub else (r + 1) * COLS + c] != 1 {
            continue;
        }
        cx = c * TILE + TILE / 2.0;
        cy = r * TILE + TILE / 2.0;
        side = -1.0 if ub else 1.0;
        out.append(Store(x=cx, y=cy + side * 9.0, fx=cx, fy=cy + side * 16.0, side=side));
    }
    return out;
}

impl place_extras(w: World) {
    rng = Rng(s=mix_seed(w.seed + 6007));
    w.people_rng = Rng(s=mix_seed(w.seed + 3301));
    w.wanted = 0;
    w.arrests = 0;
    w.calm = 0.0;
    w.helis = [];
    w.heli_cool = 0.0;
    w.weapon = "";
    w.weapons_taken = 0;
    w.stores = [];
    cands = door_candidates(w);
    if len(cands) == 0 {
        for t in w.road_tiles[0:3] {
            sp = tile_center(t);
            cands.append(Store(x=sp.x, y=sp.y, fx=sp.x, fy=sp.y - 16.0, side=-1.0));
        }
    }
    picked: list[Store] = [];
    homes: list[Spot] = [Spot(x=w.car_x, y=w.car_y)];
    for cop in w.cops {
        homes.append(Spot(x=cop.home_x, y=cop.home_y));
    }
    want = 3;
    for attempt in range(400) {
        if len(picked) >= want {
            break;
        }
        cand = cands[rng.below(len(cands))];
        ok = True;
        sx = cand.x - w.car_x;
        sy = cand.y - w.car_y;
        if sx * sx + sy * sy < 220.0 * 220.0 and attempt < 300 {
            ok = False;
        }
        for o in picked {
            dx = o.x - cand.x;
            dy = o.y - cand.y;
            if dx * dx + dy * dy < 420.0 * 420.0 and attempt < 300 {
                ok = False;
            }
        }
        for h in homes[1:] {
            if (h.x - cand.x) * (h.x - cand.x) + (h.y - cand.y) * (h.y - cand.y) < 320.0 * 320.0 and attempt < 300 {
                ok = False;
            }
        }
        for k in w.cars {
            if not k.traffic and (k.x - cand.x) * (k.x - cand.x) + (k.y - cand.y) * (k.y - cand.y) < 40.0 * 40.0 {
                ok = False;
            }
        }
        if ok or attempt > 380 {
            picked.append(cand);
        }
    }
    while len(picked) < want {
        picked.append(cands[rng.below(len(cands))]);
    }
    st = picked[0];
    w.station = Store(kind="police", x=st.x, y=st.y, fx=st.fx, fy=st.fy, side=st.side);
    for s in picked[1:] {
        w.stores.append(Store(kind="weapons", x=s.x, y=s.y, fx=s.fx, fy=s.fy, side=s.side));
    }
    w.people = [];
    for i in range(PEOPLE_COUNT) {
        t = w.road_tiles[rng.below(len(w.road_tiles))];
        p = Person(pace=26.0 + rng.next() * 16.0, phase=rng.next() * 6.0, shirt=rng.below(len(CAR_COLORS)));
        place_person(w, p, t);
        w.people.append(p);
    }
}

impl place_person(w: World, p: Person, t: int) {
    sp = tile_center(t);
    p.x = sp.x;
    p.y = sp.y;
    p.tx = sp.x;
    p.ty = sp.y;
    p.from_tile = -1;
    p.panic = 0.0;
}

impl person_next(p: Person) {
    w = world;
    cur = tile_of(p.x, p.y);
    c = cur % COLS;
    r = cur // COLS;
    fwd = -1;
    if p.from_tile >= 0 {
        fc = c + (c - p.from_tile % COLS);
        fr = r + (r - p.from_tile // COLS);
        if not solid_at(fc, fr) {
            fwd = fr * COLS + fc;
        }
    }
    opts: list[int] = [];
    for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        nc = c + dc;
        nr = r + dr;
        if not solid_at(nc, nr) {
            ni = nr * COLS + nc;
            if ni != p.from_tile {
                opts.append(ni);
            }
        }
    }
    nxt = -1;
    if fwd >= 0 and w.people_rng.next() < 0.65 {
        nxt = fwd;
    } elif len(opts) > 0 {
        nxt = opts[w.people_rng.below(len(opts))];
    } elif p.from_tile >= 0 {
        nxt = p.from_tile;
    }
    if nxt < 0 {
        return;
    }
    dc = nxt % COLS - c;
    dr = nxt // COLS - r;
    sp = tile_center(nxt);
    p.from_tile = cur;
    p.tx = sp.x - dr * 10.0;
    p.ty = sp.y + dc * 10.0;
}

impl step_people(dt: float) {
    w = world;
    fast_car = (not w.on_foot) and abs(w.speed) > 50.0;
    for p in w.people {
        dx = p.tx - p.x;
        dy = p.ty - p.y;
        if dx * dx + dy * dy < 1.0 {
            person_next(p);
            dx = p.tx - p.x;
            dy = p.ty - p.y;
        }
        if fast_car {
            rx = p.x - w.car_x;
            ry = p.y - w.car_y;
            if rx * rx + ry * ry < 48.0 * 48.0 {
                p.panic = 2.5;
            }
        }
        pace = p.pace * (2.4 if p.panic > 0.0 else 1.0);
        if p.panic > 0.0 {
            p.panic = max(0.0, p.panic - dt);
        }
        d = Math.sqrt(dx * dx + dy * dy);
        budget = pace * dt;
        if d > 0.3 {
            want = Math.atan2(dy, dx);
            hd = Math.atan2(Math.sin(want - p.angle), Math.cos(want - p.angle));
            p.angle = p.angle + hd * (1.0 - Math.exp(-12.0 * dt));
        }
        if d <= budget {
            p.x = p.tx;
            p.y = p.ty;
        } elif d > 0.001 {
            p.x = p.x + dx / d * budget;
            p.y = p.y + dy / d * budget;
        }
        p.phase = p.phase + budget * 0.22;
    }
}

impl set_wanted(n: int) {
    w = world;
    v = max(0, min(MAX_WANTED, n));
    if v > w.wanted {
        w.calm = 0.0;
    }
    w.wanted = v;
    if w.wanted < 3 {
        w.helis = [];
    }
    if w.wanted == 0 {
        w.calm = 0.0;
    }
    w.car_dist_tile = -1;
}

impl raise_wanted(n: int) {
    w = world;
    if w.wanted < n {
        set_wanted(n);
    }
    w.calm = 0.0;
}

impl update_wanted(dt: float) {
    w = world;
    if w.wanted <= 0 {
        return;
    }
    near = False;
    for cop in w.cops {
        dx = cop.x - w.car_x;
        dy = cop.y - w.car_y;
        if dx * dx + dy * dy < CALM_DIST * CALM_DIST {
            near = True;
        }
    }
    if near {
        w.calm = 0.0;
        return;
    }
    w.calm = w.calm + dt;
    if w.calm >= CALM_SECONDS {
        set_wanted(w.wanted - 1);
        w.calm = 0.0;
        if w.wanted == 0 {
            show_message("You lost the police. Wanted level cleared.", 2.0);
        } else {
            show_message("The heat is dropping. Wanted level " + str(w.wanted) + ".", 1.6);
        }
    }
}

impl step_helis(dt: float) {
    w = world;
    want = w.wanted - 2 if w.wanted >= 3 else 0;
    while len(w.helis) > want {
        w.helis.pop();
    }
    if w.heli_cool > 0.0 {
        w.heli_cool = w.heli_cool - dt;
    }
    if len(w.helis) < want and w.heli_cool <= 0.0 {
        a = w.people_rng.next() * 6.2831853;
        sx = min(WIDTH, max(0.0, w.car_x + Math.cos(a) * 620.0));
        sy = min(HEIGHT, max(0.0, w.car_y + Math.sin(a) * 620.0));
        w.helis.append(Heli(x=sx, y=sy, alt=190.0, angle=a + 3.1415926, orbit=len(w.helis) * 2.1));
        w.heli_cool = 1.2;
    }
    for h in w.helis {
        h.orbit = h.orbit + dt * 0.9;
        gx = w.car_x + Math.cos(h.orbit) * 22.0;
        gy = w.car_y + Math.sin(h.orbit) * 22.0;
        dx = gx - h.x;
        dy = gy - h.y;
        d = Math.sqrt(dx * dx + dy * dy);
        spd = HELI_SPEED if d > 120.0 else max(40.0, HELI_SPEED * d / 120.0);
        budget = spd * dt;
        if d > 2.0 {
            want_a = Math.atan2(dy, dx);
            hd = Math.atan2(Math.sin(want_a - h.angle), Math.cos(want_a - h.angle));
            h.angle = h.angle + hd * (1.0 - Math.exp(-3.0 * dt));
        }
        if d <= budget {
            h.x = gx;
            h.y = gy;
        } elif d > 0.001 {
            h.x = h.x + dx / d * budget;
            h.y = h.y + dy / d * budget;
        }
        h.alt = h.alt + (HELI_ALT - h.alt) * (1.0 - Math.exp(-1.5 * dt));
    }
}

impl nearest_store -> Store | None {
    w = world;
    best: Store | None = None;
    best_d = STORE_DIST * STORE_DIST;
    for s in w.stores {
        dx = s.x - w.car_x;
        dy = s.y - w.car_y;
        d = dx * dx + dy * dy;
        if d <= best_d {
            best = s;
            best_d = d;
        }
    }
    return best;
}

impl steal_weapon(s: Store) {
    w = world;
    w.weapon = WEAPONS[w.weapons_taken % len(WEAPONS)];
    w.weapons_taken = w.weapons_taken + 1;
    raise_wanted(2);
    for p in w.people {
        dx = p.x - s.x;
        dy = p.y - s.y;
        if dx * dx + dy * dy < 200.0 * 200.0 {
            p.panic = 4.0;
        }
    }
    show_message("Stole a " + w.weapon + "! Wanted level " + str(w.wanted) + ".", 2.0);
}

impl arrest_player {
    w = world;
    if not w.started or w.over {
        return;
    }
    w.arrests = w.arrests + 1;
    w.lives = w.lives - 1;
    set_wanted(0);
    w.helis = [];
    w.weapon = "";
    w.grace_until = w.elapsed + 3.0;
    reset_cops();
    w.chasing = False;
    if w.lives <= 0 {
        w.lives = 0;
        end_round();
        return;
    }
    mine = player_car();
    if mine is not None {
        mine.driver = 0;
        mine.speed = 0.0;
    }
    home = w.cars[0];
    st = w.station;
    home.x = st.x;
    home.y = st.y - st.side * 9.0;
    home.angle = 0.0;
    home.speed = 0.0;
    home.driver = 1;
    home.traffic = False;
    w.on_foot = False;
    w.car_id = 0;
    w.car_x = home.x;
    w.car_y = home.y;
    w.angle = 0.0;
    w.speed = 0.0;
    w.steer = 0.0;
    w.touching = False;
    w.car_dist_tile = -1;
    sync_player_car();
    update_camera(0.0, True);
    show_message("Busted! Released at the police station. " + str(w.lives) + " lives left.", 2.5);
}

impl police_catch {
    if world.wanted > 0 {
        arrest_player();
    } else {
        catch_player();
    }
}

impl draw_walker(x: float, y: float, angle: float, phase: float, shirt: list[float], trousers: list[float]) {
    th = -angle;
    swing = Math.sin(phase) * 1.8;
    skin = [0.86, 0.68, 0.52];
    draw_part(cube_mesh, x, y, th, swing, 2.6, -1.2, 1.7, 5.2, 1.7, trousers, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -swing, 2.6, 1.2, 1.7, 5.2, 1.7, trousers, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, 0.0, 7.7, 0.0, 2.6, 5.2, 4.4, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -swing * 0.6, 7.5, -2.8, 1.3, 4.2, 1.2, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, swing * 0.6, 7.5, 2.8, 1.3, 4.2, 1.2, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, 0.0, 11.6, 0.0, 2.6, 2.6, 2.6, skin, 0.0, 1.0);
}

impl draw_heli(h: Heli, blink: bool) {
    th = -h.angle;
    a = h.alt;
    body = [0.13, 0.2, 0.38];
    white = [0.92, 0.93, 0.95];
    dark = [0.1, 0.1, 0.12];
    draw_part(cube_mesh, h.x, h.y, th, 0.0, a, 0.0, 20.0, 9.0, 10.0, body, 0.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, th, 0.0, a - 1.5, 0.0, 20.4, 2.0, 10.4, white, 0.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, th, 8.0, a + 0.5, 0.0, 6.0, 6.0, 8.6, [0.62, 0.8, 0.95], 0.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, th, -17.0, a + 1.5, 0.0, 18.0, 3.0, 3.0, body, 0.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, th, -25.5, a + 5.0, 0.0, 3.5, 7.0, 1.2, body, 0.0, 1.0);
    for side in [-5.5, 5.5] {
        draw_part(cube_mesh, h.x, h.y, th, 0.0, a - 6.5, side, 22.0, 1.0, 1.0, dark, 0.0, 1.0);
    }
    draw_part(cube_mesh, h.x, h.y, th, 0.0, a + 5.5, 0.0, 2.0, 2.0, 2.0, dark, 0.0, 1.0);
    spin = th + world.flash * 26.0;
    draw_part(cube_mesh, h.x, h.y, spin, 0.0, a + 6.8, 0.0, 46.0, 0.5, 2.4, dark, 0.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, spin, 0.0, a + 6.8, 0.0, 2.4, 0.5, 46.0, dark, 0.0, 1.0);
    red = [1.0, 0.23, 0.23] if blink else [0.45, 0.12, 0.12];
    blue = [0.23, 0.48, 1.0] if not blink else [0.12, 0.18, 0.4];
    draw_part(cube_mesh, h.x, h.y, th, 2.0, a - 4.8, 0.0, 2.0, 1.4, 2.0, red, 3.0, 1.0);
    draw_part(cube_mesh, h.x, h.y, th, -4.0, a + 4.8, 0.0, 2.0, 1.4, 2.0, blue, 3.0, 1.0);
}

impl draw_store(s: Store, blink: bool) {
    police = s.kind == "police";
    wall = [0.2, 0.32, 0.62] if police else [0.55, 0.16, 0.14];
    trim = [0.92, 0.93, 0.95] if police else [0.98, 0.78, 0.2];
    cz = s.fy + s.side * 1.0;
    draw_part(cube_mesh, s.fx, cz, 0.0, 0.0, 11.0, 0.0, 28.0, 22.0, 5.0, wall, 0.0, 1.0);
    draw_part(cube_mesh, s.fx, cz, 0.0, 0.0, 16.0, -s.side * 3.5, 30.0, 1.4, 4.0, trim, 0.0, 1.0);
    draw_part(cube_mesh, s.fx, cz, 0.0, 0.0, 6.0, -s.side * 2.6, 8.0, 12.0, 0.6, [0.12, 0.1, 0.1], 0.0, 1.0);
    draw_part(cube_mesh, s.fx, cz, 0.0, 0.0, 26.0, -s.side * 1.6, 22.0, 6.0, 2.0, trim, 3.0, 1.0);
    if police {
        lamp = [0.23, 0.48, 1.0] if blink else [0.12, 0.18, 0.4];
        draw_part(cube_mesh, s.fx, cz, 0.0, 0.0, 31.0, -s.side * 1.6, 4.0, 4.0, 4.0, lamp, 3.0, 1.0);
    } else {
        draw_part(cube_mesh, s.fx, cz, 0.0, -4.0, 26.0, -s.side * 2.8, 9.0, 2.0, 0.6, [0.1, 0.1, 0.1], 0.0, 1.0);
        draw_part(cube_mesh, s.fx, cz, 0.0, -1.0, 24.0, -s.side * 2.8, 2.0, 3.0, 0.6, [0.1, 0.1, 0.1], 0.0, 1.0);
    }
    ring_col = [0.3, 0.55, 1.0] if police else [1.0, 0.35, 0.2];
    draw_part(ring_mesh, s.x, s.y, 0.0, 0.0, 0.3, 0.0, 9.0, 1.0, 9.0, ring_col, 3.0, 1.0);
}

impl paint_wanted(hc: any) {
    w = world;
    hc.clearRect(0, 30, VIEW_W, 30);
    hc.fillStyle = "rgba(10,12,20,0.55)";
    hc.fillRect(0, 30, 300, 28);
    hc.font = "bold 14px sans-serif";
    hc.textBaseline = "middle";
    hc.textAlign = "left";
    hc.fillStyle = "#ff5c5c" if w.wanted > 0 else "#cfd3dc";
    hc.fillText("Wanted", 10, 44);
    for i in range(MAX_WANTED) {
        cx = 82 + i * 22;
        cy = 44;
        hc.beginPath();
        for j in range(10) {
            rad = 9.0 if j % 2 == 0 else 3.8;
            ang = -1.5707963 + j * 0.6283185;
            px = cx + Math.cos(ang) * rad;
            py = cy + Math.sin(ang) * rad;
            if j == 0 {
                hc.moveTo(px, py);
            } else {
                hc.lineTo(px, py);
            }
        }
        hc.closePath();
        hc.fillStyle = "#ffd60a" if i < w.wanted else "rgba(255,255,255,0.18)";
        hc.fill();
    }
    hc.fillStyle = "#ffffff";
    hc.fillText(w.weapon if w.weapon != "" else "unarmed", 200, 44);
}
