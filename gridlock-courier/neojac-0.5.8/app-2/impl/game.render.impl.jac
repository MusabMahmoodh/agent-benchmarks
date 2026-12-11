impl block_rgb(kind: int) -> list[float] {
    colors = [
        "#8d99ae",
        "#b5838d",
        "#6d6875",
        "#a68a64",
        "#7f5539",
        "#5e6472",
        "#9a8c98",
    ];
    return hex_rgb(colors[kind % len(colors)]);
}

impl hex_rgb(text: str) -> list[float] {
    v = int(parseInt(text[1:], 16));
    return [((v >> 16) & 255) / 255.0, ((v >> 8) & 255) / 255.0, (v & 255) / 255.0];
}

impl add_face(out: list[float], p: list[float], n: list[float], col: list[float], mat: float) {
    ux = p[3] - p[0];
    uy = p[4] - p[1];
    uz = p[5] - p[2];
    vx = p[6] - p[0];
    vy = p[7] - p[1];
    vz = p[8] - p[2];
    facing = (uy * vz - uz * vy) * n[0] + (uz * vx - ux * vz) * n[1] + (ux * vy - uy * vx) * n[2];
    order = [0, 1, 2, 0, 2, 3] if facing >= 0.0 else [0, 2, 1, 0, 3, 2];
    for k in order {
        out.extend(
            [p[k * 3], p[k * 3 + 1], p[k * 3 + 2], n[0], n[1], n[2], col[0], col[1], col[2], mat],
        );
    }
}

impl add_box(
    out: list[float],
    x0: float,
    y0: float,
    z0: float,
    x1: float,
    y1: float,
    z1: float,
    side: list[float],
    top: list[float],
    mat: float
) {
    add_face(out, [x0, y1, z0, x1, y1, z0, x1, y1, z1, x0, y1, z1], [0.0, 1.0, 0.0], top, 0.0);
    add_face(out, [x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1], [0.0, 0.0, 1.0], side, mat);
    add_face(out, [x0, y0, z0, x1, y0, z0, x1, y1, z0, x0, y1, z0], [0.0, 0.0, -1.0], side, mat);
    add_face(out, [x1, y0, z0, x1, y0, z1, x1, y1, z1, x1, y1, z0], [1.0, 0.0, 0.0], side, mat);
    add_face(out, [x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0], [-1.0, 0.0, 0.0], side, mat);
}

impl build_city_mesh(w: World) -> list[list[float]] {
    out: list[float] = [];
    chunks: list[list[float]] = [];
    for k in range(CHUNK_COLS * CHUNK_ROWS) {
        chunks.append([]);
    }
    up = [0.0, 1.0, 0.0];
    rng = Rng(s=mix_seed(w.seed + 4241));
    grass = hex_rgb("#55704a");
    for (gx0, gz0, gx1, gz1) in [
        (-900.0, -900.0, WIDTH + 900.0, 0.0),
        (-900.0, HEIGHT, WIDTH + 900.0, HEIGHT + 900.0),
        (-900.0, 0.0, 0.0, HEIGHT),
        (WIDTH, 0.0, WIDTH + 900.0, HEIGHT),
    ] {
        add_face(out, [gx0, -0.4, gz0, gx1, -0.4, gz0, gx1, -0.4, gz1, gx0, -0.4, gz1], up, grass, 0.0);
    }
    asphalt = hex_rgb("#3a3d42");
    water = hex_rgb("#2e6da4");
    bank = hex_rgb("#8a8478");
    deck = hex_rgb("#55585f");
    deck_side = hex_rgb("#9a9488");
    bridge_rail = hex_rgb("#d9d4c7");
    rail = hex_rgb("#c8553d");
    rail_top = hex_rgb("#e9d8a6");
    add_box(out, -5.0, 0.0, -5.0, WIDTH + 5.0, 6.0, 0.0, rail, rail_top, 0.0);
    add_box(out, -5.0, 0.0, HEIGHT, WIDTH + 5.0, 6.0, HEIGHT + 5.0, rail, rail_top, 0.0);
    add_box(out, -5.0, 0.0, 0.0, 0.0, 6.0, HEIGHT, rail, rail_top, 0.0);
    add_box(out, WIDTH, 0.0, 0.0, WIDTH + 5.0, 6.0, HEIGHT, rail, rail_top, 0.0);
    walk = hex_rgb("#b9b4a8");
    walk_top = hex_rgb("#c9c4b8");
    park = hex_rgb("#4f7d3a");
    trunk = hex_rgb("#6b4f2a");
    leaves = hex_rgb("#2f5d2a");
    leaves_top = hex_rgb("#3d7335");
    roof_box = hex_rgb("#d6d3cc");
    t = TILE * 1.0;
    for r in range(ROWS) {
        for c in range(COLS) {
            i = r * COLS + c;
            x = c * t;
            z = r * t;
            part = chunks[(r // CHUNK) * CHUNK_COLS + c // CHUNK];
            if w.grid[i] == WATER {
                add_face(part, [x, -3.0, z, x + t, -3.0, z, x + t, -3.0, z + t, x, -3.0, z + t], up, water, 0.0);
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    nc = c + dc;
                    nr = r + dr;
                    if nc >= 0 and nr >= 0 and nc < COLS and nr < ROWS and w.grid[nr * COLS + nc] == WATER {
                        continue;
                    }
                    ex = x + t if dc == 1 else x;
                    ez = z + t if dr == 1 else z;
                    if dc != 0 {
                        add_face(part, [ex, -3.0, z, ex, -3.0, z + t, ex, 0.0, z + t, ex, 0.0, z], [-dc * 1.0, 0.0, 0.0], bank, 0.0);
                    } else {
                        add_face(part, [x, -3.0, ez, x + t, -3.0, ez, x + t, 0.0, ez, x, 0.0, ez], [0.0, 0.0, -dr * 1.0], bank, 0.0);
                    }
                }
                continue;
            }
            if w.grid[i] == 0 and w.bridge[i] {
                wet = [False, False, False, False];
                k = 0;
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    nc = c + dc;
                    nr = r + dr;
                    wet[k] = nc >= 0 and nr >= 0 and nc < COLS and nr < ROWS and w.grid[nr * COLS + nc] == WATER;
                    k = k + 1;
                }
                ov = 8.0;
                bx0 = x - (ov if wet[1] else 0.0);
                bx1 = x + t + (ov if wet[0] else 0.0);
                bz0 = z - (ov if wet[3] else 0.0);
                bz1 = z + t + (ov if wet[2] else 0.0);
                add_box(part, bx0, -1.6, bz0, bx1, 0.25, bz1, deck_side, deck, 0.0);
                if wet[0] {
                    add_box(part, bx1 - 1.5, 0.25, bz0, bx1, 4.0, bz1, bridge_rail, bridge_rail, 0.0);
                }
                if wet[1] {
                    add_box(part, bx0, 0.25, bz0, bx0 + 1.5, 4.0, bz1, bridge_rail, bridge_rail, 0.0);
                }
                if wet[2] {
                    add_box(part, bx0, 0.25, bz1 - 1.5, bx1, 4.0, bz1, bridge_rail, bridge_rail, 0.0);
                }
                if wet[3] {
                    add_box(part, bx0, 0.25, bz0, bx1, 4.0, bz0 + 1.5, bridge_rail, bridge_rail, 0.0);
                }
                if (wet[2] or wet[3]) and c % 2 == 0 {
                    add_box(part, x + 13.0, -3.0, z + 4.0, x + 19.0, -1.6, z + t - 4.0, deck_side, deck_side, 0.0);
                }
                if (wet[0] or wet[1]) and r % 2 == 0 {
                    add_box(part, x + 4.0, -3.0, z + 13.0, x + t - 4.0, -1.6, z + 19.0, deck_side, deck_side, 0.0);
                }
                continue;
            }
            if w.grid[i] == 0 {
                add_face(part, [x, 0.0, z, x + t, 0.0, z, x + t, 0.0, z + t, x, 0.0, z + t], up, asphalt, 0.0);
                continue;
            }
            if w.grid[i] == 2 {
                add_box(part, x, 0.0, z, x + t, 1.2, z + t, walk, park, 0.0);
                if (r * 7 + c * 3) % 4 == 0 {
                    add_box(part, x + 14.0, 1.0, z + 14.0, x + 18.0, 11.0, z + 18.0, trunk, trunk, 0.0);
                    add_box(part, x + 7.0, 9.0, z + 7.0, x + 25.0, 20.0, z + 25.0, leaves, leaves_top, 0.0);
                    add_box(part, x + 11.0, 20.0, z + 11.0, x + 21.0, 27.0, z + 21.0, leaves, leaves_top, 0.0);
                }
                continue;
            }
            add_box(part, x, 0.0, z, x + t, 1.5, z + t, walk, walk_top, 0.0);
            floors = 3 + rng.below(6);
            h = 2.0 + floors * 9.0;
            body = block_rgb(w.shade[i]);
            shade = 0.85 + 0.3 * rng.next();
            col = [min(1.0, body[0] * shade), min(1.0, body[1] * shade), min(1.0, body[2] * shade)];
            roof = [col[0] * 0.75 + 0.15, col[1] * 0.75 + 0.15, col[2] * 0.75 + 0.15];
            add_box(part, x + 3.0, 0.0, z + 3.0, x + t - 3.0, h, z + t - 3.0, col, roof, 1.0);
            if rng.next() < 0.4 {
                add_box(part, x + 9.0, h, z + 10.0, x + 18.0, h + 4.0, z + 19.0, roof_box, roof_box, 0.0);
            }
        }
    }
    paint = hex_rgb("#d8c76a");
    for r in range(ROWS) {
        for c in range(COLS) {
            if w.grid[r * COLS + c] != 0 or w.bridge[r * COLS + c] {
                continue;
            }
            if c + 1 < COLS
                and w.grid[r * COLS + c + 1] == 0
                and (c % 2 == 0)
                and solid_at(c, r - 1)
                and not solid_at(c, r + 1)
            {
                x0 = c * t + 6.0;
                z0 = r * t + t - 1.0;
                add_face(out, [x0, 0.12, z0, x0 + 18.0, 0.12, z0, x0 + 18.0, 0.12, z0 + 2.0, x0, 0.12, z0 + 2.0], up, paint, 0.0);
            }
            if r + 1 < ROWS
                and w.grid[(r + 1) * COLS + c] == 0
                and (r % 2 == 0)
                and solid_at(c - 1, r)
                and not solid_at(c + 1, r)
            {
                x0 = c * t + t - 1.0;
                z0 = r * t + 6.0;
                add_face(out, [x0, 0.12, z0, x0 + 2.0, 0.12, z0, x0 + 2.0, 0.12, z0 + 18.0, x0, 0.12, z0 + 18.0], up, paint, 0.0);
            }
        }
    }
    result: list[list[float]] = [out];
    result.extend(chunks);
    return result;
}

impl unit_cube_data -> list[float] {
    out: list[float] = [];
    white = [1.0, 1.0, 1.0];
    add_box(out, -0.5, -0.5, -0.5, 0.5, 0.5, 0.5, white, white, 0.0);
    add_face(out, [-0.5, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, -0.5, 0.5, -0.5, -0.5, 0.5], [0.0, -1.0, 0.0], white, 0.0);
    return out;
}

impl ring_data(inner: float, segs: int) -> list[float] {
    out: list[float] = [];
    white = [1.0, 1.0, 1.0];
    up = [0.0, 1.0, 0.0];
    for k in range(segs) {
        a0 = k * 6.283185307 / segs;
        a1 = (k + 1) * 6.283185307 / segs;
        c0 = Math.cos(a0);
        s0 = Math.sin(a0);
        c1 = Math.cos(a1);
        s1 = Math.sin(a1);
        add_face(out, [c0 * inner, 0.0, s0 * inner, c0, 0.0, s0, c1, 0.0, s1, c1 * inner, 0.0, s1 * inner], up, white, 0.0);
    }
    return out;
}

impl to_f32(data: list[float]) -> any {
    return new(globalThis.Float32Array, js_array(data));
}

impl upload_mesh(data: list[float]) -> Mesh {
    m = Mesh();
    if gl is None {
        return m;
    }
    m.buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    gl.bufferData(gl.ARRAY_BUFFER, to_f32(data), gl.STATIC_DRAW);
    m.count = len(data) // 10;
    return m;
}

impl compile_program(vs: str, fs: str, names: list[str]) -> any {
    prog: any = gl.createProgram();
    for (kind, text) in [(gl.VERTEX_SHADER, vs), (gl.FRAGMENT_SHADER, fs)] {
        sh: any = gl.createShader(kind);
        gl.shaderSource(sh, text);
        gl.compileShader(sh);
        if not gl.getShaderParameter(sh, gl.COMPILE_STATUS) {
            console.error("shader: " + str(gl.getShaderInfoLog(sh)));
        }
        gl.attachShader(prog, sh);
    }
    for k in range(len(names)) {
        gl.bindAttribLocation(prog, k, names[k]);
    }
    gl.linkProgram(prog);
    if not gl.getProgramParameter(prog, gl.LINK_STATUS) {
        console.error("program: " + str(gl.getProgramInfoLog(prog)));
    }
    return prog;
}

impl init_gl(canvas: any) -> bool {
    opts = Object.fromEntries([
        ("antialias", False),
        ("alpha", False),
        ("preserveDrawingBuffer", False),
    ]);
    g: any = canvas.getContext("webgl", opts);
    if not g {
        g = canvas.getContext("experimental-webgl", opts);
    }
    if not g {
        gl = None;
        return False;
    }
    gl = g;
    vs = "\n".join([
        "attribute vec3 aPos;",
        "attribute vec3 aNormal;",
        "attribute vec3 aColor;",
        "attribute float aMat;",
        "uniform mat4 uViewProj;",
        "uniform mat4 uModel;",
        "uniform vec3 uScale;",
        "uniform vec3 uTint;",
        "uniform float uMatAdd;",
        "varying vec4 vColor;",
        "varying vec3 vWall;",
        "void main() {",
        "  vec4 wp = uModel * vec4(aPos, 1.0);",
        "  vec3 n = normalize(mat3(uModel) * (aNormal / (uScale * uScale)));",
        "  float m = aMat + uMatAdd;",
        "  vec3 L = vec3(-0.3815, 0.8477, -0.2967);",
        "  float light = 0.28 + 0.24 * (0.5 + 0.5 * n.y) + 0.62 * max(dot(n, L), 0.0);",
        "  if (m > 2.5) { light = 1.0; }",
        "  float wall = (m > 0.5 && m < 2.5 && abs(n.y) < 0.5) ? 1.0 : 0.0;",
        "  float u = abs(n.x) > 0.5 ? wp.z + 17.0 * n.x : wp.x + 31.0 * n.z;",
        "  vWall = vec3(u / 6.5, (wp.y - 2.0) / 9.0, wall);",
        "  vColor = vec4(aColor * uTint * light, m > 2.5 ? 0.0 : light);",
        "  gl_Position = uViewProj * wp;",
        "}",
    ]);
    fs = "\n".join([
        "#ifdef GL_FRAGMENT_PRECISION_HIGH",
        "precision highp float;",
        "#else",
        "precision mediump float;",
        "#endif",
        "varying vec4 vColor;",
        "varying vec3 vWall;",
        "uniform float uAlpha;",
        "uniform vec3 uFog;",
        "void main() {",
        "  vec3 col = vColor.rgb;",
        "  if (vWall.z > 0.5) {",
        "    vec2 f = fract(vWall.xy);",
        "    vec2 cell = vWall.xy - f;",
        "    if (f.x > 0.2 && f.x < 0.8 && f.y > 0.3 && f.y < 0.8 && cell.y >= 0.0) {",
        "      float h = fract(sin(cell.x * 12.9898 + cell.y * 78.233) * 43758.5453);",
        "      col = h > 0.8 ? vec3(0.94, 0.82, 0.5) : vec3(0.24, 0.32, 0.43) * vColor.a;",
        "    }",
        "  }",
        "  float fog = vColor.a > 0.0 ? clamp((gl_FragCoord.z / gl_FragCoord.w - 420.0) / 1100.0, 0.0, 0.85) : 0.0;",
        "  gl_FragColor = vec4(mix(col, uFog, fog), uAlpha);",
        "}",
    ]);
    scene_prog = compile_program(vs, fs, ["aPos", "aNormal", "aColor", "aMat"]);
    for name in ["uViewProj", "uModel", "uScale", "uTint", "uMatAdd", "uAlpha", "uFog"] {
        uni[name] = gl.getUniformLocation(scene_prog, name);
    }
    hvs = "\n".join([
        "attribute vec2 aPos;",
        "varying vec2 vUv;",
        "uniform vec4 uRect;",
        "void main() {",
        "  vUv = aPos;",
        "  vec2 px = mix(uRect.xy, uRect.zw, aPos);",
        "  gl_Position = vec4(px.x / 480.0 - 1.0, 1.0 - px.y / 320.0, 0.0, 1.0);",
        "}",
    ]);
    hfs = "\n".join([
        "precision mediump float;",
        "varying vec2 vUv;",
        "uniform sampler2D uTex;",
        "void main() { gl_FragColor = texture2D(uTex, vUv); }",
    ]);
    hud_prog = compile_program(hvs, hfs, ["aPos"]);
    uni["uTex"] = gl.getUniformLocation(hud_prog, "uTex");
    uni["uRect"] = gl.getUniformLocation(hud_prog, "uRect");
    hud_quad = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, hud_quad);
    gl.bufferData(
        gl.ARRAY_BUFFER,
        to_f32([0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 1.0]),
        gl.STATIC_DRAW,
    );
    hud_canvas = document.createElement("canvas");
    hud_canvas.width = int(VIEW_W);
    hud_canvas.height = 60;
    hud_ctx = hud_canvas.getContext("2d");
    hud_tex = make_hud_tex();
    hud_key = "";
    panel_canvas = document.createElement("canvas");
    panel_ctx = panel_canvas.getContext("2d");
    panel_tex = make_hud_tex();
    panel_key = "";
    cube_mesh = upload_mesh(unit_cube_data());
    disc_mesh = upload_mesh(ring_data(0.0, 28));
    ring_mesh = upload_mesh(ring_data(0.72, 36));
    built_gen = -1;
    built_seed = -1;
    return True;
}

impl mat_mul(a: list[float], b: list[float]) -> list[float] {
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

impl look_at(ex: float, ey: float, ez: float, tx: float, ty: float, tz: float) -> list[float] {
    zx = ex - tx;
    zy = ey - ty;
    zz = ez - tz;
    zl = Math.sqrt(zx * zx + zy * zy + zz * zz);
    zx = zx / zl;
    zy = zy / zl;
    zz = zz / zl;
    xx = zz;
    xy = 0.0;
    xz = -zx;
    xl = Math.sqrt(xx * xx + xz * xz);
    xx = xx / xl;
    xz = xz / xl;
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

impl part_matrix(
    px: float,
    pz: float,
    theta: float,
    lx: float,
    ly: float,
    lz: float,
    sx: float,
    sy: float,
    sz: float
) -> list[float] {
    c: float = Math.cos(theta);
    s: float = Math.sin(theta);
    return [
        c * sx,
        0.0,
        -s * sx,
        0.0,
        0.0,
        sy,
        0.0,
        0.0,
        s * sz,
        0.0,
        c * sz,
        0.0,
        c * lx + s * lz + px,
        ly,
        -s * lx + c * lz + pz,
        1.0,
    ];
}

impl draw_mesh(
    m: Mesh,
    model: list[float],
    scale: list[float],
    tint: list[float],
    mat_add: float,
    alpha: float
) {
    if m.buf is None or m.count == 0 {
        return;
    }
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    gl.enableVertexAttribArray(0);
    gl.enableVertexAttribArray(1);
    gl.enableVertexAttribArray(2);
    gl.enableVertexAttribArray(3);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, False, 40, 0);
    gl.vertexAttribPointer(1, 3, gl.FLOAT, False, 40, 12);
    gl.vertexAttribPointer(2, 3, gl.FLOAT, False, 40, 24);
    gl.vertexAttribPointer(3, 1, gl.FLOAT, False, 40, 36);
    gl.uniformMatrix4fv(uni["uModel"], False, to_f32(model));
    gl.uniform3f(uni["uScale"], scale[0], scale[1], scale[2]);
    gl.uniform3f(uni["uTint"], tint[0], tint[1], tint[2]);
    gl.uniform1f(uni["uMatAdd"], mat_add);
    gl.uniform1f(uni["uAlpha"], alpha);
    gl.drawArrays(gl.TRIANGLES, 0, m.count);
}

impl draw_part(
    m: Mesh,
    px: float,
    pz: float,
    theta: float,
    lx: float,
    ly: float,
    lz: float,
    sx: float,
    sy: float,
    sz: float,
    tint: list[float],
    mat_add: float,
    alpha: float
) {
    draw_mesh(m, part_matrix(px, pz, theta, lx, ly, lz, sx, sy, sz), [sx, sy, sz], tint, mat_add, alpha);
}

impl draw_vehicle(x: float, y: float, angle: float, police: bool, siren: bool, blink: bool) {
    th = -angle;
    body = [0.11, 0.21, 0.34] if police else [0.9, 0.22, 0.27];
    cabin = [0.95, 0.98, 0.93] if police else [1.0, 0.71, 0.64];
    tyre = [0.08, 0.08, 0.09];
    glass = [0.62, 0.8, 0.95];
    draw_part(cube_mesh, x, y, th, 0.0, 5.0, 0.0, 22.0, 6.0, 14.0, body, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -1.5, 10.5, 0.0, 11.0, 5.0, 12.0, cabin, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, 5.0, 10.0, 0.0, 2.0, 4.0, 11.0, glass, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -7.5, 10.0, 0.0, 1.6, 4.0, 11.0, glass, 0.0, 1.0);
    for (wx, wz) in [(7.0, 7.2), (7.0, -7.2), (-7.0, 7.2), (-7.0, -7.2)] {
        draw_part(cube_mesh, x, y, th, wx, 3.0, wz, 6.0, 6.0, 2.4, tyre, 0.0, 1.0);
    }
    for side in [-4.5, 4.5] {
        draw_part(cube_mesh, x, y, th, 11.1, 5.5, side, 0.8, 2.2, 3.0, [1.0, 0.97, 0.69], 3.0, 1.0);
        draw_part(cube_mesh, x, y, th, -11.1, 5.5, side, 0.8, 2.0, 3.0, [0.85, 0.1, 0.1], 3.0, 1.0);
    }
    if police {
        red = [1.0, 0.23, 0.23] if siren and blink else [0.45, 0.12, 0.12];
        blue = [0.23, 0.48, 1.0] if siren and not blink else [0.12, 0.18, 0.4];
        draw_part(cube_mesh, x, y, th, -1.5, 14.0, -3.2, 3.0, 2.0, 5.0, red, 3.0 if siren else 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, -1.5, 14.0, 3.2, 3.0, 2.0, 5.0, blue, 3.0 if siren else 0.0, 1.0);
    }
}

impl draw_car(x: float, y: float, angle: float, body: list[float], interior: bool) {
    th = -angle;
    cabin = [0.55 + body[0] * 0.4, 0.55 + body[1] * 0.4, 0.55 + body[2] * 0.4];
    tyre = [0.08, 0.08, 0.09];
    glass = [0.62, 0.8, 0.95];
    draw_part(cube_mesh, x, y, th, 0.0, 5.0, 0.0, 22.0, 6.0, 14.0, body, 0.0, 1.0);
    if interior {
        draw_part(cube_mesh, x, y, th, 4.0, 8.3, 0.0, 2.0, 0.8, 12.0, [0.16, 0.16, 0.18], 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, 3.0, 8.6, -3.0, 0.3, 0.6, 2.0, [0.05, 0.05, 0.06], 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, 5.0, 12.0, 6.6, 0.5, 4.4, 0.4, body, 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, 5.0, 12.0, -6.6, 0.5, 4.4, 0.4, body, 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, -1.5, 14.6, 0.0, 12.0, 0.6, 12.6, cabin, 0.0, 1.0);
    } else {
        draw_part(cube_mesh, x, y, th, -1.5, 10.5, 0.0, 11.0, 5.0, 12.0, cabin, 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, 5.0, 10.0, 0.0, 2.0, 4.0, 11.0, glass, 0.0, 1.0);
        draw_part(cube_mesh, x, y, th, -7.5, 10.0, 0.0, 1.6, 4.0, 11.0, glass, 0.0, 1.0);
    }
    for (wx, wz) in [(7.0, 7.2), (7.0, -7.2), (-7.0, 7.2), (-7.0, -7.2)] {
        draw_part(cube_mesh, x, y, th, wx, 3.0, wz, 6.0, 6.0, 2.4, tyre, 0.0, 1.0);
    }
    for side in [-4.5, 4.5] {
        draw_part(cube_mesh, x, y, th, 11.1, 5.5, side, 0.8, 2.2, 3.0, [1.0, 0.97, 0.69], 3.0, 1.0);
        draw_part(cube_mesh, x, y, th, -11.1, 5.5, side, 0.8, 2.0, 3.0, [0.85, 0.1, 0.1], 3.0, 1.0);
    }
}

impl draw_person(x: float, y: float, angle: float, phase: float, carrying: bool) {
    th = -angle;
    swing = Math.sin(phase) * 1.8;
    trousers = [0.18, 0.2, 0.32];
    shirt = [0.95, 0.55, 0.12];
    skin = [0.93, 0.76, 0.6];
    draw_part(cube_mesh, x, y, th, swing, 2.6, -1.3, 1.8, 5.2, 1.8, trousers, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -swing, 2.6, 1.3, 1.8, 5.2, 1.8, trousers, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, 0.0, 7.8, 0.0, 2.8, 5.4, 4.8, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -swing * 0.6, 7.6, -3.0, 1.4, 4.4, 1.3, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, swing * 0.6, 7.6, 3.0, 1.4, 4.4, 1.3, shirt, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, 0.0, 11.9, 0.0, 2.8, 2.8, 2.8, skin, 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -0.3, 13.5, 0.0, 3.2, 0.8, 3.2, [0.25, 0.16, 0.1], 0.0, 1.0);
    if carrying {
        draw_part(cube_mesh, x, y, th, 2.8, 8.2, 0.0, 3.4, 3.4, 4.4, [1.0, 0.84, 0.04], 0.0, 1.0);
    }
    if world.weapon != "" {
        glen = 5.0 if world.weapon == "pistol" else 9.0;
        draw_part(cube_mesh, x, y, th, 1.5 + glen / 2.0, 6.2, 3.3, glen, 1.2, 1.0, [0.08, 0.08, 0.1], 0.0, 1.0);
    }
}

impl draw_package_on(x: float, y: float, angle: float, height: float) {
    th = -angle;
    draw_part(cube_mesh, x, y, th, -2.0, height + 2.0, 0.0, 6.0, 4.0, 6.0, [1.0, 0.84, 0.04], 0.0, 1.0);
    draw_part(cube_mesh, x, y, th, -2.0, height + 2.0, 0.0, 6.3, 4.2, 1.2, [0.48, 0.36, 0.0], 0.0, 1.0);
}

impl update_camera(dt: float, snap: bool) {
    w = world;
    if cam_mode == "first" {
        cam_yaw = w.angle;
        cam_ready = True;
        ca = Math.cos(w.angle);
        sa = Math.sin(w.angle);
        al = 1.0 if w.on_foot else -1.5;
        lat = 0.0 if w.on_foot else -3.0;
        eye = 12.2 if w.on_foot else 10.6;
        cam_x = w.car_x + ca * al - sa * lat;
        cam_z = w.car_y + sa * al + ca * lat;
        cam_y = eye;
        cam_lx = cam_x + ca * 80.0;
        cam_lz = cam_z + sa * 80.0;
        cam_ly = eye - 7.0;
        return;
    }
    want_back = 58.0 if w.on_foot else CAM_BACK;
    want_up = 48.0 if w.on_foot else CAM_UP;
    want_ahead = 22.0 if w.on_foot else CAM_AHEAD;
    if snap or not cam_ready {
        cam_back = want_back;
        cam_up = want_up;
        cam_ahead = want_ahead;
    } else {
        kk = 1.0 - Math.exp(-3.0 * dt);
        cam_back = cam_back + (want_back - cam_back) * kk;
        cam_up = cam_up + (want_up - cam_up) * kk;
        cam_ahead = cam_ahead + (want_ahead - cam_ahead) * kk;
    }
    if snap or not cam_ready {
        cam_yaw = w.angle;
        cam_ready = True;
    } else {
        diff = Math.atan2(Math.sin(w.angle - cam_yaw), Math.cos(w.angle - cam_yaw));
        cam_yaw = cam_yaw + diff * (1.0 - Math.exp(-5.0 * dt));
    }
    want_x = w.car_x - Math.cos(cam_yaw) * cam_back;
    want_z = w.car_y - Math.sin(cam_yaw) * cam_back;
    if snap {
        cam_x = want_x;
        cam_z = want_z;
    } else {
        k = 1.0 - Math.exp(-12.0 * dt);
        cam_x = cam_x + (want_x - cam_x) * k;
        cam_z = cam_z + (want_z - cam_z) * k;
    }
    cam_y = cam_up;
    cam_lx = w.car_x + Math.cos(cam_yaw) * cam_ahead;
    cam_ly = 0.0;
    cam_lz = w.car_y + Math.sin(cam_yaw) * cam_ahead;
}

impl make_hud_tex -> any {
    tex: any = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    return tex;
}

impl paint_hud {
    w = world;
    kmh = int(abs(w.speed) * 0.4);
    secs = int(Math.ceil(time_left()));
    goal = w.target if w.carrying else w.pickup;
    gdx = goal.x - w.car_x;
    gdy = goal.y - w.car_y;
    goal_m = int(Math.sqrt(gdx * gdx + gdy * gdy) / 10.0);
    near_car = w.on_foot and nearest_free_car() is not None;
    near_shop = w.on_foot and nearest_store() is not None;
    goal_dir = int(Math.round((Math.atan2(gdy, gdx) - cam_yaw) / 0.19635)) % 32;
    key = "|".join([
        str(w.score),
        str(secs),
        str(w.lives),
        str(w.deliveries),
        str(kmh),
        str(w.chasing),
        str(w.carrying),
        str(goal_dir),
        str(goal_m),
        str(w.on_foot),
        str(near_car),
        cam_mode,
        str(near_shop),
        str(w.wanted),
        w.weapon,
    ]);
    if key != hud_key {
        hud_key = key;
        hc: any = hud_ctx;
        hc.clearRect(0, 0, VIEW_W, 60);
        hc.fillStyle = "rgba(10,12,20,0.55)";
        hc.fillRect(0, 0, VIEW_W, 30);
        hc.font = "bold 16px sans-serif";
        hc.textBaseline = "middle";
        hc.textAlign = "left";
        hc.fillStyle = "#ffffff";
        hc.fillText("Score " + str(w.score), 12, 15);
        hc.fillText("Time " + str(secs), 140, 15);
        hc.fillText("Lives " + ("♥ " * w.lives), 250, 15);
        hc.fillText("Delivered " + str(w.deliveries), 380, 15);
        hc.fillStyle = "#ff5c5c" if w.chasing else "#ffffff";
        if w.on_foot and near_shop and (w.weapon == "" or not near_car) {
            hc.fillStyle = "#ff9f43";
            hc.fillText("On foot - E: steal a weapon", 520, 15);
        } elif w.on_foot {
            hc.fillStyle = "#7df9ff" if near_car else "#ffffff";
            hc.fillText("On foot" + (" - E: get in" if near_car else " - Shift runs"), 520, 15);
        } else {
            hc.fillText("Speed " + str(kmh) + " / limit " + str(int(SPEED_LIMIT * 0.4)), 520, 15);
        }
        hc.fillStyle = "#ffd60a" if not w.carrying else "#38e07b";
        hc.fillText(("Deliver " if w.carrying else "Package ") + str(goal_m * 10), 800, 15);
        hc.save();
        hc.translate(780, 15);
        hc.rotate(goal_dir * 0.19635);
        hc.beginPath();
        hc.moveTo(0, -11);
        hc.lineTo(8, 7);
        hc.lineTo(0, 3);
        hc.lineTo(-8, 7);
        hc.closePath();
        hc.fill();
        hc.restore();
        paint_wanted(hc);
        gl.bindTexture(gl.TEXTURE_2D, hud_tex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, hud_canvas);
    }
    overlay = "";
    sub = "";
    msg = "";
    if not w.started {
        overlay = "Gridlock Courier";
        sub = "Enter starts. Arrows drive, E gets in/out, C camera. Keep under the limit!";
    } elif w.over {
        overlay = "Round over: " + str(w.score) + " points";
        sub = "Press Enter or Start to drive again.";
    } elif w.message != "" and w.elapsed < w.message_until {
        msg = w.message;
    }
    pkey = overlay + "|" + sub + "|" + msg;
    if pkey == panel_key {
        return;
    }
    panel_key = pkey;
    if overlay == "" and msg == "" {
        panel_rect = [];
        return;
    }
    pw = 660 if overlay != "" else 520;
    ph = 120 if overlay != "" else 34;
    panel_canvas.width = pw;
    panel_canvas.height = ph;
    pc: any = panel_ctx;
    pc.clearRect(0, 0, pw, ph);
    pc.fillStyle = "rgba(10,12,20,0.7)" if overlay != "" else "rgba(10,12,20,0.6)";
    pc.fillRect(0, 0, pw, ph);
    pc.textAlign = "center";
    pc.textBaseline = "middle";
    if overlay != "" {
        pc.fillStyle = "#ffd60a";
        pc.font = "bold 32px sans-serif";
        pc.fillText(overlay, pw / 2, 42);
        pc.fillStyle = "#ffffff";
        pc.font = "16px sans-serif";
        pc.fillText(sub, pw / 2, 84);
        panel_rect = [VIEW_W / 2 - 330, VIEW_H / 2 - 60, VIEW_W / 2 + 330, VIEW_H / 2 + 60];
    } else {
        pc.fillStyle = "#ffffff";
        pc.font = "bold 16px sans-serif";
        pc.fillText(msg, pw / 2, 17);
        panel_rect = [VIEW_W / 2 - 260, VIEW_H - 52, VIEW_W / 2 + 260, VIEW_H - 18];
    }
    gl.bindTexture(gl.TEXTURE_2D, panel_tex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, panel_canvas);
}

impl draw_hud_layer {
    paint_hud();
    gl.useProgram(hud_prog);
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.CULL_FACE);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.disableVertexAttribArray(1);
    gl.disableVertexAttribArray(2);
    gl.disableVertexAttribArray(3);
    gl.bindBuffer(gl.ARRAY_BUFFER, hud_quad);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, False, 8, 0);
    gl.activeTexture(gl.TEXTURE0);
    gl.uniform1i(uni["uTex"], 0);
    gl.bindTexture(gl.TEXTURE_2D, hud_tex);
    gl.uniform4f(uni["uRect"], 0.0, 0.0, VIEW_W, 60.0);
    gl.drawArrays(gl.TRIANGLES, 0, 6);
    if len(panel_rect) == 4 {
        gl.bindTexture(gl.TEXTURE_2D, panel_tex);
        gl.uniform4f(uni["uRect"], panel_rect[0], panel_rect[1], panel_rect[2], panel_rect[3]);
        gl.drawArrays(gl.TRIANGLES, 0, 6);
    }
    gl.disable(gl.BLEND);
}

impl draw {
    if gl is None {
        return;
    }
    w = world;
    if built_seed != w.seed or built_gen < 0 {
        city_meshes = [upload_mesh(d) for d in build_city_mesh(w)];
        built_gen = world_gen;
        built_seed = w.seed;
    }
    gl.viewport(0, 0, int(VIEW_W), int(VIEW_H));
    gl.clearColor(FOG_RGB[0], FOG_RGB[1], FOG_RGB[2], 1.0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.depthMask(True);
    gl.enable(gl.CULL_FACE);
    gl.cullFace(gl.BACK);
    gl.disable(gl.BLEND);
    gl.useProgram(scene_prog);
    first = cam_mode == "first";
    proj = perspective(0.96, VIEW_W / VIEW_H, 1.0 if first else 2.0, 2600.0);
    view = look_at(cam_x, cam_y, cam_z, cam_lx, cam_ly, cam_lz);
    gl.uniformMatrix4fv(uni["uViewProj"], False, to_f32(mat_mul(proj, view)));
    gl.uniform3f(uni["uFog"], FOG_RGB[0], FOG_RGB[1], FOG_RGB[2]);
    ident = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0];
    one = [1.0, 1.0, 1.0];
    order: list[tuple[float, int]] = [];
    fwd_x = Math.cos(cam_yaw);
    fwd_z = Math.sin(cam_yaw);
    for k in range(1, len(city_meshes)) {
        ccx = ((k - 1) % CHUNK_COLS + 0.5) * CHUNK * TILE;
        ccz = ((k - 1) // CHUNK_COLS + 0.5) * CHUNK * TILE;
        rx = ccx - cam_x;
        rz = ccz - cam_z;
        along = rx * fwd_x + rz * fwd_z;
        side = abs(rx * fwd_z - rz * fwd_x);
        if along > -CHUNK_R and side < along * 0.83 + CHUNK_R * 1.3 {
            order.append((rx * rx + rz * rz, k));
        }
    }
    order.sort();
    for (dd, k) in order {
        draw_mesh(city_meshes[k], ident, one, one, 0.0, 1.0);
    }
    pulse = 4.0 + 3.0 * Math.sin(w.flash * 6.0);
    blink = int(w.flash * 8) % 2 == 0;
    if not w.carrying {
        px = w.pickup.x;
        pz = w.pickup.y;
        rr = 14.0 + pulse;
        draw_part(ring_mesh, px, pz, 0.0, 0.0, 0.3, 0.0, rr, 1.0, rr, [1.0, 0.84, 0.04], 3.0, 1.0);
        bob = 9.0 + 2.5 * Math.sin(w.flash * 3.0);
        spin = w.flash * 1.6;
        draw_part(cube_mesh, px, pz, spin, 0.0, bob, 0.0, 13.0, 11.0, 13.0, [1.0, 0.84, 0.04], 0.0, 1.0);
        draw_part(cube_mesh, px, pz, spin, 0.0, bob, 0.0, 13.6, 11.6, 2.4, [0.48, 0.36, 0.0], 0.0, 1.0);
    } else {
        tx = w.target.x;
        tz = w.target.y;
        rr = 10.0 + pulse;
        draw_part(ring_mesh, tx, tz, 0.0, 0.0, 0.3, 0.0, rr + 4.0, 1.0, rr + 4.0, [0.22, 0.88, 0.48], 3.0, 1.0);
        draw_part(disc_mesh, tx, tz, 0.0, 0.0, 0.35, 0.0, 6.0, 1.0, 6.0, [0.22, 0.88, 0.48], 3.0, 1.0);
        draw_part(cube_mesh, tx, tz, w.flash, 0.0, 14.0 + 2.0 * Math.sin(w.flash * 3.0), 0.0, 5.0, 5.0, 5.0, [0.22, 0.88, 0.48], 3.0, 1.0);
    }
    for cop in w.cops {
        draw_vehicle(cop.x, cop.y, cop.heading, True, w.chasing, blink);
    }
    show_car = not w.running or w.elapsed >= w.grace_until or int(w.flash * 10) % 2 == 0;
    for vc in w.cars {
        mine = (not w.on_foot) and vc.id == w.car_id;
        if mine and not show_car {
            continue;
        }
        if (vc.x - cam_x) * (vc.x - cam_x) + (vc.y - cam_z) * (vc.y - cam_z) > 1500.0 * 1500.0 {
            continue;
        }
        draw_car(vc.x, vc.y, vc.angle, CAR_COLORS[vc.color % len(CAR_COLORS)], mine and first);
        if mine and w.carrying and not first {
            draw_package_on(vc.x, vc.y, vc.angle, 13.0);
        }
    }
    if w.on_foot and show_car and not first {
        draw_person(w.car_x, w.car_y, w.angle, w.walk_phase, w.carrying);
    }
    for pp in w.people {
        if (pp.x - cam_x) * (pp.x - cam_x) + (pp.y - cam_z) * (pp.y - cam_z) < 650.0 * 650.0 {
            draw_walker(pp.x, pp.y, pp.angle, pp.phase, CAR_COLORS[pp.shirt % len(CAR_COLORS)], [0.2 + (pp.shirt % 3) * 0.1, 0.2, 0.28]);
        }
    }
    for shop in w.stores {
        draw_store(shop, blink);
    }
    draw_store(w.station, blink);
    for hh in w.helis {
        draw_heli(hh, blink);
    }
    if len(city_meshes) > 0 {
        draw_mesh(city_meshes[0], ident, one, one, 0.0, 1.0);
    }
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(False);
    black = [0.0, 0.0, 0.0];
    for cop in w.cops {
        draw_part(disc_mesh, cop.x, cop.y, 0.0, 0.0, 0.2, 0.0, 14.0, 1.0, 12.0, black, 3.0, 0.35);
    }
    for vc in w.cars {
        if (vc.x - cam_x) * (vc.x - cam_x) + (vc.y - cam_z) * (vc.y - cam_z) < 1500.0 * 1500.0 {
            draw_part(disc_mesh, vc.x, vc.y, -vc.angle, 0.0, 0.2, 0.0, 14.0, 1.0, 11.0, black, 3.0, 0.35);
        }
    }
    if w.on_foot and show_car {
        draw_part(disc_mesh, w.car_x, w.car_y, 0.0, 0.0, 0.2, 0.0, 4.0, 1.0, 4.0, black, 3.0, 0.35);
    }
    for pp in w.people {
        if (pp.x - cam_x) * (pp.x - cam_x) + (pp.y - cam_z) * (pp.y - cam_z) < 650.0 * 650.0 {
            draw_part(disc_mesh, pp.x, pp.y, 0.0, 0.0, 0.2, 0.0, 3.5, 1.0, 3.5, black, 3.0, 0.3);
        }
    }
    for hh in w.helis {
        draw_part(disc_mesh, hh.x, hh.y, -hh.angle, 0.0, 0.25, 0.0, 22.0, 1.0, 10.0, black, 3.0, 0.25);
        draw_part(disc_mesh, w.car_x + (hh.x - w.car_x) * 0.3, w.car_y + (hh.y - w.car_y) * 0.3, 0.0, 0.0, 0.3, 0.0, 26.0, 1.0, 26.0, [1.0, 0.97, 0.75], 3.0, 0.22);
    }
    if not w.carrying {
        draw_part(cube_mesh, w.pickup.x, w.pickup.y, 0.0, 0.0, 80.0, 0.0, 6.0, 160.0, 6.0, [1.0, 0.84, 0.04], 3.0, 0.35);
    } else {
        draw_part(cube_mesh, w.target.x, w.target.y, 0.0, 0.0, 80.0, 0.0, 7.0, 160.0, 7.0, [0.22, 0.88, 0.48], 3.0, 0.4);
    }
    gl.depthMask(True);
    gl.disable(gl.BLEND);
    draw_hud_layer();
}
