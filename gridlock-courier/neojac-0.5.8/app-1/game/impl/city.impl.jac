impl occ_box(x0: float, z0: float, x1: float, z1: float, top: float) {
    i0 = max(0, int(Math.ceil(x0 / SHADOW_CELL - 0.5)));
    i1 = min(tw - 1, int(Math.floor(x1 / SHADOW_CELL - 0.5)));
    j0 = max(0, int(Math.ceil(z0 / SHADOW_CELL - 0.5)));
    j1 = min(th - 1, int(Math.floor(z1 / SHADOW_CELL - 0.5)));
    for j in range(j0, j1 + 1) {
        k = j * tw;
        for i in range(i0, i1 + 1) {
            if tops[k + i] < top {
                tops[k + i] = top;
            }
        }
    }
}

impl occ_disc(cx: float, cz: float, r: float, top: float) {
    i0 = max(0, int(Math.ceil((cx - r) / SHADOW_CELL - 0.5)));
    i1 = min(tw - 1, int(Math.floor((cx + r) / SHADOW_CELL - 0.5)));
    j0 = max(0, int(Math.ceil((cz - r) / SHADOW_CELL - 0.5)));
    j1 = min(th - 1, int(Math.floor((cz + r) / SHADOW_CELL - 0.5)));
    for j in range(j0, j1 + 1) {
        dz = (float(j) + 0.5) * SHADOW_CELL - cz;
        for i in range(i0, i1 + 1) {
            dx = (float(i) + 0.5) * SHADOW_CELL - cx;
            if dx * dx + dz * dz <= r * r and tops[j * tw + i] < top {
                tops[j * tw + i] = top;
            }
        }
    }
}

impl sweep_shadow -> any {
    k = SUN[2] / SUN[0];
    lh = Math.sqrt(SUN[0] * SUN[0] + SUN[2] * SUN[2]);
    drop = SHADOW_CELL * Math.sqrt(1.0 + k * k) * SUN[1] / lh;
    out = new(js_global("Uint8Array"), tw * th);
    field = new(js_global("Float32Array"), tw * th);
    prev = new(js_global("Float32Array"), th + 1);
    cur = new(js_global("Float32Array"), th + 1);
    prev.fill(-100.0);
    cur.fill(-100.0);
    for step in range(tw) {
        i = tw - 1 - step;
        for j in range(th) {
            hgt: float = (1.0 - k) * float(prev[j]) + k * float(prev[j + 1]) - drop;
            t: float = float(tops[j * tw + i]);
            if t > hgt {
                hgt = t;
            }
            cur[j] = hgt;
            field[j * tw + i] = hgt;
            e = int((hgt + 8.0) * 1.4);
            out[j * tw + i] = 0 if e < 0 else (255 if e > 255 else e);
        }
        swap = prev;
        prev = cur;
        cur = swap;
    }
    for i in range(tw) {
        out[i] = 0;
        out[(th - 1) * tw + i] = 0;
    }
    for j in range(th) {
        out[j * tw] = 0;
        out[j * tw + tw - 1] = 0;
    }
    return out;
}

impl new_parts -> list[list[float]] {
    out: list[list[float]] = [];
    for m in range(N_MAT) {
        out.append([]);
    }
    return out;
}

impl blockish(g: Game, col: int, row: int) -> bool {
    if col < 0 or row < 0 or col >= COLS or row >= ROWS {
        return False;
    }
    return g.tile_at(col, row) == T_BLOCK;
}

impl cornice(
    v: list[float], x0: float, z0: float, x1: float, z1: float, y: float, h: float, c: list[float]
) {
    top = [c[0] * 0.8, c[1] * 0.8, c[2] * 0.8];
    add_box(v, x0 - 0.5, y - h, z0 - 0.5, x1 + 0.5, y - 0.06, z1 + 0.5, c, top, 0.0);
}

impl tree(b: list[list[float]], x: float, z: float, y: float, k: int) {
    v = b[M_FLAT];
    s = 0.8 + float((k // 3) % 5) * 0.11;
    bark = [0.36, 0.26, 0.18];
    if k % 3 == 2 {
        dark = [0.10, 0.27, 0.16];
        mid = [0.17, 0.40, 0.22];
        column(v, x, z, 0.6 * s, y, y + 4.5 * s, bark, 2.0);
        prism(v, x, z, 5.6 * s, 0.0, y + 3.5 * s, y + 13.0 * s, 6, dark, dark, 2.0);
        prism(v, x, z, 4.0 * s, 0.0, y + 9.0 * s, y + 19.0 * s, 6, mid, mid, 2.0);
        occ_disc(x, z, 3.6 * s, y + 13.0 * s);
        return;
    }
    tone = float((k // 15) % 4) * 0.035;
    lo = [0.13 + tone, 0.30 + tone, 0.11];
    hi = [0.36 + tone * 2.0, 0.62 + tone, 0.22];
    column(v, x, z, 0.8 * s, y, y + 9.0 * s, bark, 2.0);
    blob(v, x, y + 13.5 * s, z, 6.8 * s, 6.4 * s, lo, hi, 6, 2.0);
    occ_disc(x, z, 6.0 * s, y + 16.0 * s);
}

impl lamp(v: list[float], x: float, z: float, y: float, dx: float, dz: float) {
    pole = [0.24, 0.26, 0.29];
    column(v, x, z, 0.4, y, y + 22.0, pole, 0.0);
    ax = x + dx * 7.0;
    az = z + dz * 7.0;
    add_box(
        v,
        min(x, ax) - 0.3,
        y + 21.4,
        min(z, az) - 0.3,
        max(x, ax) + 0.3,
        y + 22.0,
        max(z, az) + 0.3,
        pole,
        pole,
        0.0,
    );
    hx = 1.6 if dx != 0.0 else 0.9;
    hz = 1.6 if dz != 0.0 else 0.9;
    column(v, ax, az, 0.9, y + 20.6, y + 21.4, [1.5, 1.45, 1.2], 0.0);
}

impl hroad(col: int, row: int) -> bool {
    return row in cgrid_rows or row - 1 in cgrid_rows;
}

impl vroad(col: int, row: int) -> bool {
    return col in cgrid_cols or col - 1 in cgrid_cols;
}

impl signal(v: list[float], x: float, z: float, y: float, dx: float, dz: float) {
    pole = [0.20, 0.21, 0.23];
    box = [0.12, 0.12, 0.13];
    column(v, x, z, 0.45, y, y + 12.0, pole, 0.0);
    add_box(v, x - 1.1, y + 12.0, z - 1.1, x + 1.1, y + 17.6, z + 1.1, box, box, 0.0);
    zero = [0.0, 0.0, 0.0, 0.0];
    lit_x = [[1.9, 0.18, 0.12], [0.35, 0.26, 0.05], [0.05, 0.28, 0.10]];
    lit_z = [[0.38, 0.06, 0.05], [0.35, 0.26, 0.05], [0.15, 1.7, 0.45]];
    for i in range(3) {
        y0 = y + 16.0 - float(i) * 1.7;
        vquad(v, x - dx * 1.14, z, -dx, 0.0, 0.6, y0, y0 + 1.2, lit_x[i], zero, 0.0);
        vquad(v, x, z - dz * 1.14, 0.0, -dz, 0.6, y0, y0 + 1.2, lit_z[i], zero, 0.0);
    }
    green = [0.10, 0.36, 0.20];
    add_box(v, x - 3.0, y + 10.2, z - 0.15, x + 3.0, y + 11.2, z + 0.15, green, green, 0.0);
}

impl bench(v: list[float], x: float, z: float, y: float, along_x: bool) {
    wood = [0.50, 0.34, 0.20];
    lx = 3.6 if along_x else 1.0;
    lz = 1.0 if along_x else 3.6;
    add_box(v, x - lx, y, z - lz, x + lx, y + 2.3, z + lz, [0.2, 0.2, 0.21], wood, 0.0);
    if along_x {
        add_box(v, x - lx, y + 2.3, z + lz - 0.3, x + lx, y + 4.6, z + lz, wood, wood, 0.0);
    } else {
        add_box(v, x + lx - 0.3, y + 2.3, z - lz, x + lx, y + 4.6, z + lz, wood, wood, 0.0);
    }
}

impl sign_board(
    b: list[list[float]],
    x: float,
    y: float,
    z: float,
    nx: float,
    nz: float,
    w: float,
    h: float,
    k: int,
) {
    u0 = float(k % 2) * 0.5;
    v0 = float(k // 2) / 8.0;
    vquad(
        b[M_SIGN],
        x + nx * 0.3,
        z + nz * 0.3,
        nx,
        nz,
        w / 2.0,
        y,
        y + h,
        [1.15, 1.15, 1.15],
        [u0 + 0.004, v0 + 0.004, u0 + 0.496, v0 + 0.121],
        1.0,
    );
}

impl awning(
    v: list[float], x: float, z: float, nx: float, nz: float, w: float, y: float, c: list[float]
) {
    ex = -nz * w / 2.0;
    ez = nx * w / 2.0;
    ox = nx * 3.0;
    oz = nz * 3.0;
    a = [x - ex, y, z - ez];
    bb = [x + ex, y, z + ez];
    cc = [x + ex + ox, y - 1.5, z + ez + oz];
    d = [x - ex + ox, y - 1.5, z - ez + oz];
    dark = [c[0] * 0.7, c[1] * 0.7, c[2] * 0.7];
    face_dir(v, [a, bb, cc, d], c, 2.0, UP);
    face_dir(
        v, [d, cc, [cc[0], cc[1] - 1.0, cc[2]], [d[0], d[1] - 1.0, d[2]]], dark, 2.0, [nx, 0.0, nz]
    );
    tri_dir(v, [a, d, [a[0], y - 1.5, a[2]]], dark, 2.0, [-ex, 0.0, -ez]);
    tri_dir(v, [bb, cc, [bb[0], y - 1.5, bb[2]]], dark, 2.0, [ex, 0.0, ez]);
}

impl roof_kit(
    b: list[list[float]], x0: float, z0: float, x1: float, z1: float, y: float, h: int, tall: bool
) {
    v = b[M_PROP];
    w = x1 - x0;
    d = z1 - z0;
    if w < 12.0 or d < 12.0 {
        return;
    }
    unit = [0.74, 0.75, 0.77];
    unit_top = [0.56, 0.58, 0.60];
    n = 1 + h % 2;
    for i in range(n) {
        ax = x0 + 2.5 + float((h // (7 + i * 5)) % 100) / 100.0 * (w - 9.0);
        az = z0 + 2.5 + float((h // (11 + i * 13)) % 100) / 100.0 * (d - 8.0);
        add_box(v, ax, y, az, ax + 4.2, y + 2.6, az + 3.2, unit, unit_top, 0.0);
    }
    if (h // 3) % 2 == 0 {
        hx = x0 + w * 0.5 - 3.0;
        hz = z0 + d * 0.5 - 2.5;
        add_box(
            b[M_FLAT],
            hx,
            y,
            hz,
            hx + 6.0,
            y + 5.4,
            hz + 5.0,
            [0.70, 0.68, 0.64],
            [0.45, 0.45, 0.47],
            0.0,
        );
        occ_box(hx, hz, hx + 6.0, hz + 5.0, y + 5.4);
    }
    if tall {
        mx = x0 + w * 0.3;
        mz = z0 + d * 0.3;
        top = y + 15.0 + float(h % 10);
        column(b[M_FLAT], mx, mz, 0.35, y, top, [0.55, 0.56, 0.58], 0.0);
        column(v, mx, mz, 0.8, top, top + 1.4, [1.9, 0.2, 0.15], 0.0);
    } elif (h // 7) % 4 == 0 and w > 16.0 and d > 16.0 {
        tx = x1 - 5.5;
        tz = z0 + 5.5;
        wood = [0.52, 0.37, 0.24];
        prism(b[M_FLAT], tx, tz, 2.9, 2.9, y + 1.5, y + 8.0, 6, wood, wood, 0.0);
        prism(
            b[M_FLAT],
            tx,
            tz,
            3.2,
            0.0,
            y + 8.0,
            y + 10.0,
            6,
            [0.33, 0.30, 0.28],
            [0.33, 0.30, 0.28],
            0.0,
        );
    }
}

impl building(
    b: list[list[float]],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    h: int,
    cf: float,
    faces: list[bool],
    big: bool,
) {
    flat = b[M_FLAT];
    w = x1 - x0;
    d = z1 - z0;
    s = h % 10;
    base = CURB;
    shop_top = base + 12.0;
    pastel = [
        [1.0, 0.95, 0.85],
        [0.88, 0.94, 1.0],
        [1.0, 0.86, 0.80],
        [0.90, 1.0, 0.90],
        [1.0, 1.0, 1.0],
        [0.98, 0.90, 0.70],
        [0.84, 0.86, 0.90],
    ];
    brick_tint = [[1.0, 1.0, 1.0], [0.84, 0.80, 0.80], [1.08, 0.98, 0.82], [0.72, 0.70, 0.74]];
    glass_tint = [
        [0.78, 0.92, 1.05],
        [0.80, 1.0, 0.94],
        [1.05, 0.95, 0.80],
        [1.0, 1.0, 1.0],
        [0.62, 0.68, 0.80],
    ];
    awn_col = [
        [0.70, 0.16, 0.14],
        [0.14, 0.38, 0.22],
        [0.13, 0.22, 0.48],
        [0.85, 0.62, 0.15],
        [0.45, 0.20, 0.42],
    ];
    cxm = (x0 + x1) / 2.0;
    czm = (z0 + z1) / 2.0;
    normals = [[0.0, -1.0], [0.0, 1.0], [-1.0, 0.0], [1.0, 0.0]];
    mids = [[cxm, z0], [cxm, z1], [x0, czm], [x1, czm]];
    spans = [w, w, d, d];
    tint = pastel[(h // 10) % 7];
    wall_m = M_STUCCO;
    if cf > 0.42 and s < 7 {
        tint = glass_tint[(h // 10) % 5];
        frame = [0.80, 0.82, 0.85];
        wall_ring(b[M_SHOP], x0, z0, x1, z1, base, shop_top, [0.92, 0.94, 0.97], 12.0, 6.0);
        add_box(
            flat,
            x0 - 0.5,
            shop_top,
            z0 - 0.5,
            x1 + 0.5,
            shop_top + 1.5,
            z1 + 0.5,
            frame,
            frame,
            0.0,
        );
        y0 = shop_top + 1.5;
        occ_box(x0, z0, x1, z1, y0);
        floors = 5 + int(cf * 6.0) + (h // 50) % 5 + (3 if big else 0);
        if floors > 14 {
            floors = 14;
        }
        if big and s % 2 == 0 {
            r = min(w, d) / 2.0 - 3.0;
            top = y0 + float(floors) * 11.0;
            flat_quad(b[M_ROOF], x0, z0, x1, z1, y0 + 0.02, [0.9, 0.9, 0.9], 16.0, 1.0);
            round_wall(b[M_OFFICE], cxm, czm, r, y0, top, 20, tint, 11.0, 11.0);
            prism(
                flat, cxm, czm, r + 0.5, r + 0.5, top, top + 1.2, 20, frame, [0.50, 0.51, 0.53], 0.0
            );
            prism(
                flat,
                cxm,
                czm,
                r * 0.45,
                r * 0.45,
                top + 1.2,
                top + 6.0,
                12,
                [0.66, 0.67, 0.70],
                [0.5, 0.5, 0.52],
                0.0,
            );
            occ_disc(cxm, czm, r, top + 1.0);
            mast = [0.6, 0.6, 0.62];
            add_box(
                flat,
                cxm - 0.4,
                top + 6.0,
                czm - 0.4,
                cxm + 0.4,
                top + 26.0,
                czm + 0.4,
                mast,
                mast,
                0.0,
            );
        } else {
            i1 = 2.0;
            f1 = floors;
            if floors >= 9 {
                f1 = int(float(floors) * 0.65);
            }
            top = y0 + float(f1) * 11.0;
            if w - 2.0 * i1 < 14.0 or d - 2.0 * i1 < 14.0 {
                i1 = 0.6;
            }
            flat_quad(b[M_ROOF], x0, z0, x1, z1, y0 + 0.02, [0.9, 0.9, 0.9], 16.0, 1.0);
            wall_ring(b[M_OFFICE], x0 + i1, z0 + i1, x1 - i1, z1 - i1, y0, top, tint, 11.0, 11.0);
            occ_box(x0 + i1, z0 + i1, x1 - i1, z1 - i1, top);
            ax0 = x0 + i1;
            az0 = z0 + i1;
            ax1 = x1 - i1;
            az1 = z1 - i1;
            if f1 < floors {
                add_box(
                    flat,
                    ax0 - 0.3,
                    top,
                    az0 - 0.3,
                    ax1 + 0.3,
                    top + 1.0,
                    az1 + 0.3,
                    frame,
                    [0.5, 0.5, 0.52],
                    0.0,
                );
                i2 = 3.0;
                if (h // 30) % 2 == 0 {
                    ax1 -= i2 * 2.0;
                } else {
                    az1 -= i2 * 2.0;
                }
                ax0 += i2 * 0.4;
                az0 += i2 * 0.4;
                ax1 -= i2 * 0.4;
                az1 -= i2 * 0.4;
                top2 = top + 1.0 + float(floors - f1) * 11.0;
                wall_ring(b[M_OFFICE], ax0, az0, ax1, az1, top + 1.0, top2, tint, 11.0, 11.0);
                occ_box(ax0, az0, ax1, az1, top2);
                top = top2;
            }
            flat_quad(b[M_ROOF], ax0, az0, ax1, az1, top, [0.8, 0.8, 0.82], 16.0, 1.0);
            cornice(flat, ax0, az0, ax1, az1, top, 1.3, frame);
            roof_kit(b, ax0 + 1.0, az0 + 1.0, ax1 - 1.0, az1 - 1.0, top, h, True);
        }
        for f in range(4) {
            if faces[f] and spans[f] >= 18.0 and (h // (3 + f)) % 2 == 0 {
                sign_board(
                    b,
                    mids[f][0],
                    shop_top - 3.3,
                    mids[f][1],
                    normals[f][0],
                    normals[f][1],
                    12.0,
                    3.0,
                    (h // 100 + f * 5) % 14,
                );
            }
        }
        return;
    }
    low = s >= 8 and cf < 0.35;
    if s < 4 {
        wall_m = M_BRICK;
        tint = brick_tint[(h // 10) % 4];
    }
    floors = 2 + (h // 10) % 3 + int(cf * 7.0);
    if low {
        floors = 1 + (h // 10) % 2;
    }
    top = shop_top + float(floors) * 11.0;
    wall_ring(b[M_SHOP], x0, z0, x1, z1, base, shop_top, tint, 12.0, 6.0);
    trim = [tint[0] * 0.80, tint[1] * 0.78, tint[2] * 0.76];
    if wall_m == M_BRICK {
        trim = [0.80, 0.76, 0.68];
    }
    stepped = (not low) and (w > 40.0 or d > 40.0) and s % 3 == 0 and floors >= 3;
    if stepped {
        f2 = max(1, floors * 6 // 10);
        top2 = shop_top + float(f2) * 11.0;
        bx0 = x0;
        bz0 = z0;
        bx1 = x1;
        bz1 = z1;
        cx0 = x0;
        cz0 = z0;
        cx1 = x1;
        cz1 = z1;
        if w > d {
            bx1 = cxm;
            cx0 = cxm;
        } else {
            bz1 = czm;
            cz0 = czm;
        }
        wall_ring(b[wall_m], bx0, bz0, bx1, bz1, shop_top, top, tint, 9.0, 11.0);
        wall_ring(b[wall_m], cx0, cz0, cx1, cz1, shop_top, top2, tint, 9.0, 11.0);
        flat_quad(b[M_ROOF], bx0, bz0, bx1, bz1, top, [0.85, 0.85, 0.85], 16.0, 1.0);
        flat_quad(b[M_ROOF], cx0, cz0, cx1, cz1, top2, [0.75, 0.75, 0.78], 16.0, 1.0);
        cornice(flat, bx0, bz0, bx1, bz1, top, 1.4, trim);
        cornice(flat, cx0, cz0, cx1, cz1, top2, 1.4, trim);
        occ_box(bx0, bz0, bx1, bz1, top);
        occ_box(cx0, cz0, cx1, cz1, top2);
        roof_kit(b, bx0 + 1.0, bz0 + 1.0, bx1 - 1.0, bz1 - 1.0, top, h, False);
        roof_kit(b, cx0 + 1.0, cz0 + 1.0, cx1 - 1.0, cz1 - 1.0, top2, h // 3, False);
    } elif low {
        wall_ring(b[wall_m], x0, z0, x1, z1, shop_top, top, tint, 9.0, 11.0);
        roofs = [[0.95, 0.52, 0.40], [0.52, 0.56, 0.62], [0.72, 0.50, 0.38], [0.62, 0.34, 0.30]];
        rc = roofs[(h // 20) % 4];
        o = 0.9;
        gable = [tint[0] * 0.86, tint[1] * 0.84, tint[2] * 0.80];
        if wall_m == M_BRICK {
            gable = [0.62, 0.36, 0.28];
        }
        rv = b[M_ROOF];
        if w >= d {
            rise = d * 0.36;
            l0 = [x0 - o, top, z0 - o];
            l1 = [x1 + o, top, z0 - o];
            r0 = [x0 - o, top, z1 + o];
            r1 = [x1 + o, top, z1 + o];
            t0 = [x0 - o, top + rise, czm];
            t1 = [x1 + o, top + rise, czm];
            quad(
                rv,
                [l0, l1, t1, t0],
                face_normal(l0, l1, t1),
                rc,
                [[0.0, 2.0], [w / 12.0, 2.0], [w / 12.0, 0.0], [0.0, 0.0]],
                1.0,
            );
            quad(
                rv,
                [r1, r0, t0, t1],
                face_normal(r1, r0, t0),
                rc,
                [[0.0, 2.0], [w / 12.0, 2.0], [w / 12.0, 0.0], [0.0, 0.0]],
                1.0,
            );
            tri_dir(
                flat,
                [[x0, top, z0], [x0, top, z1], [x0, top + rise * 0.97, czm]],
                gable,
                0.0,
                [-1.0, 0.0, 0.0],
            );
            tri_dir(
                flat,
                [[x1, top, z0], [x1, top, z1], [x1, top + rise * 0.97, czm]],
                gable,
                0.0,
                [1.0, 0.0, 0.0],
            );
        } else {
            rise = w * 0.36;
            l0 = [x0 - o, top, z1 + o];
            l1 = [x0 - o, top, z0 - o];
            r0 = [x1 + o, top, z0 - o];
            r1 = [x1 + o, top, z1 + o];
            t0 = [cxm, top + rise, z1 + o];
            t1 = [cxm, top + rise, z0 - o];
            quad(
                rv,
                [l0, l1, t1, t0],
                face_normal(l0, l1, t1),
                rc,
                [[0.0, 2.0], [d / 12.0, 2.0], [d / 12.0, 0.0], [0.0, 0.0]],
                1.0,
            );
            quad(
                rv,
                [r0, r1, t0, t1],
                face_normal(r0, r1, t0),
                rc,
                [[0.0, 2.0], [d / 12.0, 2.0], [d / 12.0, 0.0], [0.0, 0.0]],
                1.0,
            );
            tri_dir(
                flat,
                [[x0, top, z0], [x1, top, z0], [cxm, top + rise * 0.97, z0]],
                gable,
                0.0,
                [0.0, 0.0, -1.0],
            );
            tri_dir(
                flat,
                [[x0, top, z1], [x1, top, z1], [cxm, top + rise * 0.97, z1]],
                gable,
                0.0,
                [0.0, 0.0, 1.0],
            );
        }
        occ_box(x0, z0, x1, z1, top + min(w, d) * 0.18);
        chim = [0.55, 0.33, 0.27];
        add_box(
            flat,
            x0 + w * 0.22,
            top,
            z0 + d * 0.3,
            x0 + w * 0.22 + 2.4,
            top + min(w, d) * 0.36 + 2.5,
            z0 + d * 0.3 + 2.4,
            chim,
            [0.25, 0.22, 0.2],
            0.0,
        );
    } else {
        wall_ring(b[wall_m], x0, z0, x1, z1, shop_top, top, tint, 9.0, 11.0);
        flat_quad(b[M_ROOF], x0, z0, x1, z1, top, [0.85, 0.85, 0.85], 16.0, 1.0);
        cornice(flat, x0, z0, x1, z1, top, 1.4, trim);
        occ_box(x0, z0, x1, z1, top);
        roof_kit(b, x0 + 1.0, z0 + 1.0, x1 - 1.0, z1 - 1.0, top, h, False);
        if (s == 1 or s == 5) and w > 22.0 {
            post = [0.3, 0.3, 0.32];
            add_box(
                flat, cxm - 8.0, top, czm - 0.3, cxm - 7.4, top + 4.0, czm + 0.3, post, post, 0.0
            );
            add_box(
                flat, cxm + 7.4, top, czm - 0.3, cxm + 8.0, top + 4.0, czm + 0.3, post, post, 0.0
            );
            sign_board(
                b,
                cxm,
                top + 3.6,
                czm,
                0.0,
                1.0 if (h // 9) % 2 == 0 else -1.0,
                20.0,
                5.0,
                (h // 77) % 14,
            );
        }
    }
    first = True;
    for f in range(4) {
        if not faces[f] or spans[f] < 16.0 {
            continue;
        }
        nx = normals[f][0];
        nz = normals[f][1];
        if (h // (2 + f)) % 3 != 0 {
            aw = min(spans[f] - 5.0, 22.0);
            awning(
                flat,
                mids[f][0] + nx * 0.02,
                mids[f][1] + nz * 0.02,
                nx,
                nz,
                aw,
                shop_top - 1.3,
                awn_col[(h // (13 + f)) % 5],
            );
        }
        if first or (h // (5 + f)) % 2 == 0 {
            sign_board(
                b,
                mids[f][0],
                shop_top + 0.5,
                mids[f][1],
                nx,
                nz,
                13.0,
                3.25,
                (h // 100 + f * 3) % 14,
            );
            first = False;
        }
    }
}

impl shop_building(b: list[list[float]], x0: float, z0: float, x1: float, z1: float, police: bool) {
    flat = b[M_FLAT];
    base = CURB;
    shop_top = base + 12.0;
    czm = (z0 + z1) / 2.0;
    if police {
        top = shop_top + 22.0;
        blue = [0.16, 0.30, 0.78];
        wall_ring(b[M_SHOP], x0, z0, x1, z1, base, shop_top, [0.80, 0.88, 1.05], 12.0, 6.0);
        add_box(
            flat, x0 - 0.4, shop_top, z0 - 0.4, x1 + 0.4, shop_top + 1.2, z1 + 0.4, blue, blue, 0.0
        );
        wall_ring(b[M_STUCCO], x0, z0, x1, z1, shop_top + 1.2, top, [0.86, 0.92, 1.04], 9.0, 10.4);
        flat_quad(b[M_ROOF], x0, z0, x1, z1, top, [0.8, 0.82, 0.86], 16.0, 1.0);
        cornice(flat, x0, z0, x1, z1, top, 1.6, blue);
        occ_box(x0, z0, x1, z1, top);
        sign_board(b, x1, shop_top + 2.2, czm, 1.0, 0.0, 18.0, 4.5, 15);
        add_box(
            flat,
            x0 + 10.0,
            top,
            z0 + 10.0,
            x1 - 10.0,
            top + 2.6,
            czm,
            [1.7, 0.18, 0.15],
            [1.7, 0.18, 0.15],
            0.0,
        );
        add_box(
            flat,
            x0 + 10.0,
            top,
            czm,
            x1 - 10.0,
            top + 2.6,
            z1 - 10.0,
            [0.2, 0.4, 1.9],
            [0.2, 0.4, 1.9],
            0.0,
        );
        pole = [0.8, 0.8, 0.82];
        add_box(flat, x1 - 3.0, top, z0 + 3.0, x1 - 2.5, top + 14.0, z0 + 3.5, pole, pole, 0.0);
        add_box(
            flat, x1 - 2.5, top + 10.0, z0 + 3.1, x1 + 3.5, top + 14.0, z0 + 3.4, blue, blue, 0.0
        );
    } else {
        top = shop_top + 11.0;
        orange = [0.95, 0.45, 0.10];
        wall_ring(b[M_SHOP], x0, z0, x1, z1, base, shop_top, [0.62, 0.62, 0.66], 12.0, 6.0);
        add_box(
            flat,
            x0 - 0.4,
            shop_top,
            z0 - 0.4,
            x1 + 0.4,
            shop_top + 1.2,
            z1 + 0.4,
            orange,
            orange,
            0.0,
        );
        wall_ring(
            b[M_BRICK], x0, z0, x1, z1, shop_top + 1.2, top + 1.2, [0.55, 0.52, 0.55], 9.0, 11.0
        );
        flat_quad(b[M_ROOF], x0, z0, x1, z1, top + 1.2, [0.6, 0.6, 0.62], 16.0, 1.0);
        cornice(flat, x0, z0, x1, z1, top + 1.2, 1.5, orange);
        occ_box(x0, z0, x1, z1, top + 1.2);
        sign_board(b, x1, shop_top + 2.2, czm, 1.0, 0.0, 18.0, 4.5, 14);
        awning(b[M_PROP], x1 + 0.02, czm, 1.0, 0.0, 20.0, shop_top - 1.0, [0.20, 0.20, 0.22]);
        roof_kit(b, x0 + 1.0, z0 + 1.0, x1 - 1.0, z1 - 1.0, top + 1.2, 12345, False);
    }
}

impl road_tile(g: Game, b: list[list[float]], col: int, row: int, t: int) {
    x = float(col * TILE);
    z = float(row * TILE);
    x1 = x + float(TILE);
    z1 = z + float(TILE);
    flat = b[M_FLAT];
    white = [1.0, 1.0, 1.0];
    conc = [0.62, 0.61, 0.58];
    conc_top = [0.72, 0.71, 0.68];
    if t == T_BRIDGE {
        add_box(flat, x, -2.6, z, x1, -0.03, z1, conc, [0.3, 0.3, 0.32], 0.0);
        occ_box(x, z, x1, z1, 0.0);
        if g.tile_at(col, row - 1) == T_WATER {
            add_box(flat, x, -2.6, z - 1.4, x1, 3.0, z, conc, conc_top, 0.0);
        }
        if g.tile_at(col, row + 1) == T_WATER {
            add_box(flat, x, -2.6, z1, x1, 3.0, z1 + 1.4, conc, conc_top, 0.0);
        }
        if g.tile_at(col - 1, row) == T_WATER {
            add_box(flat, x - 1.4, -2.6, z, x, 3.0, z1, conc, conc_top, 0.0);
        }
        if g.tile_at(col + 1, row) == T_WATER {
            add_box(flat, x1, -2.6, z, x1 + 1.4, 3.0, z1, conc, conc_top, 0.0);
        }
        if (col + row) % 2 == 0 {
            column(flat, x + 16.0, z + 16.0, 5.0, -WATER_Y - 1.0, -2.6, [0.52, 0.51, 0.49], 0.0);
        }
    }
    vr = vroad(col, row);
    hr = hroad(col, row);
    pts = [[x, 0.0, z], [x1, 0.0, z], [x1, 0.0, z1], [x, 0.0, z1]];
    if vr == hr {
        quad(b[M_ASPHALT], pts, UP, white, [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]], 1.0);
        for (dc, dr) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] {
            if g.is_road(col + dc, row)
                and g.is_road(col, row + dr)
                and not g.is_road(col + dc, row + dr)
            {
                ax = x if dc < 0 else x1 - 6.0;
                az = z if dr < 0 else z1 - 6.0;
                flat_quad(
                    b[M_PAVE], ax, az, ax + 6.0, az + 6.0, 0.07, [0.98, 0.98, 0.98], 16.0, 1.0
                );
            }
        }
        return;
    }
    uv: list[list[float]] = [];
    start = False;
    ended = False;
    if vr {
        a = 0.0 if col in cgrid_cols else 0.5;
        start = hroad(col, row - 1);
        ended = hroad(col, row + 1);
        uv = [[a, 0.0], [a + 0.5, 0.0], [a + 0.5, 1.0], [a, 1.0]];
    } else {
        a = 0.0 if row in cgrid_rows else 0.5;
        start = vroad(col - 1, row);
        ended = vroad(col + 1, row);
        uv = [[1.0 - a, 0.0], [1.0 - a, 1.0], [0.5 - a, 1.0], [0.5 - a, 0.0]];
    }
    if start {
        for q in uv {
            q[0] = 1.0 - q[0];
            q[1] = 1.0 - q[1];
        }
    }
    quad(b[M_ROADX if (start or ended) else M_ROAD], pts, UP, white, uv, 1.0);
}

impl street_props(g: Game, chunks: list[list[list[float]]], ccols: int) {
    for pass_n in range(2) {
        horiz = pass_n == 1;
        lines = g.grid_rows if horiz else g.grid_cols;
        length = COLS if horiz else ROWS;
        for line in lines {
            centre = float((line + 1) * TILE);
            for i in range(length) {
                if i % 2 != 0 {
                    continue;
                }
                col = i if horiz else line;
                row = line if horiz else i;
                c2 = col if horiz else col + 1;
                r2 = row + 1 if horiz else row;
                if not (g.is_road(col, row) and g.is_road(c2, r2)) {
                    continue;
                }
                cross_here = (g.is_road(col, row - 1) and g.is_road(col, row + 2))
                    if horiz
                    else (g.is_road(col - 1, row) and g.is_road(col + 2, row));
                if cross_here {
                    continue;
                }
                side = -1.0 if (i // 2) % 2 == 0 else 1.0;
                v = chunks[(row // CHUNK) * ccols + col // CHUNK][M_PROP];
                along = float(i * TILE) + 16.0;
                if horiz {
                    lamp(v, along, centre + side * 30.6, 0.07, 0.0, -side);
                } else {
                    lamp(v, centre + side * 30.6, along, 0.07, -side, 0.0);
                }
            }
        }
    }
    for r in g.grid_rows {
        for c in g.grid_cols {
            cx = float((c + 1) * TILE);
            cz = float((r + 1) * TILE);
            for (sx, sz) in [(-1, -1), (1, 1)] {
                tc = c - 1 if sx < 0 else c + 2;
                tr = r - 1 if sz < 0 else r + 2;
                if not blockish(g, tc, tr) {
                    continue;
                }
                v = chunks[(tr // CHUNK) * ccols + tc // CHUNK][M_PROP];
                signal(v, cx + float(sx) * 33.3, cz + float(sz) * 33.3, CURB, float(sx), float(sz));
            }
        }
    }
}

impl park_tile(
    g: Game,
    b: list[list[float]],
    col: int,
    row: int,
    wet: bool,
    path_x: bool,
    path_z: bool,
    hub: bool,
) {
    x = float(col * TILE);
    z = float(row * TILE);
    flat = b[M_FLAT];
    h = tile_hash(col, row, cseed, 31);
    y = CURB;
    stone = [0.86, 0.85, 0.82];
    if path_x {
        flat_quad(b[M_PAVE], x, z + 13.0, x + 32.0, z + 19.0, y + 0.06, stone, 16.0, 1.0);
    }
    if path_z {
        flat_quad(b[M_PAVE], x + 13.0, z, x + 19.0, z + 32.0, y + 0.06, stone, 16.0, 1.0);
    }
    if hub {
        rimc = [0.70, 0.69, 0.66];
        flat_quad(b[M_PAVE], x + 3.0, z + 3.0, x + 29.0, z + 29.0, y + 0.08, stone, 16.0, 1.0);
        prism(flat, x + 16.0, z + 16.0, 8.0, 8.0, y, y + 1.8, 14, rimc, rimc, 0.0);
        prism(
            flat,
            x + 16.0,
            z + 16.0,
            7.0,
            7.0,
            y + 1.0,
            y + 1.9,
            14,
            [0.25, 0.50, 0.62],
            [0.30, 0.58, 0.70],
            0.0,
        );
        prism(flat, x + 16.0, z + 16.0, 1.2, 0.9, y + 1.8, y + 5.5, 8, rimc, rimc, 0.0);
        prism(
            flat, x + 16.0, z + 16.0, 0.9, 3.0, y + 5.5, y + 6.6, 10, rimc, [0.30, 0.58, 0.70], 0.0
        );
        return;
    }
    spots = [[7.0, 7.0], [25.0, 7.0], [7.0, 25.0], [25.0, 25.0], [16.0, 16.0]];
    for i in range(5) {
        bit = (h // [1, 2, 4, 8, 16][i]) % 2;
        if i == 4 and (path_x or path_z) {
            continue;
        }
        if wet and i % 2 == 1 {
            continue;
        }
        if bit == 0 and i != (h % 4) {
            continue;
        }
        k = tile_hash(col, row, cseed, 40 + i);
        tx = x + spots[i][0] + float(k % 5) - 2.0;
        tz = z + spots[i][1] + float((k // 5) % 5) - 2.0;
        tree(b, tx, tz, y, k);
    }
    if (h // 32) % 3 == 0 and not wet {
        k = h // 96;
        bx = x + 6.0 + float(k % 20);
        bz = z + 6.0 + float((k // 20) % 20);
        lo = [0.14, 0.33, 0.14];
        hi = [0.34, 0.60, 0.26];
        blob(flat, bx, y + 1.6, bz, 3.0, 2.4, lo, hi, 6, 2.0);
    }
    if path_x and (h // 7) % 2 == 0 {
        bench(b[M_PROP], x + 16.0, z + 21.0, y, True);
    } elif path_z and (h // 7) % 2 == 0 {
        bench(b[M_PROP], x + 21.0, z + 16.0, y, False);
    }
}

impl build_city_data(g: Game) -> City {
    city = City();
    cseed = g.seed;
    cgrid_cols = g.grid_cols;
    cgrid_rows = g.grid_rows;
    tw = int(WORLD_W / SHADOW_CELL);
    th = int(WORLD_H / SHADOW_CELL);
    tops = new(js_global("Float32Array"), tw * th);
    tops.fill(-100.0);
    ccols = (COLS + CHUNK - 1) // CHUNK;
    crows = (ROWS + CHUNK - 1) // CHUNK;
    chunks: list[list[list[float]]] = [];
    for k in range(ccols * crows) {
        chunks.append(new_parts());
    }
    outer = new_parts();
    cell = 256.0;
    for gzi in range(-6, int(WORLD_H / cell) + 6) {
        for gxi in range(-6, int(WORLD_W / cell) + 6) {
            gx0 = float(gxi) * cell;
            gz0 = float(gzi) * cell;
            if gx0 >= 0.0 and gx0 + cell <= WORLD_W and gz0 >= 0.0 and gz0 + cell <= WORLD_H {
                continue;
            }
            tone = 0.80 + float(tile_hash(gxi, gzi, 7, 3) % 5) * 0.035;
            flat_quad(
                outer[M_GRASS],
                gx0,
                gz0,
                gx0 + cell,
                gz0 + cell,
                -0.6,
                [tone, tone, tone * 0.95],
                24.0,
                1.0,
            );
        }
    }
    for k in range(150) {
        hk = tile_hash(k, 3, cseed, 51);
        side = k % 4;
        along = float(hk % 2400) - 150.0;
        off = 26.0 + float((hk // 2400) % 130);
        tx = along;
        tz = -off;
        if side == 1 {
            tz = WORLD_H + off;
        } elif side == 2 {
            tx = -off;
            tz = along * 0.7;
        } elif side == 3 {
            tx = WORLD_W + off;
            tz = along * 0.7;
        }
        tree(outer, tx, tz, -0.6, hk // 7);
    }
    band_c: list[int] = [0] * COLS;
    band_r: list[int] = [0] * ROWS;
    n = 0;
    for col in range(COLS) {
        if col in g.grid_cols {
            n += 1;
        }
        band_c[col] = n;
    }
    n = 0;
    for row in range(ROWS) {
        if row in g.grid_rows {
            n += 1;
        }
        band_r[row] = n;
    }
    lo_c: dict[int, int] = {};
    hi_c: dict[int, int] = {};
    lo_r: dict[int, int] = {};
    hi_r: dict[int, int] = {};
    for col in range(COLS) {
        bc = band_c[col];
        if (col in g.grid_cols) or (col - 1 in g.grid_cols) {
            continue;
        }
        if bc not in lo_c or lo_c[bc] > col {
            lo_c[bc] = col;
        }
        if bc not in hi_c or hi_c[bc] < col {
            hi_c[bc] = col;
        }
    }
    for row in range(ROWS) {
        br = band_r[row];
        if (row in g.grid_rows) or (row - 1 in g.grid_rows) {
            continue;
        }
        if br not in lo_r or lo_r[br] > row {
            lo_r[br] = row;
        }
        if br not in hi_r or hi_r[br] < row {
            hi_r[br] = row;
        }
    }
    shop_tiles: dict[str, str] = {};
    for st in g.stores + [g.station] {
        if st.col >= 0 {
            shop_tiles[f"{st.col},{st.row}"] = st.kind;
        }
    }
    centres = [[0.3, 0.3], [0.72, 0.62], [0.25, 0.8]];
    cls: list[int] = [0] * (COLS * ROWS);
    for row in range(ROWS) {
        for col in range(COLS) {
            if g.tile_at(col, row) != T_BLOCK {
                continue;
            }
            idx = row * COLS + col;
            wet = False;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                if g.tile_at(col + dc, row + dr) == T_WATER {
                    wet = True;
                }
            }
            if shop_tiles.get(f"{col},{row}", "") != "" {
                cls[idx] = 1;
            } elif wet {
                cls[idx] = 2;
            } elif tile_hash(band_c[col], band_r[row], cseed, 21) % 6 == 0 {
                cls[idx] = 3;
            } elif tile_hash(col, row, cseed, 0) % 12 == 3 {
                cls[idx] = 5;
            } else {
                cls[idx] = 4;
            }
        }
    }
    used: list[bool] = [False] * (COLS * ROWS);
    kerb = [0.56, 0.56, 0.55];
    quay = [0.74, 0.73, 0.70];
    for row in range(ROWS) {
        for col in range(COLS) {
            x = float(col * TILE);
            z = float(row * TILE);
            x1 = x + float(TILE);
            z1 = z + float(TILE);
            b = chunks[(row // CHUNK) * ccols + col // CHUNK];
            t = g.tile_at(col, row);
            idx = row * COLS + col;
            if t == T_WATER {
                flat_quad(b[M_WATER], x, z, x1, z1, -WATER_Y, [1.0, 1.0, 1.0], 48.0, 1.0);
                continue;
            }
            if t == T_BRIDGE or t == T_ROAD {
                road_tile(g, b, col, row, t);
                continue;
            }
            c = cls[idx];
            green = c == 2 or c == 3;
            if green {
                tone = 0.92 + float(tile_hash(col, row, cseed, 9) % 4) * 0.04;
                flat_quad(b[M_GRASS], x, z, x1, z1, CURB, [tone, tone, tone], 24.0, 1.0);
            } else {
                flat_quad(b[M_PAVE], x, z, x1, z1, CURB, [0.90, 0.90, 0.90], 16.0, 1.0);
            }
            sides = [
                [x, z, x1, z, 0.0, -1.0],
                [x1, z1, x, z1, 0.0, 1.0],
                [x1, z, x1, z1, 1.0, 0.0],
                [x, z1, x, z, -1.0, 0.0],
            ];
            for sd in sides {
                nt = g.tile_at(col + int(sd[4]), row + int(sd[5]));
                if col + int(sd[4]) < 0
                    or col + int(sd[4]) >= COLS
                    or row + int(sd[5]) < 0
                    or row + int(sd[5]) >= ROWS
                {
                    nt = T_ROAD;
                }
                if nt == T_WATER {
                    wall(
                        b[M_PAVE],
                        sd[0],
                        sd[1],
                        sd[2],
                        sd[3],
                        -WATER_Y - 0.5,
                        CURB,
                        quay,
                        2.0,
                        0.0,
                        0.4,
                    );
                } elif nt != T_BLOCK {
                    face(
                        b[M_FLAT],
                        [
                            [sd[0], 0.0, sd[1]],
                            [sd[2], 0.0, sd[3]],
                            [sd[2], CURB, sd[3]],
                            [sd[0], CURB, sd[1]],
                        ],
                        kerb,
                        [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
                        0.0,
                    );
                }
            }
            if c == 1 {
                shop_building(
                    b, x + 2.0, z + 2.0, x1 - 2.0, z1 - 2.0, shop_tiles[f"{col},{row}"] == "police"
                );
                continue;
            }
            if green {
                bc = band_c[col];
                br = band_r[row];
                px = False;
                pz = False;
                hub = False;
                if c == 3 and bc in lo_c and br in lo_r {
                    mc = (lo_c[bc] + hi_c[bc]) // 2;
                    mr = (lo_r[br] + hi_r[br]) // 2;
                    px = row == mr;
                    pz = col == mc;
                    hub = px and pz;
                }
                park_tile(g, b, col, row, c == 2, px, pz, hub);
                if c == 2 {
                    pv = b[M_PROP];
                    if g.tile_at(col, row - 1) == T_WATER {
                        rail_run(pv, x, z + 0.4, x1, z + 0.8);
                    }
                    if g.tile_at(col, row + 1) == T_WATER {
                        rail_run(pv, x, z1 - 0.8, x1, z1 - 0.4);
                    }
                    if g.tile_at(col - 1, row) == T_WATER {
                        rail_run(pv, x + 0.4, z, x + 0.8, z1);
                    }
                    if g.tile_at(col + 1, row) == T_WATER {
                        rail_run(pv, x1 - 0.8, z, x1 - 0.4, z1);
                    }
                }
                continue;
            }
            if c == 5 {
                hp = tile_hash(col, row, cseed, 33);
                planter = [0.60, 0.58, 0.55];
                for (ox, oz) in [(8.0, 8.0), (24.0, 24.0)] {
                    add_box(
                        b[M_FLAT],
                        x + ox - 2.6,
                        CURB,
                        z + oz - 2.6,
                        x + ox + 2.6,
                        CURB + 1.3,
                        z + oz + 2.6,
                        planter,
                        [0.30, 0.24, 0.18],
                        0.0,
                    );
                    tree(b, x + ox, z + oz, CURB + 1.0, hp // 3 * 3 + (0 if ox < 16.0 else 1));
                }
                bench(b[M_PROP], x + 22.0, z + 9.0, CURB, True);
                bench(b[M_PROP], x + 9.0, z + 22.0, CURB, False);
                continue;
            }
            if used[idx] {
                continue;
            }
            h2 = tile_hash(col, row, cseed, 22) % 10;
            want: list[list[int]] = [[1, 1]];
            if h2 < 3 {
                want = [[2, 2], [2, 1], [1, 1]];
            } elif h2 < 5 {
                want = [[2, 1], [1, 1]];
            } elif h2 < 7 {
                want = [[1, 2], [1, 1]];
            }
            lw = 1;
            lh = 1;
            for cand in want {
                ok = True;
                for dr in range(cand[1]) {
                    for dc in range(cand[0]) {
                        c2 = col + dc;
                        r2 = row + dr;
                        if c2 >= COLS
                            or r2 >= ROWS
                            or cls[r2 * COLS + c2] != 4
                            or used[r2 * COLS + c2]
                        {
                            ok = False;
                        }
                    }
                }
                if ok {
                    lw = cand[0];
                    lh = cand[1];
                    break;
                }
            }
            for dr in range(lh) {
                for dc in range(lw) {
                    used[(row + dr) * COLS + col + dc] = True;
                }
            }
            centre = 0.0;
            for cc in centres {
                ddx = (float(COLS) * cc[0] - float(col)) / 12.0;
                ddz = (float(ROWS) * cc[1] - float(row)) / 12.0;
                centre = max(centre, 1.0 - Math.sqrt(ddx * ddx + ddz * ddz));
            }
            fn = not blockish(g, col, row - 1);
            fs = not blockish(g, col, row + lh);
            fw = not blockish(g, col - 1, row);
            fe = not blockish(g, col + lw, row);
            bx0 = x + (3.0 if fw else 0.6);
            bz0 = z + (3.0 if fn else 0.6);
            bx1 = x + float(lw * TILE) - (3.0 if fe else 0.6);
            bz1 = z + float(lh * TILE) - (3.0 if fs else 0.6);
            building(
                b,
                bx0,
                bz0,
                bx1,
                bz1,
                tile_hash(col, row, cseed, 4),
                centre,
                [fn, fs, fw, fe],
                lw * lh >= 4,
            );
        }
    }
    street_props(g, chunks, ccols);
    bar = [0.70, 0.69, 0.66];
    stripe = [0.80, 0.79, 0.76];
    add_box(outer[M_FLAT], -6.0, -0.6, -6.0, WORLD_W + 6.0, 6.0, 0.0, bar, stripe, 0.0);
    add_box(
        outer[M_FLAT], -6.0, -0.6, WORLD_H, WORLD_W + 6.0, 6.0, WORLD_H + 6.0, bar, stripe, 0.0
    );
    add_box(outer[M_FLAT], -6.0, -0.6, 0.0, 0.0, 6.0, WORLD_H, bar, stripe, 0.0);
    add_box(outer[M_FLAT], WORLD_W, -0.6, 0.0, WORLD_W + 6.0, 6.0, WORLD_H, bar, stripe, 0.0);
    span = float(CHUNK * TILE);
    for k in range(ccols * crows) {
        city.parts.append(chunks[k]);
        city.cx.append(float(k % ccols) * span + span / 2.0);
        city.cz.append(float(k // ccols) * span + span / 2.0);
    }
    city.outer = outer;
    city.shadow = sweep_shadow();
    for parts in chunks + [outer] {
        for m in [M_FLAT, M_PROP, M_OFFICE, M_BRICK, M_STUCCO, M_SHOP, M_SIGN] {
            bake(parts[m]);
        }
    }
    field = None;
    city.sw = tw;
    city.sh = th;
    tops = None;
    return city;
}

impl rail_run(v: list[float], x0: float, z0: float, x1: float, z1: float) {
    rail = [0.22, 0.24, 0.26];
    add_box(v, x0, CURB + 2.6, z0, x1, CURB + 3.0, z1, rail, rail, 0.0);
    if x1 - x0 > z1 - z0 {
        column(v, x0 + 8.0, (z0 + z1) / 2.0, 0.25, CURB, CURB + 2.6, rail, 0.0);
        column(v, x1 - 8.0, (z0 + z1) / 2.0, 0.25, CURB, CURB + 2.6, rail, 0.0);
    } else {
        column(v, (x0 + x1) / 2.0, z0 + 8.0, 0.25, CURB, CURB + 2.6, rail, 0.0);
        column(v, (x0 + x1) / 2.0, z1 - 8.0, 0.25, CURB, CURB + 2.6, rail, 0.0);
    }
}

impl lit_at(x: float, y: float, z: float) -> float {
    fx = x / SHADOW_CELL - 0.5;
    fz = z / SHADOW_CELL - 0.5;
    if fx < 1.0 or fz < 1.0 or fx > float(tw - 2) or fz > float(th - 2) {
        return 1.0;
    }
    i = int(fx);
    j = int(fz);
    ax = fx - float(i);
    az = fz - float(j);
    k = j * tw + i;
    h0: float = float(field[k]) * (1.0 - ax) + float(field[k + 1]) * ax;
    h1: float = float(field[k + tw]) * (1.0 - ax) + float(field[k + tw + 1]) * ax;
    h = h0 * (1.0 - az) + h1 * az;
    return min(1.0, max(0.0, (y + 1.9 - h) * 0.667));
}

impl bake(data: list[float]) {
    n = len(data) // 12;
    for q in range(n) {
        i = q * 12;
        if data[i + 11] >= 1.5 {
            data[i + 11] = 1.0;
        } else {
            data[i + 11] = lit_at(
                data[i] + data[i + 3] * 2.2, data[i + 1], data[i + 2] + data[i + 5] * 2.2
            );
        }
    }
}
