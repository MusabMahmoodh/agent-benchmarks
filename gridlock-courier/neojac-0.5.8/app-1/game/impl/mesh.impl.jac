impl tile_hash(col: int, row: int, seed: int, k: int) -> int {
    h = col * 73856093 + row * 19349663 + (abs(seed) % 9973) * 83492791 + k * 2654435761;
    return abs(h) % 1000003;
}

impl vert(
    v: list[float],
    x: float,
    y: float,
    z: float,
    n: list[float],
    c: list[float],
    u: float,
    w: float,
    t: float,
) {
    v.extend([x, y, z, n[0], n[1], n[2], c[0], c[1], c[2], u, w, t]);
}

impl quad(
    v: list[float],
    p: list[list[float]],
    n: list[float],
    c: list[float],
    uv: list[list[float]],
    t: float,
) {
    for i in [0, 1, 2, 0, 2, 3] {
        vert(v, p[i][0], p[i][1], p[i][2], n, c, uv[i][0], uv[i][1], t);
    }
}

impl face_normal(p0: list[float], p1: list[float], p2: list[float]) -> list[float] {
    ax = p2[0] - p0[0];
    ay = p2[1] - p0[1];
    az = p2[2] - p0[2];
    bx = p1[0] - p0[0];
    b_y = p1[1] - p0[1];
    bz = p1[2] - p0[2];
    nx = ay * bz - az * b_y;
    ny = az * bx - ax * bz;
    nz = ax * b_y - ay * bx;
    ln = Math.sqrt(nx * nx + ny * ny + nz * nz);
    if ln < 0.0000001 {
        return [0.0, 1.0, 0.0];
    }
    return [nx / ln, ny / ln, nz / ln];
}

impl face(v: list[float], p: list[list[float]], c: list[float], uv: list[list[float]], t: float) {
    quad(v, p, face_normal(p[0], p[1], p[2]), c, uv, t);
}

impl tri(v: list[float], p: list[list[float]], c: list[float], t: float) {
    n = face_normal(p[0], p[1], p[2]);
    for i in range(3) {
        vert(v, p[i][0], p[i][1], p[i][2], n, c, 0.0, 0.0, t);
    }
}

impl flat_quad(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y: float,
    c: list[float],
    scale: float,
    t: float,
) {
    quad(
        v,
        [[x0, y, z0], [x1, y, z0], [x1, y, z1], [x0, y, z1]],
        [0.0, 1.0, 0.0],
        c,
        [
            [x0 / scale, z0 / scale],
            [x1 / scale, z0 / scale],
            [x1 / scale, z1 / scale],
            [x0 / scale, z1 / scale],
        ],
        t,
    );
}

impl add_box(
    v: list[float],
    x0: float,
    y0: float,
    z0: float,
    x1: float,
    y1: float,
    z1: float,
    side: list[float],
    top: list[float],
    t: float,
) {
    frustum(v, [x0, x1, z0, z1], y0, [x0, x1, z0, z1], y1, side, top, t);
}

impl frustum(
    v: list[float],
    a: list[float],
    y0: float,
    b: list[float],
    y1: float,
    side: list[float],
    top: list[float],
    t: float,
) {
    zero = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]];
    quad(
        v,
        [[b[0], y1, b[2]], [b[1], y1, b[2]], [b[1], y1, b[3]], [b[0], y1, b[3]]],
        [0.0, 1.0, 0.0],
        top,
        zero,
        t,
    );
    face(
        v, [[a[0], y0, a[2]], [a[1], y0, a[2]], [b[1], y1, b[2]], [b[0], y1, b[2]]], side, zero, t
    );
    face(
        v, [[a[1], y0, a[3]], [a[0], y0, a[3]], [b[0], y1, b[3]], [b[1], y1, b[3]]], side, zero, t
    );
    face(
        v, [[a[1], y0, a[2]], [a[1], y0, a[3]], [b[1], y1, b[3]], [b[1], y1, b[2]]], side, zero, t
    );
    face(
        v, [[a[0], y0, a[3]], [a[0], y0, a[2]], [b[0], y1, b[2]], [b[0], y1, b[3]]], side, zero, t
    );
}

impl prism(
    v: list[float],
    cx: float,
    cz: float,
    r0: float,
    r1: float,
    y0: float,
    y1: float,
    n: int,
    side: list[float],
    top: list[float],
    t: float,
) {
    up = [0.0, 1.0, 0.0];
    slope = (r0 - r1) / max(0.001, y1 - y0);
    for i in range(n) {
        a0 = Math.PI * 2.0 * float(i) / float(n);
        a1 = Math.PI * 2.0 * float(i + 1) / float(n);
        c0 = Math.cos(a0);
        s0 = Math.sin(a0);
        c1 = Math.cos(a1);
        s1 = Math.sin(a1);
        n0 = [c0, slope, s0];
        n1 = [c1, slope, s1];
        pa = [cx + c0 * r0, y0, cz + s0 * r0];
        pb = [cx + c1 * r0, y0, cz + s1 * r0];
        pc = [cx + c1 * r1, y1, cz + s1 * r1];
        pd = [cx + c0 * r1, y1, cz + s0 * r1];
        vert(v, pa[0], pa[1], pa[2], n0, side, 0.0, 0.0, t);
        vert(v, pb[0], pb[1], pb[2], n1, side, 0.0, 0.0, t);
        vert(v, pc[0], pc[1], pc[2], n1, side, 0.0, 0.0, t);
        vert(v, pa[0], pa[1], pa[2], n0, side, 0.0, 0.0, t);
        vert(v, pc[0], pc[1], pc[2], n1, side, 0.0, 0.0, t);
        vert(v, pd[0], pd[1], pd[2], n0, side, 0.0, 0.0, t);
        if r1 > 0.01 {
            vert(v, cx, y1, cz, up, top, 0.0, 0.0, t);
            vert(v, pd[0], pd[1], pd[2], up, top, 0.0, 0.0, t);
            vert(v, pc[0], pc[1], pc[2], up, top, 0.0, 0.0, t);
        }
    }
}

impl blob(
    v: list[float],
    cx: float,
    cy: float,
    cz: float,
    rx: float,
    ry: float,
    lo: list[float],
    hi: list[float],
    segs: int,
    t: float,
) {
    lats = [-0.85, 0.0, 0.85];
    for j in range(3) {
        e0 = lats[j];
        e1 = lats[j + 1] if j < 2 else 1.5708;
        for i in range(segs) {
            a0 = Math.PI * 2.0 * float(i) / float(segs);
            a1 = Math.PI * 2.0 * float(i + 1) / float(segs);
            ring: list[list[float]] = [];
            for (e, a) in [(e0, a0), (e0, a1), (e1, a1), (e1, a0)] {
                ce = Math.cos(e);
                se = Math.sin(e);
                wob = 1.0 + 0.14 * Math.sin(a * 3.0 + e * 5.0 + cx);
                ring.append([Math.cos(a) * ce * wob, se, Math.sin(a) * ce * wob]);
            }
            order = [0, 1, 2, 0, 2, 3];
            if j == 2 {
                order = [0, 1, 2];
            }
            for k in order {
                d = ring[k];
                f = 0.5 + 0.5 * d[1];
                col = [
                    lo[0] + (hi[0] - lo[0]) * f,
                    lo[1] + (hi[1] - lo[1]) * f,
                    lo[2] + (hi[2] - lo[2]) * f,
                ];
                vert(v, cx + d[0] * rx, cy + d[1] * ry, cz + d[2] * rx, d, col, 0.0, 0.0, t);
            }
        }
    }
}

impl wall(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y0: float,
    y1: float,
    c: list[float],
    u1: float,
    v0: float,
    v1: float,
) {
    ln = Math.sqrt((x1 - x0) * (x1 - x0) + (z1 - z0) * (z1 - z0));
    nx = max(1, int(Math.ceil(ln / 26.0)));
    ny = max(1, int(Math.ceil((y1 - y0) / 26.0)));
    n = face_normal([x0, y0, z0], [x1, y0, z1], [x1, y1, z1]);
    for j in range(ny) {
        g0 = float(j) / float(ny);
        g1 = float(j + 1) / float(ny);
        for i in range(nx) {
            f0 = float(i) / float(nx);
            f1 = float(i + 1) / float(nx);
            ax = x0 + (x1 - x0) * f0;
            az = z0 + (z1 - z0) * f0;
            bx = x0 + (x1 - x0) * f1;
            bz = z0 + (z1 - z0) * f1;
            ya = y0 + (y1 - y0) * g0;
            yb = y0 + (y1 - y0) * g1;
            va = v1 + (v0 - v1) * g0;
            vb = v1 + (v0 - v1) * g1;
            quad(
                v,
                [[ax, ya, az], [bx, ya, bz], [bx, yb, bz], [ax, yb, az]],
                n,
                c,
                [[u1 * f0, va], [u1 * f1, va], [u1 * f1, vb], [u1 * f0, vb]],
                1.0,
            );
        }
    }
}

impl wall_ring(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y0: float,
    y1: float,
    c: list[float],
    bay: float,
    floor: float,
) {
    ux = float(max(1, int((x1 - x0) / bay + 0.5))) / 2.0;
    uz = float(max(1, int((z1 - z0) / bay + 0.5))) / 2.0;
    vv = float(max(1, int((y1 - y0) / floor + 0.5))) / 2.0;
    wall(v, x0, z0, x1, z0, y0, y1, c, ux, 0.0, vv);
    wall(v, x1, z1, x0, z1, y0, y1, c, ux, 0.0, vv);
    wall(v, x1, z0, x1, z1, y0, y1, c, uz, 0.0, vv);
    wall(v, x0, z1, x0, z0, y0, y1, c, uz, 0.0, vv);
}

impl round_wall(
    v: list[float],
    cx: float,
    cz: float,
    r: float,
    y0: float,
    y1: float,
    n: int,
    c: list[float],
    bay: float,
    floor: float,
) {
    vv = float(max(1, int((y1 - y0) / floor + 0.5))) / 2.0;
    per = float(max(1, int(2.0 * Math.PI * r / float(n) / bay + 0.5))) / 2.0;
    ny = max(1, int(Math.ceil((y1 - y0) / 30.0)));
    for i in range(n) {
        a0 = Math.PI * 2.0 * float(i) / float(n);
        a1 = Math.PI * 2.0 * float(i + 1) / float(n);
        n0 = [Math.cos(a0), 0.0, Math.sin(a0)];
        n1 = [Math.cos(a1), 0.0, Math.sin(a1)];
        ax = cx + n0[0] * r;
        az = cz + n0[2] * r;
        bx = cx + n1[0] * r;
        bz = cz + n1[2] * r;
        for j in range(ny) {
            g0 = float(j) / float(ny);
            g1 = float(j + 1) / float(ny);
            ya = y0 + (y1 - y0) * g0;
            yb = y0 + (y1 - y0) * g1;
            va = vv * (1.0 - g0);
            vb = vv * (1.0 - g1);
            vert(v, ax, ya, az, n0, c, 0.0, va, 1.0);
            vert(v, bx, ya, bz, n1, c, per, va, 1.0);
            vert(v, bx, yb, bz, n1, c, per, vb, 1.0);
            vert(v, ax, ya, az, n0, c, 0.0, va, 1.0);
            vert(v, bx, yb, bz, n1, c, per, vb, 1.0);
            vert(v, ax, yb, az, n0, c, 0.0, vb, 1.0);
        }
    }
}

impl face_dir(v: list[float], p: list[list[float]], c: list[float], t: float, d: list[float]) {
    n = face_normal(p[0], p[1], p[2]);
    zero = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]];
    if n[0] * d[0] + n[1] * d[1] + n[2] * d[2] < 0.0 {
        quad(v, [p[3], p[2], p[1], p[0]], [-n[0], -n[1], -n[2]], c, zero, t);
    } else {
        quad(v, p, n, c, zero, t);
    }
}

impl tri_dir(v: list[float], p: list[list[float]], c: list[float], t: float, d: list[float]) {
    n = face_normal(p[0], p[1], p[2]);
    if n[0] * d[0] + n[1] * d[1] + n[2] * d[2] < 0.0 {
        tri(v, [p[2], p[1], p[0]], c, t);
    } else {
        tri(v, p, c, t);
    }
}

impl vquad(
    v: list[float],
    cx: float,
    cz: float,
    nx: float,
    nz: float,
    hw: float,
    y0: float,
    y1: float,
    c: list[float],
    uv: list[float],
    t: float,
) {
    ex = -nz * hw;
    ez = nx * hw;
    quad(
        v,
        [
            [cx - ex, y0, cz - ez],
            [cx + ex, y0, cz + ez],
            [cx + ex, y1, cz + ez],
            [cx - ex, y1, cz - ez],
        ],
        [nx, 0.0, nz],
        c,
        [[uv[2], uv[3]], [uv[0], uv[3]], [uv[0], uv[1]], [uv[2], uv[1]]],
        t,
    );
}

impl hexa(v: list[float], a: list[list[float]], b: list[list[float]], c: list[float], t: float) {
    mid = [0.0, 0.0, 0.0];
    for q in a + b {
        for k in range(3) {
            mid[k] += q[k] / 8.0;
        }
    }
    quads = [
        [a[0], a[1], a[2], a[3]],
        [b[0], b[1], b[2], b[3]],
        [a[0], a[1], b[1], b[0]],
        [a[1], a[2], b[2], b[1]],
        [a[2], a[3], b[3], b[2]],
        [a[3], a[0], b[0], b[3]],
    ];
    for qd in quads {
        d = [0.0, 0.0, 0.0];
        for q in qd {
            for k in range(3) {
                d[k] += q[k] / 4.0;
            }
        }
        face_dir(v, qd, c, t, [d[0] - mid[0], d[1] - mid[1], d[2] - mid[2]]);
    }
}

impl column(
    v: list[float], x: float, z: float, hw: float, y0: float, y1: float, c: list[float], t: float
) {
    zero = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]];
    quad(
        v,
        [[x - hw, y0, z - hw], [x + hw, y0, z - hw], [x + hw, y1, z - hw], [x - hw, y1, z - hw]],
        [0.0, 0.0, -1.0],
        c,
        zero,
        t,
    );
    quad(
        v,
        [[x + hw, y0, z + hw], [x - hw, y0, z + hw], [x - hw, y1, z + hw], [x + hw, y1, z + hw]],
        [0.0, 0.0, 1.0],
        c,
        zero,
        t,
    );
    quad(
        v,
        [[x + hw, y0, z - hw], [x + hw, y0, z + hw], [x + hw, y1, z + hw], [x + hw, y1, z - hw]],
        [1.0, 0.0, 0.0],
        c,
        zero,
        t,
    );
    quad(
        v,
        [[x - hw, y0, z + hw], [x - hw, y0, z - hw], [x - hw, y1, z - hw], [x - hw, y1, z + hw]],
        [-1.0, 0.0, 0.0],
        c,
        zero,
        t,
    );
}
