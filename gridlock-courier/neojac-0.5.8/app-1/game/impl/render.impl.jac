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
    vFog = clamp((length(w.xyz - uEye) - 330.0) / 600.0, 0.0, 1.0);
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
    ccols = (COLS + CHUNK - 1) // CHUNK;
    crows = (ROWS + CHUNK - 1) // CHUNK;
    chunks: list[list[float]] = [];
    for k in range(ccols * crows) {
        chunks.append([]);
    }
    cell = 256.0;
    for gzi in range(-6, int(WORLD_H / cell) + 6) {
        for gxi in range(-6, int(WORLD_W / cell) + 6) {
            gx0 = float(gxi) * cell;
            gz0 = float(gzi) * cell;
            if gx0 >= 0.0 and gx0 + cell <= WORLD_W and gz0 >= 0.0 and gz0 + cell <= WORLD_H {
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
    water_col = [0.16, 0.36, 0.52];
    deck = [0.46, 0.42, 0.38];
    rail = [0.80, 0.78, 0.72];
    centres = [[0.3, 0.3], [0.72, 0.62], [0.25, 0.8]];
    shop_tiles: dict[str, str] = {};
    for st in g.stores + [g.station] {
        if st.col >= 0 {
            shop_tiles[f"{st.col},{st.row}"] = st.kind;
        }
    }
    for row in range(ROWS) {
        for col in range(COLS) {
            x = float(col * TILE);
            z = float(row * TILE);
            x1 = x + float(TILE);
            z1 = z + float(TILE);
            b = chunks[(row // CHUNK) * ccols + col // CHUNK];
            t = g.tile_at(col, row);
            if t == T_WATER {
                ripple = float(tile_hash(col, row, g.seed, 9) % 5) * 0.008;
                quad(
                    b,
                    [[x, -WATER_Y, z], [x1, -WATER_Y, z], [x1, -WATER_Y, z1], [x, -WATER_Y, z1]],
                    up,
                    [water_col[0] + ripple, water_col[1] + ripple, water_col[2] + ripple],
                    zero,
                    0.0,
                );
                continue;
            }
            if t == T_BRIDGE {
                add_box(b, x, -2.4, z, x1, 0.0, z1, [0.50, 0.47, 0.44], deck, False);
                if g.tile_at(col, row - 1) == T_WATER {
                    add_box(b, x, -WATER_Y, z - 1.6, x1, 4.0, z, rail, rail, False);
                }
                if g.tile_at(col, row + 1) == T_WATER {
                    add_box(b, x, -WATER_Y, z1, x1, 4.0, z1 + 1.6, rail, rail, False);
                }
                if g.tile_at(col - 1, row) == T_WATER {
                    add_box(b, x - 1.6, -WATER_Y, z, x, 4.0, z1, rail, rail, False);
                }
                if g.tile_at(col + 1, row) == T_WATER {
                    add_box(b, x1, -WATER_Y, z, x1 + 1.6, 4.0, z1, rail, rail, False);
                }
                if (col + row) % 3 == 0 {
                    add_box(
                        b,
                        x + 12.0,
                        -WATER_Y,
                        z + 12.0,
                        x1 - 12.0,
                        -2.4,
                        z1 - 12.0,
                        [0.55, 0.53, 0.50],
                        [0.55, 0.53, 0.50],
                        False,
                    );
                }
                continue;
            }
            if t == T_ROAD {
                shade = 0.22 + float(tile_hash(col, row, g.seed, 5) % 5) * 0.006;
                quad(
                    b,
                    [[x, 0.0, z], [x1, 0.0, z], [x1, 0.0, z1], [x, 0.0, z1]],
                    up,
                    [shade, shade + 0.01, shade + 0.03],
                    zero,
                    0.0,
                );
                continue;
            }
            wet = False;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                if g.tile_at(col + dc, row + dr) == T_WATER {
                    wet = True;
                }
            }
            base = -WATER_Y if wet else 0.0;
            h = tile_hash(col, row, g.seed, 0) % 7;
            if (h == 3 or wet) and shop_tiles.get(f"{col},{row}", "") == "" {
                add_box(b, x, base, z, x1, 1.6, z1, [0.62, 0.62, 0.60], [0.36, 0.58, 0.30], False);
                if wet and tile_hash(col, row, g.seed, 10) % 3 != 0 {
                    continue;
                }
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
            add_box(b, x, 0.0, z, x1, 1.6, z1, [0.60, 0.60, 0.58], [0.71, 0.70, 0.67], False);
            inset = 2.5 + float(tile_hash(col, row, g.seed, 1) % 3);
            if shop_tiles.get(f"{col},{row}", "") != "" {
                is_police = shop_tiles[f"{col},{row}"] == "police";
                wall = [0.86, 0.88, 0.92] if is_police else [0.30, 0.28, 0.30];
                trim = [0.16, 0.30, 0.78] if is_police else [0.95, 0.45, 0.10];
                sh = 30.0 if is_police else 20.0;
                add_box(
                    b,
                    x + 2.0,
                    1.6,
                    z + 2.0,
                    x1 - 2.0,
                    sh,
                    z1 - 2.0,
                    wall,
                    [0.40, 0.42, 0.46],
                    False,
                );
                add_box(b, x + 1.4, sh, z + 1.4, x1 - 1.4, sh + 1.6, z1 - 1.4, trim, trim, False);
                add_box(
                    b,
                    x1 - 2.0,
                    1.6,
                    z + 9.0,
                    x1 - 1.2,
                    11.0,
                    z1 - 9.0,
                    [0.12, 0.14, 0.18],
                    [0.12, 0.14, 0.18],
                    False,
                );
                add_box(b, x1 - 2.0, 12.0, z + 3.0, x1 + 4.0, 13.0, z1 - 3.0, trim, trim, False);
                add_box(
                    b,
                    x1 - 1.6,
                    14.5,
                    z + 5.0,
                    x1 + 0.2,
                    19.5 if not is_police else 22.0,
                    z1 - 5.0,
                    trim,
                    [0.98, 0.98, 0.98],
                    False,
                );
                if is_police {
                    add_box(
                        b,
                        x + 12.0,
                        sh + 1.6,
                        z + 12.0,
                        x1 - 12.0,
                        sh + 4.0,
                        z1 - 12.0,
                        [0.9, 0.15, 0.15],
                        [0.15, 0.3, 0.95],
                        False,
                    );
                }
                continue;
            }
            centre = 0.0;
            for cc in centres {
                cx = (float(COLS) * cc[0] - float(col)) / 12.0;
                cz = (float(ROWS) * cc[1] - float(row)) / 12.0;
                centre = max(centre, 1.0 - Math.sqrt(cx * cx + cz * cz));
            }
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
            b = chunks[(row // CHUNK) * ccols + col // CHUNK];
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
                        b,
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
                        b,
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
    add_box(v, -6.0, -0.6, -6.0, WORLD_W + 6.0, 8.0, 0.0, bar, stripe, False);
    add_box(v, -6.0, -0.6, WORLD_H, WORLD_W + 6.0, 8.0, WORLD_H + 6.0, bar, stripe, False);
    add_box(v, -6.0, -0.6, 0.0, 0.0, 8.0, WORLD_H, bar, stripe, False);
    add_box(v, WORLD_W, -0.6, 0.0, WORLD_W + 6.0, 8.0, WORLD_H, bar, stripe, False);
    city_chunks = [];
    chunk_x = [];
    chunk_z = [];
    span = float(CHUNK * TILE);
    for k in range(ccols * crows) {
        if len(chunks[k]) > 0 {
            city_chunks.append(upload(chunks[k]));
            chunk_x.append(float(k % ccols) * span + span / 2.0);
            chunk_z.append(float(k // ccols) * span + span / 2.0);
        }
    }
    city_mesh = upload(v);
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
    if cam.mode == "first" {
        cam.heading = g.angle;
        ch = Math.cos(g.angle);
        sh = Math.sin(g.angle);
        if g.on_foot {
            ex = g.x + ch * 1.5;
            ez = g.y + sh * 1.5;
            cam.y = 14.5;
            cam.ly = 11.0;
        } else {
            ex = g.x - ch * 0.5 + sh * 3.0;
            ez = g.y - sh * 0.5 - ch * 3.0;
            cam.y = 10.6;
            cam.ly = 7.0;
        }
        cam.x = ex;
        cam.z = ez;
        cam.lx = ex + ch * 100.0;
        cam.lz = ez + sh * 100.0;
        return;
    }
    tb = 64.0 if g.on_foot else CAM_BACK;
    th = 46.0 if g.on_foot else CAM_HEIGHT;
    ta = 18.0 if g.on_foot else CAM_AHEAD;
    if snap {
        cam.back = tb;
        cam.height = th;
        cam.ahead = ta;
    } else {
        kz = 1.0 - Math.exp(-2.5 * dt);
        cam.back += (tb - cam.back) * kz;
        cam.height += (th - cam.height) * kz;
        cam.ahead += (ta - cam.ahead) * kz;
    }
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
    cam.x = g.x - ch * cam.back;
    cam.y = cam.height;
    cam.z = g.y - sh * cam.back;
    cam.lx = g.x + ch * cam.ahead;
    cam.ly = 0.0;
    cam.lz = g.y + sh * cam.ahead;
}

impl camera_distance(cam: Cam, g: Game) -> float {
    cy = 8.0 if g.on_foot else 6.0;
    dx = cam.x - g.x;
    dy = cam.y - cy;
    dz = cam.z - g.y;
    return Math.sqrt(dx * dx + dy * dy + dz * dz);
}

impl in_view(cam: Cam, x: float, z: float) -> bool {
    fx = cam.lx - cam.x;
    fz = cam.lz - cam.z;
    fl = Math.sqrt(fx * fx + fz * fz);
    if fl < 0.0001 {
        return True;
    }
    dx = x - cam.x;
    dz = z - cam.z;
    if dx * dx + dz * dz > DRAW_DIST * DRAW_DIST {
        return False;
    }
    ahead = (dx * fx + dz * fz) / fl;
    side = abs(dx * fz - dz * fx) / fl;
    if ahead < -30.0 {
        return False;
    }
    return side - ahead * 0.85 < 40.0;
}

impl draw_person(x: float, z: float, ang: float, phase: float, moving: bool, carrying: bool) {
    none = [0.0, 0.0, 0.0];
    skin = [0.93, 0.74, 0.58];
    shirt = [0.98, 0.62, 0.12];
    pants = [0.16, 0.22, 0.40];
    sw = Math.sin(phase) * 2.2 if moving else 0.0;
    part(x, z, ang, sw, 3.0, -1.6, 2.2, 6.0, 2.2, pants, none, 1.0);
    part(x, z, ang, -sw, 3.0, 1.6, 2.2, 6.0, 2.2, pants, none, 1.0);
    part(x, z, ang, 0.0, 9.0, 0.0, 3.2, 6.2, 6.0, shirt, none, 1.0);
    if carrying {
        part(x, z, ang, 3.2, 9.0, -3.6, 4.0, 1.8, 1.8, shirt, none, 1.0);
        part(x, z, ang, 3.2, 9.0, 3.6, 4.0, 1.8, 1.8, shirt, none, 1.0);
        part(x, z, ang, 4.6, 9.5, 0.0, 5.0, 5.0, 5.0, [0.80, 0.60, 0.32], [0.08, 0.05, 0.0], 1.0);
    } else {
        part(x, z, ang, -sw * 0.8, 8.8, -3.8, 1.8, 5.6, 1.8, shirt, none, 1.0);
        part(x, z, ang, sw * 0.8, 8.8, 3.8, 1.8, 5.6, 1.8, shirt, none, 1.0);
    }
    part(x, z, ang, 0.0, 13.9, 0.0, 3.4, 3.4, 3.4, skin, none, 1.0);
    part(x, z, ang, -0.4, 15.8, 0.0, 3.8, 0.8, 3.8, [0.25, 0.16, 0.10], none, 1.0);
}

impl draw_hood(x: float, z: float, ang: float, body: list[float]) {
    none = [0.0, 0.0, 0.0];
    part(x, z, ang, 6.0, 5.6, 0.0, 12.0, 5.2, 13.0, body, none, 1.0);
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
    part(x, z, ang, 3.2, 8.2, 0.0, 1.6, 1.0, 12.0, [0.22, 0.20, 0.20], none, 1.0);
    part(x, z, ang, 2.0, 8.4, -3.0, 0.5, 1.2, 2.6, [0.08, 0.08, 0.09], none, 1.0);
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
    near = 0.8 if cam.mode == "first" else 4.0;
    proj = perspective(FOV, WIDTH / HEIGHT, near, DRAW_DIST + 400.0);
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
        fx = cam.lx - cam.x;
        fz = cam.lz - cam.z;
        fl = Math.sqrt(fx * fx + fz * fz);
        if fl < 0.0001 {
            fx = 1.0;
            fz = 0.0;
            fl = 1.0;
        }
        fx /= fl;
        fz /= fl;
        reach = float(CHUNK * TILE) * 0.75 + 40.0;
        for k in range(len(city_chunks)) {
            dx = chunk_x[k] - cam.x;
            dz = chunk_z[k] - cam.z;
            d = dx * dx + dz * dz;
            ahead = dx * fx + dz * fz;
            side = abs(dx * fz - dz * fx);
            if ahead < -reach or d > (DRAW_DIST + reach) * (DRAW_DIST + reach) {
                continue;
            }
            if side - ahead * 0.80 > reach * 1.3 {
                continue;
            }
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
    mine = g.car_id();
    first = cam.mode == "first";
    for car in g.cars {
        if car.id == mine {
            if first {
                draw_hood(car.x, car.y, car.angle, car.color);
            }
            continue;
        }
        if in_view(cam, car.x, car.y) {
            draw_car(car.x, car.y, car.angle, car.color, False, 0);
        }
    }
    if g.on_foot and not first and show_car {
        draw_person(g.x, g.y, g.angle, g.walk_phase, g.speed != 0.0, g.carrying());
    }
    for q in g.people {
        if in_view(cam, q.x, q.y) {
            draw_walker(q.x, q.y, q.angle, q.phase, q.shirt, q.pants);
        }
    }
    for st in g.stores + [g.station] {
        if in_view(cam, st.x, st.y) {
            draw_shop_icon(st.x + 6.0, st.y, st.kind, clock);
        }
    }
    for h in g.helis {
        draw_heli(h.x, h.y, h.angle, clock);
    }
    if show_car and mine >= 0 and not first {
        draw_car(g.x, g.y, g.angle, g.cars[g.car_idx].color, False, 0);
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
            ax = g.x;
            az = g.y;
            asz = 10.0;
            if cam.mode == "first" {
                ax = cam.x + Math.cos(cam.heading) * 45.0;
                az = cam.z + Math.sin(cam.heading) * 45.0;
                ay = cam.y + 9.0 + 0.8 * Math.sin(clock * 4.0);
                asz = 5.0;
            }
            draw_mesh(
                arrow_mesh,
                placed(ax, ay, az, ga, asz, asz, asz),
                asz,
                asz,
                asz,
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
    for car in g.cars {
        if car.id != mine and in_view(cam, car.x, car.y) {
            draw_shadow(car.x, car.y, car.angle);
        }
    }
    if show_car and mine >= 0 and not first {
        draw_shadow(g.x, g.y, g.angle);
    }
    if g.on_foot and not first and show_car {
        part(g.x, g.y, g.angle, 0.0, 0.3, 0.0, 6.0, 0.2, 8.0, none, none, 0.3);
    }
    for h in g.helis {
        part(h.x, h.y, h.angle, 0.0, 0.4, 0.0, 30.0, 0.2, 16.0, none, none, 0.25);
        r = 26.0;
        draw_mesh(
            disc_mesh,
            placed(g.x, 0.5, g.y, 0.0, r, 0.3, r),
            r,
            0.3,
            r,
            [1.0, 1.0, 0.85],
            [0.5, 0.5, 0.4],
            0.18,
        );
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

impl draw_walker(
    x: float, z: float, ang: float, phase: float, shirt: list[float], pants: list[float]
) {
    none = [0.0, 0.0, 0.0];
    skin = [0.88, 0.70, 0.55];
    sw = Math.sin(phase) * 2.2;
    part(x, z, ang, sw, 3.0, -1.5, 2.2, 6.0, 2.0, pants, none, 1.0);
    part(x, z, ang, -sw, 3.0, 1.5, 2.2, 6.0, 2.0, pants, none, 1.0);
    part(x, z, ang, 0.0, 9.0, 0.0, 3.0, 6.0, 5.6, shirt, none, 1.0);
    part(x, z, ang, -sw * 0.8, 8.8, -3.6, 1.8, 5.4, 1.6, shirt, none, 1.0);
    part(x, z, ang, sw * 0.8, 8.8, 3.6, 1.8, 5.4, 1.6, shirt, none, 1.0);
    part(x, z, ang, 0.0, 13.7, 0.0, 3.2, 3.2, 3.2, skin, none, 1.0);
}

impl draw_heli(x: float, z: float, ang: float, clock: float) {
    none = [0.0, 0.0, 0.0];
    body = [0.10, 0.16, 0.42];
    white = [0.92, 0.92, 0.94];
    y = HELI_HEIGHT + 2.0 * Math.sin(clock * 2.0);
    part(x, z, ang, 0.0, y, 0.0, 22.0, 11.0, 11.0, body, none, 1.0);
    part(x, z, ang, 0.0, y - 3.0, 0.0, 22.4, 2.0, 11.4, white, none, 1.0);
    part(x, z, ang, 9.0, y + 1.0, 0.0, 6.0, 7.0, 9.0, [0.30, 0.45, 0.60], [0.05, 0.08, 0.12], 1.0);
    part(x, z, ang, -19.0, y + 2.0, 0.0, 20.0, 3.0, 3.0, body, none, 1.0);
    part(x, z, ang, -28.0, y + 5.0, 0.0, 4.0, 8.0, 1.0, body, none, 1.0);
    for oz in [-5.0, 5.0] {
        part(x, z, ang, 0.0, y - 8.0, oz, 22.0, 1.2, 1.2, [0.2, 0.2, 0.22], none, 1.0);
        part(x, z, ang, 0.0, y - 6.5, oz, 1.2, 3.0, 1.2, [0.2, 0.2, 0.22], none, 1.0);
    }
    part(x, z, ang, 0.0, y + 6.5, 0.0, 2.0, 2.0, 2.0, [0.2, 0.2, 0.22], none, 1.0);
    ra = clock * 26.0;
    part(x, z, ra, 0.0, y + 7.6, 0.0, 52.0, 0.5, 2.6, [0.15, 0.15, 0.16], none, 1.0);
    part(
        x, z, ra + Math.PI / 2.0, 0.0, y + 7.6, 0.0, 52.0, 0.5, 2.6, [0.15, 0.15, 0.16], none, 1.0
    );
    on = int(clock * 6.0) % 2 == 0;
    part(
        x,
        z,
        ang,
        -2.0,
        y + 6.0,
        -4.0,
        2.0,
        1.4,
        2.0,
        [0.95, 0.15, 0.15],
        [0.9, 0.1, 0.1] if on else none,
        1.0,
    );
    part(
        x,
        z,
        ang,
        -2.0,
        y + 6.0,
        4.0,
        2.0,
        1.4,
        2.0,
        [0.15, 0.35, 0.95],
        none if on else [0.1, 0.3, 1.0],
        1.0,
    );
}

impl draw_shop_icon(x: float, z: float, kind: str, clock: float) {
    none = [0.0, 0.0, 0.0];
    y = 30.0 + 2.0 * Math.sin(clock * 3.0);
    a = clock * 1.6;
    if kind == "weapons" {
        col = [0.95, 0.45, 0.10];
        glow = [0.35, 0.15, 0.02];
        part(
            x, z, a, 2.0, y + 2.0, 0.0, 14.0, 3.6, 3.0, [0.20, 0.20, 0.22], [0.05, 0.05, 0.05], 1.0
        );
        part(x, z, a, -4.0, y - 2.5, 0.0, 3.6, 7.0, 3.0, col, glow, 1.0);
        part(x, z, a, 0.0, y - 1.0, 0.0, 2.0, 2.0, 1.0, [0.20, 0.20, 0.22], none, 1.0);
    } else {
        col = [0.20, 0.40, 0.95];
        part(x, z, a, 0.0, y, 0.0, 7.0, 7.0, 7.0, col, [0.08, 0.15, 0.4], 1.0);
        part(x, z, a, 0.0, y, 0.0, 9.0, 2.0, 2.0, [0.95, 0.95, 0.95], [0.3, 0.3, 0.3], 1.0);
    }
    draw_mesh(
        disc_mesh,
        placed(x, 0.0, z, 0.0, 8.0, 0.7, 8.0),
        8.0,
        0.7,
        8.0,
        [0.95, 0.45, 0.10] if kind == "weapons" else [0.2, 0.4, 0.95],
        none,
        1.0,
    );
}
