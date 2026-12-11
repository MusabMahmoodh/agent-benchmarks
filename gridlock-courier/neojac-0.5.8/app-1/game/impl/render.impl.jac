impl init_gl(canvas: any) -> bool {
    opts = new(js_global("Object"));
    js_set_item(opts, "antialias", False);
    js_set_item(opts, "preserveDrawingBuffer", True);
    js_set_item(opts, "alpha", False);
    c = canvas.getContext("webgl2", opts);
    if not c {
        c = canvas.getContext("webgl", opts);
    }
    if not c {
        c = canvas.getContext("experimental-webgl", opts);
    }
    if not c {
        return False;
    }
    gl = c;
    float_array = js_global("Float32Array");
    prog = link("""
attribute vec3 aPos;
attribute vec3 aNor;
attribute vec3 aCol;
attribute vec3 aUvw;
uniform mat4 uVP;
uniform mat4 uModel;
uniform vec3 uScale;
uniform vec3 uTint;
uniform vec3 uEmit;
uniform vec3 uSun;
uniform vec3 uEye;
varying vec3 vLit;
varying vec3 vUvt;
varying float vFog;
void main() {
    vec4 w = uModel * vec4(aPos, 1.0);
    mat3 r = mat3(uModel[0].xyz, uModel[1].xyz, uModel[2].xyz);
    vec3 n = normalize(r * (aNor / (uScale * uScale)));
    float d = max(dot(n, uSun), 0.0);
    vec3 sky = mix(vec3(0.40, 0.36, 0.33), vec3(0.62, 0.70, 0.84), 0.5 + 0.5 * n.y);
    vLit = aCol * uTint * (sky * 0.62 + vec3(1.0, 0.93, 0.80) * d * 0.80) + uEmit;
    vUvt = aUvw;
    vFog = clamp((length(w.xyz - uEye) - 450.0) / 1100.0, 0.0, 0.85);
    gl_Position = uVP * w;
}
""", """
precision mediump float;
uniform sampler2D uTex;
uniform vec3 uFog;
uniform float uAlpha;
varying vec3 vLit;
varying vec3 vUvt;
varying float vFog;
void main() {
    vec3 c = vLit * mix(vec3(1.0), texture2D(uTex, vUvt.xy).rgb, vUvt.z);
    gl_FragColor = vec4(mix(c, uFog, vFog), uAlpha);
}
""");
    if prog is None {
        return False;
    }
    for name in ["aPos", "aNor", "aCol", "aUvw"] {
        attr[name] = int(gl.getAttribLocation(prog, name));
    }
    for name in [
        "uVP",
        "uModel",
        "uScale",
        "uTex",
        "uTint",
        "uEmit",
        "uSun",
        "uEye",
        "uFog",
        "uAlpha",
    ] {
        uni[name] = gl.getUniformLocation(prog, name);
    }
    hud_prog = link("""
attribute vec2 aP;
uniform float uFrac;
varying vec2 vT;
void main() {
    vT = vec2(aP.x, aP.y * uFrac);
    gl_Position = vec4(aP.x * 2.0 - 1.0, 1.0 - aP.y * 2.0 * uFrac, 0.0, 1.0);
}
""", """
precision mediump float;
uniform sampler2D uHud;
varying vec2 vT;
void main() {
    gl_FragColor = texture2D(uHud, vT);
}
""");
    if hud_prog is None {
        return False;
    }
    hud_attr = int(gl.getAttribLocation(hud_prog, "aP"));
    hud_uni["uHud"] = gl.getUniformLocation(hud_prog, "uHud");
    hud_uni["uFrac"] = gl.getUniformLocation(hud_prog, "uFrac");
    hud_quad = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, hud_quad);
    gl.bufferData(
        gl.ARRAY_BUFFER,
        new(float_array, js_array([0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 1.0])),
        gl.STATIC_DRAW,
    );
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, True);
    hud_tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, hud_tex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    wall_tex = make_wall_texture();
    ident = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0];
    build_shapes();
    return True;
}

impl shader(kind: any, src: str) -> any {
    s = gl.createShader(kind);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if not gl.getShaderParameter(s, gl.COMPILE_STATUS) {
        js_global("console").error("shader: " + str(gl.getShaderInfoLog(s)));
        return None;
    }
    return s;
}

impl link(vs: str, fs: str) -> any {
    v = shader(gl.VERTEX_SHADER, vs);
    f = shader(gl.FRAGMENT_SHADER, fs);
    if v is None or f is None {
        return None;
    }
    p = gl.createProgram();
    gl.attachShader(p, v);
    gl.attachShader(p, f);
    gl.linkProgram(p);
    if not gl.getProgramParameter(p, gl.LINK_STATUS) {
        js_global("console").error("program: " + str(gl.getProgramInfoLog(p)));
        return None;
    }
    return p;
}

impl upload(data: list[float]) -> Mesh {
    m = Mesh();
    m.buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    gl.bufferData(gl.ARRAY_BUFFER, new(float_array, js_array(data)), gl.STATIC_DRAW);
    m.count = len(data) // FLOATS;
    bound_buf = None;
    return m;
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
    tex: bool,
) {
    t = 1.0 if tex else 0.0;
    zero = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]];
    quad(
        v, [[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]], [0.0, 1.0, 0.0], top, zero, 0.0
    );
    v0 = y0 / 36.0;
    v1 = y1 / 36.0;
    ux = float(max(1, int((x1 - x0) / 8.0 + 0.5))) / 4.0;
    uz = float(max(1, int((z1 - z0) / 8.0 + 0.5))) / 4.0;
    quad(
        v,
        [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]],
        [0.0, 0.0, -1.0],
        side,
        [[0.0, v1], [ux, v1], [ux, v0], [0.0, v0]],
        t,
    );
    quad(
        v,
        [[x1, y0, z1], [x0, y0, z1], [x0, y1, z1], [x1, y1, z1]],
        [0.0, 0.0, 1.0],
        side,
        [[0.0, v1], [ux, v1], [ux, v0], [0.0, v0]],
        t,
    );
    quad(
        v,
        [[x1, y0, z0], [x1, y0, z1], [x1, y1, z1], [x1, y1, z0]],
        [1.0, 0.0, 0.0],
        side,
        [[0.0, v1], [uz, v1], [uz, v0], [0.0, v0]],
        t,
    );
    quad(
        v,
        [[x0, y0, z1], [x0, y0, z0], [x0, y1, z0], [x0, y1, z1]],
        [-1.0, 0.0, 0.0],
        side,
        [[0.0, v1], [uz, v1], [uz, v0], [0.0, v0]],
        t,
    );
}

impl tile_hash(col: int, row: int, seed: int, k: int) -> int {
    h = col * 73856093 + row * 19349663 + (abs(seed) % 9973) * 83492791 + k * 2654435761;
    return abs(h) % 1000003;
}

impl build_city(g: Game) {
    v: list[float] = [];
    up = [0.0, 1.0, 0.0];
    zero = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]];
    b: list[float] = [];
    l: list[float] = [];
    chunks: list[list[float]] = [];
    for k in range(24) {
        chunks.append([]);
    }
    cell = 160.0;
    for gzi in range(-10, 15) {
        for gxi in range(-10, 17) {
            gx0 = float(gxi) * cell;
            gz0 = float(gzi) * cell;
            if gx0 >= 0.0 and gx0 + cell <= WIDTH and gz0 >= 0.0 and gz0 + cell <= HEIGHT {
                continue;
            }
            quad(
                v,
                [
                    [gx0, -0.6, gz0],
                    [gx0 + cell, -0.6, gz0],
                    [gx0 + cell, -0.6, gz0 + cell],
                    [gx0, -0.6, gz0 + cell],
                ],
                up,
                [0.32, 0.44, 0.27],
                zero,
                0.0,
            );
        }
    }
    walls = [
        [0.62, 0.66, 0.60],
        [0.70, 0.76, 0.84],
        [0.88, 0.82, 0.64],
        [0.66, 0.80, 0.68],
        [0.80, 0.70, 0.86],
        [0.86, 0.74, 0.64],
        [0.64, 0.76, 0.82],
    ];
    wall_brick = [0.84, 0.58, 0.46];
    for row in range(ROWS) {
        for col in range(COLS) {
            x = float(col * TILE);
            z = float(row * TILE);
            x1 = x + float(TILE);
            z1 = z + float(TILE);
            b = chunks[(row // 5) * 6 + col // 5];
            if g.is_road(col, row) {
                shade = 0.22 + float(tile_hash(col, row, g.seed, 5) % 5) * 0.006;
                quad(
                    l,
                    [[x, 0.0, z], [x1, 0.0, z], [x1, 0.0, z1], [x, 0.0, z1]],
                    up,
                    [shade, shade + 0.01, shade + 0.03],
                    zero,
                    0.0,
                );
                continue;
            }
            h = tile_hash(col, row, g.seed, 0) % 7;
            if h == 3 {
                add_box(l, x, 0.0, z, x1, 1.6, z1, [0.62, 0.62, 0.60], [0.36, 0.58, 0.30], False);
                tx = x + 10.0 + float(tile_hash(col, row, g.seed, 2) % 12);
                tz = z + 10.0 + float(tile_hash(col, row, g.seed, 3) % 12);
                add_box(
                    b,
                    tx - 1.5,
                    1.6,
                    tz - 1.5,
                    tx + 1.5,
                    9.0,
                    tz + 1.5,
                    [0.42, 0.30, 0.20],
                    [0.42, 0.30, 0.20],
                    False,
                );
                add_box(
                    b,
                    tx - 7.0,
                    8.0,
                    tz - 7.0,
                    tx + 7.0,
                    16.0,
                    tz + 7.0,
                    [0.22, 0.48, 0.24],
                    [0.28, 0.56, 0.28],
                    False,
                );
                add_box(
                    b,
                    tx - 4.5,
                    16.0,
                    tz - 4.5,
                    tx + 4.5,
                    21.0,
                    tz + 4.5,
                    [0.24, 0.52, 0.26],
                    [0.30, 0.60, 0.30],
                    False,
                );
                continue;
            }
            add_box(l, x, 0.0, z, x1, 1.6, z1, [0.60, 0.60, 0.58], [0.71, 0.70, 0.67], False);
            inset = 2.5 + float(tile_hash(col, row, g.seed, 1) % 3);
            cx = float(COLS) / 2.0 - float(col);
            cz = float(ROWS) / 2.0 - float(row);
            centre = max(0.0, 1.0 - Math.sqrt(cx * cx + cz * cz) / 14.0);
            hgt = 18.0 + float(tile_hash(col, row, g.seed, 4) % 40) + centre * 45.0;
            side = walls[h];
            if h == 5 {
                side = wall_brick;
            }
            roof = [side[0] * 0.55 + 0.12, side[1] * 0.55 + 0.12, side[2] * 0.55 + 0.12];
            add_box(b, x + inset, 1.6, z + inset, x1 - inset, hgt, z1 - inset, side, roof, True);
            add_box(
                b,
                x + inset - 0.6,
                hgt,
                z + inset - 0.6,
                x1 - inset + 0.6,
                hgt + 1.4,
                z1 - inset + 0.6,
                [0.55, 0.55, 0.56],
                [0.60, 0.60, 0.61],
                False,
            );
            if tile_hash(col, row, g.seed, 6) % 3 == 0 {
                bx = x + inset + 4.0 + float(tile_hash(col, row, g.seed, 7) % 6);
                bz = z + inset + 4.0 + float(tile_hash(col, row, g.seed, 8) % 6);
                add_box(
                    b,
                    bx,
                    hgt,
                    bz,
                    bx + 8.0,
                    hgt + 5.0,
                    bz + 6.0,
                    [0.72, 0.72, 0.74],
                    [0.80, 0.80, 0.82],
                    False,
                );
            }
        }
    }
    mark = [0.94, 0.86, 0.42];
    for row in range(ROWS) {
        for col in range(COLS) {
            if g.is_road(col, row)
                and g.is_road(col + 1, row)
                and not g.is_road(col, row - 1)
                and not g.is_road(col + 1, row - 1)
                and g.is_road(col, row + 1)
                and g.is_road(col + 1, row + 1)
                and not g.is_road(col, row + 2)
                and not g.is_road(col + 1, row + 2)
            {
                lz = float((row + 1) * TILE);
                for k in range(3) {
                    a = float(col * TILE + k * 20 + 2);
                    quad(
                        l,
                        [
                            [a, 0.2, lz - 1.0],
                            [a + 10.0, 0.2, lz - 1.0],
                            [a + 10.0, 0.2, lz + 1.0],
                            [a, 0.2, lz + 1.0],
                        ],
                        up,
                        mark,
                        zero,
                        0.0,
                    );
                }
            }
            if g.is_road(col, row)
                and g.is_road(col, row + 1)
                and not g.is_road(col - 1, row)
                and not g.is_road(col - 1, row + 1)
                and g.is_road(col + 1, row)
                and g.is_road(col + 1, row + 1)
                and not g.is_road(col + 2, row)
                and not g.is_road(col + 2, row + 1)
            {
                lx = float((col + 1) * TILE);
                for k in range(3) {
                    a = float(row * TILE + k * 20 + 2);
                    quad(
                        l,
                        [
                            [lx - 1.0, 0.2, a],
                            [lx + 1.0, 0.2, a],
                            [lx + 1.0, 0.2, a + 10.0],
                            [lx - 1.0, 0.2, a + 10.0],
                        ],
                        up,
                        mark,
                        zero,
                        0.0,
                    );
                }
            }
        }
    }
    bar = [0.78, 0.76, 0.70];
    stripe = [0.86, 0.30, 0.24];
    add_box(l, -6.0, -0.6, -6.0, WIDTH + 6.0, 8.0, 0.0, bar, stripe, False);
    add_box(l, -6.0, -0.6, HEIGHT, WIDTH + 6.0, 8.0, HEIGHT + 6.0, bar, stripe, False);
    add_box(l, -6.0, -0.6, 0.0, 0.0, 8.0, HEIGHT, bar, stripe, False);
    add_box(l, WIDTH, -0.6, 0.0, WIDTH + 6.0, 8.0, HEIGHT, bar, stripe, False);
    l.extend(v);
    city_chunks = [];
    chunk_x = [];
    chunk_z = [];
    for k in range(24) {
        if len(chunks[k]) > 0 {
            city_chunks.append(upload(chunks[k]));
            chunk_x.append(float((k % 6) * 5 * TILE) + 80.0);
            chunk_z.append(float((k // 6) * 5 * TILE) + 80.0);
        }
    }
    city_mesh = upload(l);
}

impl build_shapes {
    white = [1.0, 1.0, 1.0];
    v: list[float] = [];
    add_box(v, -0.5, -0.5, -0.5, 0.5, 0.5, 0.5, white, white, False);
    box_mesh = upload(v);
    d: list[float] = [];
    segs = 24;
    for i in range(segs) {
        a0 = Math.PI * 2.0 * float(i) / float(segs);
        a1 = Math.PI * 2.0 * float(i + 1) / float(segs);
        c0 = Math.cos(a0);
        s0 = Math.sin(a0);
        c1 = Math.cos(a1);
        s1 = Math.sin(a1);
        n = [Math.cos((a0 + a1) / 2.0), 0.0, Math.sin((a0 + a1) / 2.0)];
        quad(
            d,
            [[c0, 0.0, s0], [c1, 0.0, s1], [c1, 1.0, s1], [c0, 1.0, s0]],
            n,
            white,
            [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
            0.0,
        );
        vert(d, 0.0, 1.0, 0.0, [0.0, 1.0, 0.0], white, 0.0, 0.0, 0.0);
        vert(d, c0, 1.0, s0, [0.0, 1.0, 0.0], white, 0.0, 0.0, 0.0);
        vert(d, c1, 1.0, s1, [0.0, 1.0, 0.0], white, 0.0, 0.0, 0.0);
    }
    disc_mesh = upload(d);
    a: list[float] = [];
    pts = [[1.0, 0.0], [-0.6, -0.7], [-0.25, 0.0], [-0.6, 0.7]];
    for y in [0.15, -0.15] {
        n = [0.0, 1.0 if y > 0.0 else -1.0, 0.0];
        for tri in [[0, 1, 2], [0, 2, 3]] {
            for k in tri {
                vert(a, pts[k][0], y, pts[k][1], n, white, 0.0, 0.0, 0.0);
            }
        }
    }
    for i in range(4) {
        p = pts[i];
        q = pts[(i + 1) % 4];
        ex = q[0] - p[0];
        ez = q[1] - p[1];
        ln = Math.sqrt(ex * ex + ez * ez);
        n = [ez / ln, 0.0, -ex / ln];
        quad(
            a,
            [[p[0], -0.15, p[1]], [q[0], -0.15, q[1]], [q[0], 0.15, q[1]], [p[0], 0.15, p[1]]],
            n,
            white,
            [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
            0.0,
        );
    }
    arrow_mesh = upload(a);
}

impl make_wall_texture -> any {
    cv = js_global("document").createElement("canvas");
    cv.width = 64;
    cv.height = 64;
    c = cv.getContext("2d");
    c.fillStyle = "#e4e0d8";
    c.fillRect(0, 0, 64, 64);
    glass = ["#34465a", "#3e5670", "#2c3a4a", "#e9dca2", "#5d7e9e", "#34465a"];
    for cy in range(4) {
        c.fillStyle = "#c9c4ba";
        c.fillRect(0, cy * 16 + 14, 64, 2);
        for cx in range(4) {
            k = (cx * 7 + cy * 13 + cx * cy * 5) % len(glass);
            c.fillStyle = glass[k];
            c.fillRect(cx * 16 + 3, cy * 16 + 3, 10, 9);
            c.fillStyle = "rgba(255,255,255,0.22)";
            c.fillRect(cx * 16 + 3, cy * 16 + 3, 10, 2);
        }
    }
    t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, cv);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.REPEAT);
    return t;
}

impl perspective(fovy: float, aspect: float, near: float, far: float) -> list[float] {
    f = 1.0 / Math.tan(fovy / 2.0);
    nf = 1.0 / (near - far);
    return [
        f / aspect,
        0.0,
        0.0,
        0.0,
        0.0,
        f,
        0.0,
        0.0,
        0.0,
        0.0,
        (far + near) * nf,
        -1.0,
        0.0,
        0.0,
        2.0 * far * near * nf,
        0.0,
    ];
}

impl look_at(ex: float, ey: float, ez: float, cx: float, cy: float, cz: float) -> list[float] {
    zx = ex - cx;
    zy = ey - cy;
    zz = ez - cz;
    zl = Math.sqrt(zx * zx + zy * zy + zz * zz);
    zx /= zl;
    zy /= zl;
    zz /= zl;
    xx = zz;
    xy = 0.0;
    xz = -zx;
    xl = Math.sqrt(xx * xx + xz * xz);
    if xl < 0.000001 {
        xx = 1.0;
        xz = 0.0;
        xl = 1.0;
    }
    xx /= xl;
    xz /= xl;
    yx = zy * xz - zz * xy;
    yy = zz * xx - zx * xz;
    yz = zx * xy - zy * xx;
    return [
        xx,
        yx,
        zx,
        0.0,
        xy,
        yy,
        zy,
        0.0,
        xz,
        yz,
        zz,
        0.0,
        -(xx * ex + xy * ey + xz * ez),
        -(yx * ex + yy * ey + yz * ez),
        -(zx * ex + zy * ey + zz * ez),
        1.0,
    ];
}

impl mul(a: list[float], b: list[float]) -> list[float] {
    out: list[float] = [];
    for c in range(4) {
        for r in range(4) {
            out.append(
                a[r] * b[c * 4]
                    + a[4 + r] * b[c * 4 + 1]
                    + a[8 + r] * b[c * 4 + 2]
                    + a[12 + r] * b[c * 4 + 3],
            );
        }
    }
    return out;
}

impl placed(
    x: float, y: float, z: float, ang: float, sx: float, sy: float, sz: float
) -> list[float] {
    ca = Math.cos(ang);
    sa = Math.sin(ang);
    return [
        ca * sx,
        0.0,
        sa * sx,
        0.0,
        0.0,
        sy,
        0.0,
        0.0,
        -sa * sz,
        0.0,
        ca * sz,
        0.0,
        x,
        y,
        z,
        1.0,
    ];
}

impl draw_mesh(
    m: Mesh,
    model: list[float],
    sx: float,
    sy: float,
    sz: float,
    tint: list[float],
    emit: list[float],
    alpha: float,
) {
    if bound_buf is None or bound_buf != m.buf {
        gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
        bound_buf = m.buf;
        gl.vertexAttribPointer(attr["aPos"], 3, gl.FLOAT, False, 48, 0);
        gl.vertexAttribPointer(attr["aNor"], 3, gl.FLOAT, False, 48, 12);
        gl.vertexAttribPointer(attr["aCol"], 3, gl.FLOAT, False, 48, 24);
        gl.vertexAttribPointer(attr["aUvw"], 3, gl.FLOAT, False, 48, 36);
    }
    gl.uniformMatrix4fv(uni["uModel"], False, new(float_array, js_array(model)));
    gl.uniform3f(uni["uScale"], sx, sy, sz);
    gl.uniform3f(uni["uTint"], tint[0], tint[1], tint[2]);
    gl.uniform3f(uni["uEmit"], emit[0], emit[1], emit[2]);
    gl.uniform1f(uni["uAlpha"], alpha);
    gl.drawArrays(gl.TRIANGLES, 0, m.count);
}

impl part(
    x: float,
    z: float,
    ang: float,
    ox: float,
    oy: float,
    oz: float,
    sx: float,
    sy: float,
    sz: float,
    col: list[float],
    emit: list[float],
    alpha: float,
) {
    ca = Math.cos(ang);
    sa = Math.sin(ang);
    wx = x + ox * ca - oz * sa;
    wz = z + ox * sa + oz * ca;
    draw_mesh(box_mesh, placed(wx, oy, wz, ang, sx, sy, sz), sx, sy, sz, col, emit, alpha);
}

impl draw_car(x: float, z: float, ang: float, body: list[float], police: bool, lights: int) {
    none = [0.0, 0.0, 0.0];
    tyre = [0.08, 0.08, 0.09];
    for ox in [-7.5, 7.5] {
        for oz in [-6.4, 6.4] {
            part(x, z, ang, ox, 3.0, oz, 6.0, 6.0, 2.6, tyre, none, 1.0);
        }
    }
    part(x, z, ang, 0.0, 5.6, 0.0, 24.0, 5.2, 13.0, body, none, 1.0);
    if police {
        part(x, z, ang, -0.5, 5.8, 0.0, 9.0, 3.4, 13.3, [0.95, 0.95, 0.95], none, 1.0);
    } else {
        part(
            x,
            z,
            ang,
            8.0,
            8.3,
            0.0,
            7.0,
            0.4,
            9.0,
            [body[0] * 0.8, body[1] * 0.8, body[2] * 0.8],
            none,
            1.0,
        );
    }
    part(x, z, ang, -1.5, 10.4, 0.0, 12.0, 4.4, 11.2, [0.13, 0.17, 0.23], none, 1.0);
    roof = [0.95, 0.95, 0.95] if police else [body[0] * 0.92, body[1] * 0.92, body[2] * 0.92];
    part(x, z, ang, -2.0, 12.9, 0.0, 10.0, 1.2, 11.6, roof, none, 1.0);
    for oz in [-4.4, 4.4] {
        part(x, z, ang, 12.1, 6.2, oz, 0.6, 2.0, 3.2, [1.0, 0.96, 0.76], [0.55, 0.52, 0.34], 1.0);
        part(x, z, ang, -12.1, 6.2, oz, 0.6, 2.0, 3.2, [0.85, 0.10, 0.10], [0.35, 0.02, 0.02], 1.0);
    }
    if police {
        red_on = lights == 1;
        blue_on = lights == 2;
        part(
            x,
            z,
            ang,
            -2.0,
            14.3,
            -2.6,
            3.2,
            1.8,
            4.6,
            [0.95, 0.15, 0.15],
            [0.9, 0.1, 0.1] if red_on else none,
            1.0,
        );
        part(
            x,
            z,
            ang,
            -2.0,
            14.3,
            2.6,
            3.2,
            1.8,
            4.6,
            [0.15, 0.35, 0.95],
            [0.1, 0.3, 1.0] if blue_on else none,
            1.0,
        );
    }
}

impl draw_marker(x: float, z: float, col: list[float], clock: float, is_pickup: bool) {
    none = [0.0, 0.0, 0.0];
    glow = [col[0] * 0.3, col[1] * 0.3, col[2] * 0.3];
    r = 15.0 + 3.0 * Math.sin(clock * 5.0);
    draw_mesh(disc_mesh, placed(x, 0.0, z, 0.0, r, 0.5, r), r, 0.5, r, col, glow, 1.0);
    inner = [col[0] * 0.45, col[1] * 0.45, col[2] * 0.45];
    draw_mesh(
        disc_mesh, placed(x, 0.0, z, 0.0, 10.0, 0.8, 10.0), 10.0, 0.8, 10.0, inner, none, 1.0
    );
    if is_pickup {
        y = 13.0 + 2.5 * Math.sin(clock * 3.0);
        a = clock * 1.4;
        part(x, z, a, 0.0, y, 0.0, 10.0, 10.0, 10.0, [0.80, 0.60, 0.32], [0.10, 0.07, 0.02], 1.0);
        part(x, z, a, 0.0, y, 0.0, 10.4, 10.4, 2.6, col, glow, 1.0);
        part(x, z, a, 0.0, y, 0.0, 2.6, 10.4, 10.4, col, glow, 1.0);
    } else {
        part(x, z, 0.0, 0.0, 16.0, 0.0, 1.6, 32.0, 1.6, [0.85, 0.85, 0.88], none, 1.0);
        wave = 0.25 * Math.sin(clock * 4.0);
        part(x, z, wave, 6.0, 27.0, 0.0, 11.0, 7.0, 0.8, col, glow, 1.0);
        a = clock * 2.0;
        part(x, z, a, 0.0, 34.0, 0.0, 4.0, 4.0, 4.0, col, glow, 1.0);
    }
}

impl draw_shadow(x: float, z: float, ang: float) {
    part(x, z, ang, 0.0, 0.3, 0.0, 27.0, 0.2, 17.0, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], 0.35);
}

impl update_camera(cam: Cam, g: Game, dt: float, snap: bool) {
    if snap {
        cam.heading = g.angle;
    } else {
        d = g.angle - cam.heading;
        d = Math.atan2(Math.sin(d), Math.cos(d));
        k = 1.0 - Math.exp(-CAM_TURN * dt);
        cam.heading = cam.heading + d * k;
    }
    ch = Math.cos(cam.heading);
    sh = Math.sin(cam.heading);
    cam.x = g.x - ch * CAM_BACK;
    cam.y = CAM_HEIGHT;
    cam.z = g.y - sh * CAM_BACK;
    cam.lx = g.x + ch * CAM_AHEAD;
    cam.ly = 0.0;
    cam.lz = g.y + sh * CAM_AHEAD;
}

impl render(
    g: Game, cam: Cam, clock: float, hud: any, hud_dirty: bool, hud_frac: float, show_car: bool
) {
    if gl is None {
        return;
    }
    fog = [0.70, 0.78, 0.88];
    none = [0.0, 0.0, 0.0];
    white = [1.0, 1.0, 1.0];
    gl.viewport(0, 0, 960, 640);
    gl.clearColor(fog[0], fog[1], fog[2], 1.0);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.depthMask(True);
    gl.disable(gl.BLEND);
    gl.disable(gl.CULL_FACE);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(prog);
    for name in ["aPos", "aNor", "aCol", "aUvw"] {
        if attr[name] >= 0 {
            gl.enableVertexAttribArray(attr[name]);
        }
    }
    bound_buf = None;
    proj = perspective(FOV, WIDTH / HEIGHT, 4.0, 3200.0);
    view = look_at(cam.x, cam.y, cam.z, cam.lx, cam.ly, cam.lz);
    vp = mul(proj, view);
    gl.uniformMatrix4fv(uni["uVP"], False, new(float_array, js_array(vp)));
    sl = Math.sqrt(0.45 * 0.45 + 0.8 * 0.8 + 0.3 * 0.3);
    gl.uniform3f(uni["uSun"], 0.45 / sl, 0.8 / sl, 0.3 / sl);
    gl.uniform3f(uni["uEye"], cam.x, cam.y, cam.z);
    gl.uniform3f(uni["uFog"], fog[0], fog[1], fog[2]);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, wall_tex);
    gl.uniform1i(uni["uTex"], 0);
    if city_mesh.buf is not None {
        gl.enable(gl.CULL_FACE);
        gl.frontFace(gl.CW);
        gl.cullFace(gl.BACK);
        order: list[int] = [];
        dist: list[float] = [];
        for k in range(len(city_chunks)) {
            dx = chunk_x[k] - cam.x;
            dz = chunk_z[k] - cam.z;
            d = dx * dx + dz * dz;
            i = len(order);
            order.append(k);
            dist.append(d);
            while i > 0 and dist[i - 1] > d {
                order[i] = order[i - 1];
                dist[i] = dist[i - 1];
                i -= 1;
            }
            order[i] = k;
            dist[i] = d;
        }
        for k in order {
            draw_mesh(city_chunks[k], ident, 1.0, 1.0, 1.0, white, none, 1.0);
        }
        draw_mesh(city_mesh, ident, 1.0, 1.0, 1.0, white, none, 1.0);
        gl.disable(gl.CULL_FACE);
    }
    pickup_col = [0.98, 0.78, 0.18];
    target_col = [0.22, 0.82, 0.42];
    pk = g.pickup;
    tg = g.target;
    if pk is not None {
        draw_marker(pk.x, pk.y, pickup_col, clock, True);
    }
    if tg is not None {
        draw_marker(tg.x, tg.y, target_col, clock, False);
    }
    lights = 0;
    if g.chasing {
        lights = 1 if int(clock * 8.0) % 2 == 0 else 2;
    }
    for p in g.police {
        draw_car(p.x, p.y, p.angle, [0.12, 0.20, 0.58], True, lights);
    }
    if show_car {
        draw_car(g.x, g.y, g.angle, [0.86, 0.20, 0.16], False, 0);
        if pk is None and tg is not None {
            part(
                g.x,
                g.y,
                g.angle,
                -2.0,
                16.0,
                0.0,
                7.0,
                5.0,
                7.0,
                [0.80, 0.60, 0.32],
                [0.08, 0.05, 0.0],
                1.0,
            );
        }
    }
    goal = pk if pk is not None else tg;
    if goal is not None and g.running and not g.over {
        gx = goal.x - g.x;
        gz = goal.y - g.y;
        if gx * gx + gz * gz > 60.0 * 60.0 {
            col = pickup_col if pk is not None else target_col;
            ga = Math.atan2(gz, gx);
            ay = 27.0 + 1.5 * Math.sin(clock * 4.0);
            draw_mesh(
                arrow_mesh,
                placed(g.x, ay, g.y, ga, 10.0, 10.0, 10.0),
                10.0,
                10.0,
                10.0,
                col,
                [col[0] * 0.35, col[1] * 0.35, col[2] * 0.35],
                1.0,
            );
        }
    }
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(False);
    for p in g.police {
        draw_shadow(p.x, p.y, p.angle);
    }
    if show_car {
        draw_shadow(g.x, g.y, g.angle);
    }
    if pk is not None {
        part(pk.x, pk.y, 0.0, 0.0, 130.0, 0.0, 7.0, 260.0, 7.0, pickup_col, [0.5, 0.4, 0.1], 0.22);
    }
    if tg is not None {
        part(tg.x, tg.y, 0.0, 0.0, 130.0, 0.0, 7.0, 260.0, 7.0, target_col, [0.1, 0.4, 0.2], 0.22);
    }
    for name in ["aPos", "aNor", "aCol", "aUvw"] {
        if attr[name] >= 0 {
            gl.disableVertexAttribArray(attr[name]);
        }
    }
    gl.disable(gl.DEPTH_TEST);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.useProgram(hud_prog);
    gl.bindBuffer(gl.ARRAY_BUFFER, hud_quad);
    bound_buf = None;
    gl.enableVertexAttribArray(hud_attr);
    gl.vertexAttribPointer(hud_attr, 2, gl.FLOAT, False, 0, 0);
    gl.bindTexture(gl.TEXTURE_2D, hud_tex);
    if hud_dirty and hud is not None {
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, hud);
    }
    gl.uniform1i(hud_uni["uHud"], 0);
    gl.uniform1f(hud_uni["uFrac"], hud_frac);
    gl.drawArrays(gl.TRIANGLES, 0, 6);
    gl.disableVertexAttribArray(hud_attr);
    gl.depthMask(True);
}
