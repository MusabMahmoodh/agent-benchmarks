glob WEAPONS: list[str] = ["pistol", "shotgun", "rifle"],
     SHIRTS: list[list[float]] = [
        [0.85, 0.3, 0.3], [0.3, 0.6, 0.9], [0.95, 0.85, 0.3], [0.4, 0.8, 0.45],
        [0.8, 0.45, 0.85], [0.95, 0.6, 0.25], [0.9, 0.9, 0.92], [0.25, 0.3, 0.35]
    ],
     PANTS: list[list[float]] = [
        [0.18, 0.2, 0.32], [0.3, 0.22, 0.15], [0.12, 0.12, 0.14], [0.45, 0.45, 0.5]
    ];

impl Game.place_sites {
    rng = Rng(s=(self.norm * 41 + 19) % 2147483647 + 1);
    rng.next();
    cand: list[Site] = [];
    for r in range(1, ROWS - 1) {
        for c in range(1, COLS - 1) {
            if self.cell(c, r) != 1 {
                continue;
            }
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                bc = c + dc;
                br = r + dr;
                if self.cell(bc, br) == 0 and not near_water(self, bc, br) {
                    ang = 0.0;
                    if not (self.is_road(c - 1, r) and self.is_road(c + 1, r)) {
                        ang = PI / 2.0;
                    }
                    cand.append(Site(kind="", x=center(c), y=center(r), bc=bc, br=br, ang=ang));
                    break;
                }
            }
        }
    }
    chosen: list[Site] = [];
    kinds = ["weapons", "station", "weapons", "station"];
    for kind in kinds {
        best: Site | None = None;
        best_d = -1.0;
        for tries in range(80) {
            s = cand[rng.upto(len(cand))];
            near = dist(s.x, s.y, self.start_x, self.start_y) * 1.6;
            for o in chosen {
                d = dist(s.x, s.y, o.x, o.y);
                if d < near {
                    near = d;
                }
                if o.bc == s.bc and o.br == s.br {
                    near = 0.0;
                }
            }
            if near > best_d {
                best_d = near;
                best = s;
            }
            if near >= 640.0 {
                break;
            }
        }
        if best is not None {
            chosen.append(Site(kind=kind, x=best.x, y=best.y, bc=best.bc, br=best.br, ang=best.ang));
        }
    }
    self.stores = [s for s in chosen if s.kind == "weapons"];
    self.stations = [s for s in chosen if s.kind == "station"];
}

impl Game.site_at(c: int, r: int) -> Site | None {
    for s in self.stores + self.stations {
        if s.bc == c and s.br == r {
            return s;
        }
    }
    return None;
}

impl Game.spawn_people {
    rng = Rng(s=(self.norm * 23 + 29) % 2147483647 + 1);
    rng.next();
    spots = self.road_spots();
    out: list[Person] = [];
    taken: list[Spot] = [];
    for i in range(PEOPLE) {
        best = spots[rng.upto(len(spots))];
        for tries in range(40) {
            s = spots[rng.upto(len(spots))];
            ok = dist(s.x, s.y, self.start_x, self.start_y) >= 90.0;
            for t in taken {
                if dist(s.x, s.y, t.x, t.y) < 120.0 {
                    ok = False;
                }
            }
            best = s;
            if ok {
                break;
            }
        }
        taken.append(best);
        side = 9.0 if rng.next() < 0.5 else -9.0;
        p = Person(
            x=best.x,
            y=best.y,
            px0=best.x,
            py0=best.y,
            tx=best.x,
            ty=best.y,
            side=side,
            phase=rng.next() * 6.0,
            speed=PERSON_SPEED + rng.next() * 16.0,
            shirt=SHIRTS[i % len(SHIRTS)],
            pants=PANTS[rng.upto(len(PANTS))],
        );
        out.append(p);
    }
    self.people = out;
    self.people_rng = Rng(s=(self.norm * 37 + 3) % 2147483647 + 1);
    for p in self.people {
        self.person_dir(p);
        p.ang = Math.atan2(p.dr, p.dc);
        p.x = p.px0 - Math.sin(p.ang) * p.side;
        p.y = p.py0 + Math.cos(p.ang) * p.side;
    }
}

impl Game.person_dir(p: Person) -> bool {
    c = tile_of(p.px0);
    r = tile_of(p.py0);
    opts: list[list[int]] = [];
    straight = False;
    for d in [[1, 0], [-1, 0], [0, 1], [0, -1]] {
        if d[0] == 0 - p.dc and d[1] == 0 - p.dr and (p.dc != 0 or p.dr != 0) {
            continue;
        }
        if self.is_road(c + d[0], r + d[1]) {
            opts.append(d);
            if d[0] == p.dc and d[1] == p.dr {
                straight = True;
            }
        }
    }
    pick: list[int] = [0, 0];
    if len(opts) == 0 {
        if self.is_road(c - p.dc, r - p.dr) and (p.dc != 0 or p.dr != 0) {
            pick = [0 - p.dc, 0 - p.dr];
        } else {
            return False;
        }
    } elif straight and self.people_rng.next() < 0.75 {
        pick = [p.dc, p.dr];
    } else {
        pick = opts[self.people_rng.upto(len(opts))];
    }
    p.dc = pick[0];
    p.dr = pick[1];
    p.tx = center(c + pick[0]);
    p.ty = center(r + pick[1]);
    return True;
}

impl Game.step_people(dt: float) {
    k = 1.0 - Math.exp(0.0 - 6.0 * dt);
    for p in self.people {
        budget = p.speed * dt;
        guard = 0;
        while budget > 0.0 and guard < 3 {
            guard = guard + 1;
            d = dist(p.px0, p.py0, p.tx, p.ty);
            if d < 0.5 {
                p.px0 = p.tx;
                p.py0 = p.ty;
                if not self.person_dir(p) {
                    break;
                }
                d = dist(p.px0, p.py0, p.tx, p.ty);
            }
            if d <= budget {
                p.px0 = p.tx;
                p.py0 = p.ty;
                budget = budget - d;
            } else {
                p.px0 = p.px0 + (p.tx - p.px0) / d * budget;
                p.py0 = p.py0 + (p.ty - p.py0) / d * budget;
                budget = 0.0;
            }
        }
        wa = Math.atan2(p.dr, p.dc);
        da = wa - p.ang;
        while da > PI {
            da = da - 2.0 * PI;
        }
        while da < 0.0 - PI {
            da = da + 2.0 * PI;
        }
        p.ang = p.ang + da * k;
        p.phase = p.phase + p.speed * dt * 0.28;
        p.x = p.px0 - Math.sin(p.ang) * p.side;
        p.y = p.py0 + Math.cos(p.ang) * p.side;
    }
}

impl Game.raise_wanted(n: int) {
    if self.wanted < n {
        self.set_wanted(n);
        self.flash = 1.2;
        self.flash_text = "WANTED!";
    }
}

impl Game.set_wanted(n: int) {
    v = int(n);
    if v < 0 {
        v = 0;
    }
    if v > MAX_WANTED {
        v = MAX_WANTED;
    }
    self.wanted = v;
    self.sync_helis();
    self.hud_sig = "";
}

impl Game.sync_helis {
    want = self.wanted - 2;
    if want < 0 {
        want = 0;
    }
    while len(self.helis) > want {
        self.helis.pop();
    }
    while len(self.helis) < want {
        a = self.heli_rng.next() * 2.0 * PI;
        far = 760.0;
        h = Heli(
            x=self.x + Math.cos(a) * far,
            y=self.y + Math.sin(a) * far,
            ang=a + PI,
            slot=len(self.helis) * 2.0 * PI / 3.0,
        );
        self.helis.append(h);
    }
}

impl Game.step_helis(dt: float) {
    self.sync_helis();
    k = 1.0 - Math.exp(0.0 - 2.5 * dt);
    tk = 1.0 - Math.exp(0.0 - 3.0 * dt);
    for h in self.helis {
        a = h.slot + self.t * 0.5;
        gx = self.x + Math.cos(self.cam_yaw) * 170.0 + Math.cos(a) * 70.0;
        gy = self.y + Math.sin(self.cam_yaw) * 170.0 + Math.sin(a) * 70.0;
        d = dist(h.x, h.y, gx, gy);
        wvx = 0.0;
        wvy = 0.0;
        if d > 0.01 {
            sp = min(HELI_SPEED, d * 2.2);
            wvx = (gx - h.x) / d * sp;
            wvy = (gy - h.y) / d * sp;
        }
        h.vx = h.vx + (wvx - h.vx) * k;
        h.vy = h.vy + (wvy - h.vy) * k;
        h.x = h.x + h.vx * dt;
        h.y = h.y + h.vy * dt;
        want = h.ang;
        if h.vx * h.vx + h.vy * h.vy > 900.0 {
            want = Math.atan2(h.vy, h.vx);
        } elif dist(h.x, h.y, self.x, self.y) > 1.0 {
            want = Math.atan2(self.y - h.y, self.x - h.x);
        }
        da = want - h.ang;
        while da > PI {
            da = da - 2.0 * PI;
        }
        while da < 0.0 - PI {
            da = da + 2.0 * PI;
        }
        h.ang = h.ang + da * tk;
        h.rotor = h.rotor + dt * 38.0;
    }
}

impl Game.arrest {
    if not self.running {
        return;
    }
    self.lives = self.lives - 1;
    self.arrests = self.arrests + 1;
    self.weapon = "";
    for cop in self.cops {
        cop.x = cop.hx;
        cop.y = cop.hy;
        cop.tx = cop.hx;
        cop.ty = cop.hy;
    }
    self.grace = GRACE;
    self.chasing = False;
    self.set_wanted(0);
    cur_car = self.player_car();
    if cur_car is not None and cur_car.id != 1 {
        cur_car.x = self.x;
        cur_car.y = self.y;
        cur_car.ang = self.angle;
        cur_car.speed = 0.0;
        cur_car.occupied = False;
        cur_car.driving = False;
    }
    st: Site | None = None;
    best_d = 1000000000000.0;
    for s in self.stations {
        d = dist(s.x, s.y, self.x, self.y);
        if d < best_d {
            best_d = d;
            st = s;
        }
    }
    sx = self.start_x;
    sy = self.start_y;
    sa = 0.0;
    if st is not None {
        sx = st.x;
        sy = st.y;
        sa = st.ang;
    }
    for car in self.cars {
        if car.id == 1 {
            car.x = sx;
            car.y = sy;
            car.ang = sa;
            car.speed = 0.0;
            car.occupied = True;
            car.driving = False;
        }
    }
    self.car_id = 1;
    self.on_foot = False;
    self.x = sx;
    self.y = sy;
    self.angle = sa;
    self.frame_angle = sa;
    self.speed = 0.0;
    self.touching = False;
    self.cam_x = sx;
    self.cam_y = sy;
    self.cam_yaw = sa;
    self.flash = 1.8;
    self.flash_text = "BUSTED!  -1 life";
    self.hud_sig = "";
    if self.lives <= 0 {
        self.lives = 0;
        self.end_round();
    }
}

impl Game.near_store -> Site | None {
    if not self.on_foot {
        return None;
    }
    for s in self.stores {
        if s.kind == "weapons" and dist(s.x, s.y, self.x, self.y) <= STORE_R {
            return s;
        }
    }
    return None;
}

impl Game.steal_weapon(st: Site) {
    i = self.steals;
    if i >= len(WEAPONS) {
        i = len(WEAPONS) - 1;
    }
    self.weapon = WEAPONS[i];
    self.steals = self.steals + 1;
    self.raise_wanted(2);
    self.flash = 1.4;
    self.flash_text = f"STOLE A {self.weapon.upper()}";
    self.hud_sig = "";
}

impl Game.draw_walker(px: float, py: float, ang: float, phase: float, moving: bool, shirt: list[float], pants: list[float]) {
    sc = self.scene;
    if sc is None {
        return;
    }
    c = Math.cos(ang);
    s = Math.sin(ang);
    swing = Math.sin(phase) * 2.2 if moving else 0.0;
    skin = [0.93, 0.76, 0.6];
    parts: list[list[any]] = [
        [swing, 3.5, 1.6, 2.4, 7.0, 2.2, pants],
        [0.0 - swing, 3.5, -1.6, 2.4, 7.0, 2.2, pants],
        [0.0, 10.5, 0.0, 3.6, 7.0, 6.0, shirt],
        [0.0, 15.8, 0.0, 3.6, 3.6, 3.6, skin],
        [0.0, 17.6, 0.0, 3.9, 1.2, 3.9, [0.2, 0.14, 0.1]],
        [0.0 - swing, 10.0, 3.6, 1.8, 6.0, 1.6, shirt],
        [swing, 10.0, -3.6, 1.8, 6.0, 1.6, shirt]
    ];
    for p in parts {
        lx: float = p[0];
        lz: float = p[2];
        sc.box(px + c * lx - s * lz, p[1], py + s * lx + c * lz, c, s, p[3], p[4], p[5], p[6], 0.0);
    }
}

impl Game.draw_heli(h: Heli) {
    sc = self.scene;
    if sc is None {
        return;
    }
    c = Math.cos(h.ang);
    s = Math.sin(h.ang);
    y0 = HELI_ALT + Math.sin(self.t * 2.0 + h.slot) * 2.0;
    body = [0.12, 0.16, 0.4];
    white = [0.92, 0.92, 0.95];
    dark = [0.1, 0.1, 0.12];
    on = int(performance.now() / 150.0) % 2 == 0;
    parts: list[list[any]] = [
        [0.0, 0.0, 0.0, 22.0, 10.0, 11.0, body, 0.0],
        [8.0, 1.0, 0.0, 7.0, 7.0, 10.0, [0.35, 0.55, 0.75], 0.25],
        [-18.0, 2.0, 0.0, 20.0, 3.0, 3.0, white, 0.0],
        [-28.0, 5.0, 0.0, 4.0, 8.0, 1.2, body, 0.0],
        [0.0, -7.0, 5.0, 22.0, 1.2, 1.2, dark, 0.0],
        [0.0, -7.0, -5.0, 22.0, 1.2, 1.2, dark, 0.0],
        [0.0, 6.5, 0.0, 3.0, 3.0, 3.0, dark, 0.0],
        [0.0, -5.6, 0.0, 2.0, 1.4, 2.0, [1.0, 0.2, 0.15] if on else [0.2, 0.4, 1.0], 1.0]
    ];
    for p in parts {
        lx: float = p[0];
        lz: float = p[2];
        sc.box(h.x + c * lx - s * lz, y0 + p[1], h.y + s * lx + c * lz, c, s, p[3], p[4], p[5], p[6], p[7]);
    }
    for i in range(2) {
        ra = h.rotor + i * PI / 2.0;
        sc.box(h.x, y0 + 8.4, h.y, Math.cos(ra), Math.sin(ra), 46.0, 0.6, 2.4, dark, 0.0);
    }
    ra = h.rotor * 1.7;
    tx = h.x - c * 28.0 - s * 1.4;
    ty = h.y - s * 28.0 + c * 1.4;
    sc.box(tx, y0 + 5.0, ty, Math.cos(ra), Math.sin(ra), 1.0, 12.0, 1.0, dark, 0.0);
    sc.add(sc.t_cyl, model(h.x, 0.3, h.y, 1.0, 0.0, 16.0, 0.1, 16.0), [0.12, 0.13, 0.15], 1.0, sc.batch);
}

impl Game.draw_sites(cam: list[float]) {
    sc = self.scene;
    if sc is None {
        return;
    }
    now = performance.now() / 1000.0;
    for st in self.stores + self.stations {
        x0 = st.bc * TILE;
        z0 = st.br * TILE;
        cx = x0 + TILE / 2.0;
        cz = z0 + TILE / 2.0;
        dx = cx - cam[0];
        dz = cz - cam[2];
        if dx * dx + dz * dz > 1600.0 * 1600.0 {
            continue;
        }
        fx = (st.x - cx) / TILE;
        fz = (st.y - cz) / TILE;
        if st.kind == "weapons" {
            sc.box(cx, 11.0, cz, 1.0, 0.0, 26.0, 22.0, 26.0, [0.42, 0.2, 0.16], 0.0);
            sc.box(cx, 22.6, cz, 1.0, 0.0, 28.0, 1.6, 28.0, [0.2, 0.1, 0.08], 0.0);
            sc.box(cx + fx * 13.4, 18.0, cz + fz * 13.4, 1.0, 0.0, 2.0 + abs(fz) * 22.0, 6.0, 2.0 + abs(fx) * 22.0, [1.0, 0.55, 0.1], 0.9);
            sc.box(cx + fx * 13.4, 6.0, cz + fz * 13.4, 1.0, 0.0, 1.5 + abs(fz) * 8.0, 11.0, 1.5 + abs(fx) * 8.0, [0.1, 0.08, 0.06], 0.0);
            sc.box(cx, 30.0, cz, Math.cos(now), Math.sin(now), 12.0, 3.0, 3.0, [1.0, 0.5, 0.1], 0.8);
            sc.box(cx, 28.0, cz, Math.cos(now), Math.sin(now), 3.0, 4.0, 3.0, [1.0, 0.5, 0.1], 0.8);
            pulse = 0.5 + 0.5 * Math.sin(now * 5.0);
            sc.add(sc.t_ring, model(st.x, 0.0, st.y, 1.0, 0.0, 14.0, 2.0, 14.0), [1.0, 0.55, 0.1], 0.3 + 0.4 * pulse, sc.batch);
        } else {
            sc.box(cx, 15.0, cz, 1.0, 0.0, 28.0, 30.0, 28.0, [0.85, 0.87, 0.92], 0.0);
            sc.box(cx, 24.0, cz, 1.0, 0.0, 28.6, 5.0, 28.6, [0.15, 0.25, 0.65], 0.0);
            on = int(performance.now() / 300.0) % 2 == 0;
            sc.box(cx - 4.0, 32.0, cz, 1.0, 0.0, 6.0, 3.0, 4.0, [1.0, 0.15, 0.12] if on else [0.4, 0.1, 0.1], 1.0 if on else 0.0);
            sc.box(cx + 4.0, 32.0, cz, 1.0, 0.0, 6.0, 3.0, 4.0, [0.2, 0.4, 1.0] if not on else [0.1, 0.15, 0.45], 0.0 if on else 1.0);
            sc.box(cx + fx * 14.2, 7.0, cz + fz * 14.2, 1.0, 0.0, 1.5 + abs(fz) * 10.0, 14.0, 1.5 + abs(fx) * 10.0, [0.2, 0.3, 0.45], 0.2);
        }
    }
}

impl Game.draw_wanted {
    g = self.ctx;
    g.fillStyle = "rgba(10,12,18,0.72)";
    g.fillRect(744, 40, 212, 52);
    g.textBaseline = "middle";
    g.textAlign = "left";
    g.font = "bold 13px sans-serif";
    g.fillStyle = "#ff6b5a" if self.wanted > 0 else "#9aa3b5";
    g.fillText("WANTED", 754, 56);
    for i in range(MAX_WANTED) {
        cx = 832 + i * 24;
        cy = 56;
        g.beginPath();
        for j in range(10) {
            rad = 9.0 if j % 2 == 0 else 4.0;
            a = j * PI / 5.0 - PI / 2.0;
            px = cx + Math.cos(a) * rad;
            py = cy + Math.sin(a) * rad;
            if j == 0 {
                g.moveTo(px, py);
            } else {
                g.lineTo(px, py);
            }
        }
        g.closePath();
        g.fillStyle = "#ffd34d" if i < self.wanted else "#3a3f4b";
        g.fill();
    }
    g.fillStyle = "#f4f4f4";
    g.fillText("WEAPON  " + (self.weapon.upper() if self.weapon != "" else "none"), 754, 80);
    g.textAlign = "right";
    g.fillStyle = "#9aa3b5";
    g.fillText(f"ARRESTS {self.arrests}", 948, 80);
    g.textAlign = "left";
}
