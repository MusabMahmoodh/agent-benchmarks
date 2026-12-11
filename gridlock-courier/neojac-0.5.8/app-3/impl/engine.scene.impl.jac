impl mat_mul(a: list[float], b: list[float]) -> list[float] {
    out: list[float] = [];
    for col in range(4) {
        for row in range(4) {
            out.append(
                a[row] * b[col * 4] + a[4 + row] * b[col * 4 + 1] + a[8 + row] * b[col * 4 + 2] + a[12 + row] * b[col * 4 + 3]
            );
        }
    }
    return out;
}

impl perspective(fovy: float, aspect: float, near: float, far: float) -> list[float] {
    f = 1.0 / Math.tan(fovy / 2.0);
    nf = 1.0 / (near - far);
    return [
        f / aspect, 0.0, 0.0, 0.0,
        0.0, f, 0.0, 0.0,
        0.0, 0.0, (far + near) * nf, -1.0,
        0.0, 0.0, 2.0 * far * near * nf, 0.0
    ];
}

impl look_at(ex: float, ey: float, ez: float, tx: float, ty: float, tz: float) -> list[float] {
    fx = ex - tx;
    fy = ey - ty;
    fz = ez - tz;
    fl = Math.sqrt(fx * fx + fy * fy + fz * fz);
    fx = fx / fl;
    fy = fy / fl;
    fz = fz / fl;
    sx = fz;
    sy = 0.0;
    sz = 0.0 - fx;
    sl = Math.sqrt(sx * sx + sz * sz);
    sx = sx / sl;
    sz = sz / sl;
    ux = fy * sz - fz * sy;
    uy = fz * sx - fx * sz;
    uz = fx * sy - fy * sx;
    return [
        sx, ux, fx, 0.0,
        sy, uy, fy, 0.0,
        sz, uz, fz, 0.0,
        0.0 - (sx * ex + sy * ey + sz * ez), 0.0 - (ux * ex + uy * ey + uz * ez), 0.0 - (fx * ex + fy * ey + fz * ez), 1.0
    ];
}

impl model(cx: float, cy: float, cz: float, c: float, s: float, sx: float, sy: float, sz: float) -> list[float] {
    return [
        c * sx, 0.0, s * sx, 0.0,
        0.0, sy, 0.0, 0.0,
        0.0 - s * sz, 0.0, c * sz, 0.0,
        cx, cy, cz, 1.0
    ];
}

impl push_vert(out: list[float], x: float, y: float, z: float, nx: float, ny: float, nz: float, col: list[float], kind: float) {
    out.extend([x, y, z, nx, ny, nz, col[0], col[1], col[2], kind]);
}

impl push_quad(out: list[float], x0: float, z0: float, x1: float, z1: float, y: float, col: list[float], kind: float) {
    push_vert(out, x0, y, z0, 0.0, 1.0, 0.0, col, kind);
    push_vert(out, x0, y, z1, 0.0, 1.0, 0.0, col, kind);
    push_vert(out, x1, y, z1, 0.0, 1.0, 0.0, col, kind);
    push_vert(out, x0, y, z0, 0.0, 1.0, 0.0, col, kind);
    push_vert(out, x1, y, z1, 0.0, 1.0, 0.0, col, kind);
    push_vert(out, x1, y, z0, 0.0, 1.0, 0.0, col, kind);
}

impl push_box(out: list[float], x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, side: list[float], top: list[float], kind: float, top_kind: float) {
    push_quad(out, x0, z0, x1, z1, y1, top, top_kind);
    faces = [
        [x0, z1, x1, z1, 0.0, 1.0],
        [x1, z0, x0, z0, 0.0, -1.0],
        [x1, z1, x1, z0, 1.0, 0.0],
        [x0, z0, x0, z1, -1.0, 0.0]
    ];
    for f in faces {
        ax = f[0];
        az = f[1];
        bx = f[2];
        bz = f[3];
        nx = f[4];
        nz = f[5];
        push_vert(out, ax, y0, az, nx, 0.0, nz, side, kind);
        push_vert(out, bx, y0, bz, nx, 0.0, nz, side, kind);
        push_vert(out, bx, y1, bz, nx, 0.0, nz, side, kind);
        push_vert(out, ax, y0, az, nx, 0.0, nz, side, kind);
        push_vert(out, bx, y1, bz, nx, 0.0, nz, side, kind);
        push_vert(out, ax, y1, az, nx, 0.0, nz, side, kind);
    }
}

impl cylinder_mesh(seg: int, inner: float) -> list[float] {
    out: list[float] = [];
    white = [1.0, 1.0, 1.0];
    for i in range(seg) {
        a0 = i * 2.0 * PI / seg;
        a1 = (i + 1) * 2.0 * PI / seg;
        c0 = Math.cos(a0);
        s0 = Math.sin(a0);
        c1 = Math.cos(a1);
        s1 = Math.sin(a1);
        push_vert(out, c0, 0.0, s0, c0, 0.0, s0, white, 0.0);
        push_vert(out, c1, 1.0, s1, c1, 0.0, s1, white, 0.0);
        push_vert(out, c1, 0.0, s1, c1, 0.0, s1, white, 0.0);
        push_vert(out, c0, 0.0, s0, c0, 0.0, s0, white, 0.0);
        push_vert(out, c0, 1.0, s0, c0, 0.0, s0, white, 0.0);
        push_vert(out, c1, 1.0, s1, c1, 0.0, s1, white, 0.0);
        if inner > 0.0 {
            push_vert(out, inner * c0, 0.0, inner * s0, 0.0 - c0, 0.0, 0.0 - s0, white, 0.0);
            push_vert(out, inner * c1, 0.0, inner * s1, 0.0 - c1, 0.0, 0.0 - s1, white, 0.0);
            push_vert(out, inner * c1, 1.0, inner * s1, 0.0 - c1, 0.0, 0.0 - s1, white, 0.0);
            push_vert(out, inner * c0, 0.0, inner * s0, 0.0 - c0, 0.0, 0.0 - s0, white, 0.0);
            push_vert(out, inner * c1, 1.0, inner * s1, 0.0 - c1, 0.0, 0.0 - s1, white, 0.0);
            push_vert(out, inner * c0, 1.0, inner * s0, 0.0 - c0, 0.0, 0.0 - s0, white, 0.0);
            push_vert(out, inner * c0, 1.0, inner * s0, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, c1, 1.0, s1, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, c0, 1.0, s0, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, inner * c0, 1.0, inner * s0, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, inner * c1, 1.0, inner * s1, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, c1, 1.0, s1, 0.0, 1.0, 0.0, white, 0.0);
        } else {
            push_vert(out, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, c1, 1.0, s1, 0.0, 1.0, 0.0, white, 0.0);
            push_vert(out, c0, 1.0, s0, 0.0, 1.0, 0.0, white, 0.0);
        }
    }
    return out;
}

impl arrow_mesh -> list[float] {
    out: list[float] = [];
    white = [1.0, 1.0, 1.0];
    pts = [[0.5, 0.0], [-0.5, -0.45], [-0.25, 0.0], [-0.5, 0.45]];
    h = 0.25;
    for tri in [[0, 1, 2], [0, 2, 3]] {
        for k in tri {
            push_vert(out, pts[k][0], h, pts[k][1], 0.0, 1.0, 0.0, white, 0.0);
        }
        for k in [tri[0], tri[2], tri[1]] {
            push_vert(out, pts[k][0], 0.0, pts[k][1], 0.0, -1.0, 0.0, white, 0.0);
        }
    }
    for i in range(4) {
        p = pts[i];
        q = pts[(i + 1) % 4];
        dx = q[0] - p[0];
        dz = q[1] - p[1];
        ln = Math.sqrt(dx * dx + dz * dz);
        nx = 0.0 - dz / ln;
        nz = dx / ln;
        push_vert(out, p[0], 0.0, p[1], nx, 0.0, nz, white, 0.0);
        push_vert(out, q[0], 0.0, q[1], nx, 0.0, nz, white, 0.0);
        push_vert(out, q[0], h, q[1], nx, 0.0, nz, white, 0.0);
        push_vert(out, p[0], 0.0, p[1], nx, 0.0, nz, white, 0.0);
        push_vert(out, q[0], h, q[1], nx, 0.0, nz, white, 0.0);
        push_vert(out, p[0], h, p[1], nx, 0.0, nz, white, 0.0);
    }
    return out;
}

glob VS_SRC: str = """
attribute vec3 a_pos;
attribute vec3 a_norm;
attribute vec3 a_col;
attribute float a_kind;
uniform mat4 u_vp;
uniform mat4 u_model;
uniform vec3 u_tint;
uniform vec3 u_light;
uniform vec3 u_eye;
varying vec3 v_base;
varying vec3 v_world;
varying vec3 v_n;
varying float v_lf;
varying float v_fog;
varying float v_kind;
void main() {
    vec4 w = u_model * vec4(a_pos, 1.0);
    vec3 n = normalize((u_model * vec4(a_norm, 0.0)).xyz);
    v_base = a_col * u_tint;
    v_lf = 0.38 + 0.7 * max(dot(n, u_light), 0.0) + 0.12 * max(dot(n, vec3(0.6, 0.2, 0.75)), 0.0);
    v_fog = clamp((length(w.xyz - u_eye) - 450.0) / 1100.0, 0.0, 0.85);
    v_world = w.xyz;
    v_n = n;
    v_kind = a_kind;
    gl_Position = u_vp * w;
}
""",
    FS_PLAIN: str = """
precision mediump float;
uniform float u_emit;
uniform float u_alpha;
uniform vec3 u_fog;
varying vec3 v_base;
varying float v_lf;
varying float v_fog;
varying float v_kind;
void main() {
    vec3 c = mix(v_base * v_lf, v_base, max(u_emit, v_kind));
    gl_FragColor = vec4(mix(c, u_fog, v_fog), u_alpha);
}
""",
    FS_WALLS: str = """
precision highp float;
uniform vec3 u_fog;
uniform vec3 u_eye;
uniform vec3 u_focus;
varying vec3 v_base;
varying vec3 v_world;
varying vec3 v_n;
varying float v_lf;
varying float v_fog;
varying float v_kind;
void main() {
    vec3 seg = u_focus - u_eye;
    float t = clamp(dot(v_world - u_eye, seg) / dot(seg, seg), 0.0, 1.0);
    float off = length(v_world - (u_eye + seg * t));
    if (t < 0.95 && off < 26.0) {
        if (off < 16.0 || mod(floor(gl_FragCoord.x) + floor(gl_FragCoord.y), 2.0) < 1.0) {
            discard;
        }
    }
    vec3 c = v_base * v_lf;
    if (v_kind > 0.5) {
        float u = abs(v_n.x) > 0.5 ? v_world.z : v_world.x;
        vec2 f = fract(vec2(u / 6.0, v_world.y / 8.0));
        if (v_world.y > 5.0 && f.x > 0.2 && f.x < 0.8 && f.y > 0.3 && f.y < 0.8) {
            vec2 cell = floor(vec2(u / 6.0, v_world.y / 8.0)) + floor(v_world.xz / 32.0) * 17.0;
            float h = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
            c = h > 0.7 ? vec3(1.0, 0.85, 0.5) * (0.8 + 0.2 * v_lf) : (vec3(0.13, 0.18, 0.26) + 0.12 * h) * v_lf;
        }
    }
    gl_FragColor = vec4(mix(c, u_fog, v_fog), 1.0);
}
""",
    HUD_VS: str = """
attribute vec3 a_pos;
varying vec2 v_uv;
void main() {
    v_uv = a_pos.xy * 0.5 + 0.5;
    gl_Position = vec4(a_pos.xy, 0.0, 1.0);
}
""",
    HUD_FS: str = """
precision mediump float;
uniform sampler2D u_tex;
varying vec2 v_uv;
void main() {
    gl_FragColor = texture2D(u_tex, v_uv);
}
""",
    FOG: list[float] = [0.42, 0.5, 0.62],
    UNIFORMS: list[str] = ["u_vp", "u_model", "u_tint", "u_light", "u_eye", "u_emit", "u_alpha", "u_fog", "u_focus", "u_tex"];

impl Scene.compile(vs: str, fs: str) -> dict[str, any] {
    gl = self.gl;
    p: any = gl.createProgram();
    for (kind, src) in [(gl.VERTEX_SHADER, vs), (gl.FRAGMENT_SHADER, fs)] {
        sh: any = gl.createShader(kind);
        gl.shaderSource(sh, src);
        gl.compileShader(sh);
        if not gl.getShaderParameter(sh, gl.COMPILE_STATUS) {
            console.error("shader:", gl.getShaderInfoLog(sh));
        }
        gl.attachShader(p, sh);
    }
    gl.bindAttribLocation(p, 0, "a_pos");
    gl.bindAttribLocation(p, 1, "a_norm");
    gl.bindAttribLocation(p, 2, "a_col");
    gl.bindAttribLocation(p, 3, "a_kind");
    gl.linkProgram(p);
    if not gl.getProgramParameter(p, gl.LINK_STATUS) {
        console.error("program:", gl.getProgramInfoLog(p));
    }
    u: dict[str, any] = {"prog": p};
    for name in UNIFORMS {
        u[name] = gl.getUniformLocation(p, name);
    }
    return u;
}

impl Scene.upload(data: list[float]) -> any {
    gl = self.gl;
    buf: any = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new(Float32Array, data), gl.STATIC_DRAW);
    return buf;
}

impl Scene.open(canvas: any) -> bool {
    opts: dict[str, any] = {"antialias": False, "alpha": False, "depth": True, "powerPreference": "high-performance"};
    gl: any = canvas.getContext("webgl", opts);
    if gl is None or not gl {
        gl = canvas.getContext("experimental-webgl", opts);
    }
    if gl is None or not gl {
        console.error("WebGL is not available");
        return False;
    }
    self.gl = gl;
    self.plain = self.compile(VS_SRC, FS_PLAIN);
    self.walls = self.compile(VS_SRC, FS_WALLS);
    self.hudp = self.compile(HUD_VS, HUD_FS);
    self.u = self.plain;
    cube: list[float] = [];
    white = [1.0, 1.0, 1.0];
    push_box(cube, -0.5, -0.5, -0.5, 0.5, 0.5, 0.5, white, white, 0.0, 0.0);
    self.t_cube = cube;
    self.cube = self.upload(cube);
    self.cube_n = int(len(cube) / 10);
    cyl = cylinder_mesh(24, 0.0);
    self.t_cyl = cyl;
    self.cyl = self.upload(cyl);
    self.cyl_n = int(len(cyl) / 10);
    ring = cylinder_mesh(28, 0.72);
    self.t_ring = ring;
    self.ring = self.upload(ring);
    self.ring_n = int(len(ring) / 10);
    arrow = arrow_mesh();
    self.t_arrow = arrow;
    self.arrow = self.upload(arrow);
    for i in range(12) {
        self.dyns.append(gl.createBuffer());
    }
    self.arrow_n = int(len(arrow) / 10);
    tex: any = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    self.hud_tex = tex;
    return True;
}

impl Scene.use_mesh(buf: any) {
    gl = self.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, False, 40, 0);
    gl.vertexAttribPointer(1, 3, gl.FLOAT, False, 40, 12);
    gl.vertexAttribPointer(2, 3, gl.FLOAT, False, 40, 24);
    gl.vertexAttribPointer(3, 1, gl.FLOAT, False, 40, 36);
}

impl Scene.use_prog(u: dict[str, any]) {
    self.u = u;
    self.gl.useProgram(u["prog"]);
}

impl Scene.begin(vp: list[float], ex: float, ey: float, ez: float, fx: float, fy: float, fz: float) {
    gl = self.gl;
    gl.viewport(0, 0, 960, 640);
    gl.clearColor(FOG[0], FOG[1], FOG[2], 1.0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.depthMask(True);
    gl.disable(gl.BLEND);
    gl.enable(gl.CULL_FACE);
    gl.cullFace(gl.BACK);
    gl.frontFace(gl.CCW);
    for i in range(4) {
        gl.enableVertexAttribArray(i);
    }
    lx = -0.45;
    ly = 0.8;
    lz = -0.4;
    ll = Math.sqrt(lx * lx + ly * ly + lz * lz);
    vpm = new(Float32Array, vp);
    for u in [self.walls, self.plain] {
        self.use_prog(u);
        gl.uniformMatrix4fv(u["u_vp"], False, vpm);
        gl.uniform3f(u["u_light"], lx / ll, ly / ll, lz / ll);
        gl.uniform3f(u["u_eye"], ex, ey, ez);
        gl.uniform3f(u["u_fog"], FOG[0], FOG[1], FOG[2]);
        gl.uniform3f(u["u_focus"], fx, fy, fz);
    }
}

impl Scene.draw_mesh(buf: any, n: int, m: list[float], col: list[float], emit: float, alpha: float) {
    gl = self.gl;
    u = self.u;
    self.use_mesh(buf);
    gl.uniformMatrix4fv(u["u_model"], False, new(Float32Array, m));
    gl.uniform3f(u["u_tint"], col[0], col[1], col[2]);
    gl.uniform1f(u["u_emit"], emit);
    gl.uniform1f(u["u_alpha"], alpha);
    gl.drawArrays(gl.TRIANGLES, 0, n);
}

impl Scene.add(tpl: list[float], m: list[float], col: list[float], emit: float, out: list[float]) {
    i = 0;
    n = len(tpl);
    while i < n {
        x = tpl[i];
        y = tpl[i + 1];
        z = tpl[i + 2];
        nx = tpl[i + 3];
        ny = tpl[i + 4];
        nz = tpl[i + 5];
        out.extend([
            m[0] * x + m[4] * y + m[8] * z + m[12],
            m[1] * x + m[5] * y + m[9] * z + m[13],
            m[2] * x + m[6] * y + m[10] * z + m[14],
            m[0] * nx + m[4] * ny + m[8] * nz,
            m[1] * nx + m[5] * ny + m[9] * nz,
            m[2] * nx + m[6] * ny + m[10] * nz,
            col[0] * tpl[i + 6], col[1] * tpl[i + 7], col[2] * tpl[i + 8], emit
        ]);
        i = i + 10;
    }
}

impl Scene.box(cx: float, cy: float, cz: float, c: float, s: float, sx: float, sy: float, sz: float, col: list[float], emit: float) {
    self.add(self.t_cube, model(cx, cy, cz, c, s, sx, sy, sz), col, emit, self.batch);
}

impl Scene.flush(data: list[float]) {
    if len(data) == 0 {
        return;
    }
    gl = self.gl;
    u = self.u;
    gl.bindBuffer(gl.ARRAY_BUFFER, self.next_buf());
    gl.bufferData(gl.ARRAY_BUFFER, new(Float32Array, data), gl.STREAM_DRAW);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, False, 40, 0);
    gl.vertexAttribPointer(1, 3, gl.FLOAT, False, 40, 12);
    gl.vertexAttribPointer(2, 3, gl.FLOAT, False, 40, 24);
    gl.vertexAttribPointer(3, 1, gl.FLOAT, False, 40, 36);
    gl.uniformMatrix4fv(u["u_model"], False, new(Float32Array, model(0.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0)));
    gl.uniform3f(u["u_tint"], 1.0, 1.0, 1.0);
    gl.uniform1f(u["u_emit"], 0.0);
    gl.uniform1f(u["u_alpha"], 1.0);
    gl.drawArrays(gl.TRIANGLES, 0, int(len(data) / 10));
}

impl Scene.draw_hud(src: any, fresh: bool, rects: list[list[float]]) {
    gl = self.gl;
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.CULL_FACE);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    for i in range(1, 4) {
        gl.disableVertexAttribArray(i);
    }
    self.use_prog(self.hudp);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, self.hud_tex);
    if fresh {
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, True);
        gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, True);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, False);
        gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, False);
    }
    gl.uniform1i(self.hudp["u_tex"], 0);
    pts: list[float] = [];
    for r in rects {
        x0 = r[0] / 480.0 - 1.0;
        x1 = r[2] / 480.0 - 1.0;
        y0 = 1.0 - r[1] / 320.0;
        y1 = 1.0 - r[3] / 320.0;
        pts.extend([x0, y1, 0.0, x1, y1, 0.0, x0, y0, 0.0, x0, y0, 0.0, x1, y1, 0.0, x1, y0, 0.0]);
    }
    gl.bindBuffer(gl.ARRAY_BUFFER, self.next_buf());
    gl.bufferData(gl.ARRAY_BUFFER, new(Float32Array, pts), gl.STREAM_DRAW);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, False, 12, 0);
    gl.drawArrays(gl.TRIANGLES, 0, int(len(pts) / 3));
    gl.disable(gl.BLEND);
}

glob ROOFS: list[list[float]] = [
        [0.36, 0.39, 0.46], [0.43, 0.35, 0.45], [0.31, 0.42, 0.4],
        [0.48, 0.4, 0.31], [0.35, 0.42, 0.5], [0.4, 0.37, 0.35]
    ],
    WALLS: list[list[float]] = [
        [0.62, 0.6, 0.56], [0.55, 0.47, 0.52], [0.47, 0.56, 0.54],
        [0.68, 0.56, 0.42], [0.5, 0.56, 0.66], [0.58, 0.52, 0.48]
    ];

impl Game.build_city_mesh(towers: bool, c0: int, r0: int, c1: int, r1: int) -> list[float] {
    out: list[float] = [];
    if towers {
        for r in range(r0, r1) {
            for c in range(c0, c1) {
                if self.cell(c, r) != 0 or self.site_at(c, r) is not None {
                    continue;
                }
                x0 = c * TILE;
                z0 = r * TILE;
                sh = self.shade[r * COLS + c];
                if near_water(self, c, r) {
                    if (c * 5 + r * 3 + sh) % 2 == 0 {
                        push_box(out, x0 + 13.0, 1.0, z0 + 13.0, x0 + 19.0, 9.0, z0 + 19.0, [0.4, 0.28, 0.18], [0.4, 0.28, 0.18], 0.0, 0.0);
                        push_box(out, x0 + 8.0, 9.0, z0 + 8.0, x0 + 24.0, 22.0 + sh * 1.5, z0 + 24.0, [0.2, 0.5, 0.24], [0.26, 0.6, 0.28], 0.0, 0.0);
                    }
                    continue;
                }
                hgt = 20.0 + sh * 7.0 + ((c * 7 + r * 13) % 5) * 2.5;
                push_box(out, x0 + 3.0, 1.6, z0 + 3.0, x0 + TILE - 3.0, hgt, z0 + TILE - 3.0, WALLS[sh], ROOFS[sh], 1.0, 0.0);
                if (c + r + sh) % 3 == 0 {
                    push_box(out, x0 + 9.0, hgt, z0 + 10.0, x0 + 18.0, hgt + 6.0, z0 + 19.0, [0.7, 0.7, 0.72], [0.8, 0.8, 0.82], 0.0, 0.0);
                } elif (c + r + sh) % 3 == 1 {
                    push_box(out, x0 + 14.0, hgt, z0 + 8.0, x0 + 22.0, hgt + 10.0, z0 + 16.0, [0.45, 0.33, 0.25], [0.5, 0.38, 0.28], 0.0, 0.0);
                }
            }
        }
        return out;
    }
    if c0 < 0 {
    step = 320.0;
    gx = -2560.0;
    while gx < W + 2560.0 {
        gz = -2560.0;
        while gz < H + 2560.0 {
            if gx < 0.0 or gz < 0.0 or gx >= W or gz >= H {
                push_quad(out, gx, gz, gx + step, gz + step, -0.6, [0.2, 0.27, 0.2], 0.0);
            }
            gz = gz + step;
        }
        gx = gx + step;
    }
    yellow = [0.95, 0.82, 0.3];
    for rr in self.road_rows {
        z = (rr + 1) * TILE;
        x = 0.0;
        while x < W {
            x1 = x + 10.0;
            cross = False;
            for rc in self.road_cols {
                if x1 > rc * TILE and x < (rc + 2) * TILE {
                    cross = True;
                }
            }
            if not cross and self.is_road(tile_of(x + 5.0), rr) {
                push_quad(out, x, z - 1.0, x1, z + 1.0, 0.2, yellow, 0.0);
            }
            x = x + 22.0;
        }
    }
    for rc in self.road_cols {
        xm = (rc + 1) * TILE;
        z = 0.0;
        while z < H {
            z1 = z + 10.0;
            cross = False;
            for rr in self.road_rows {
                if z1 > rr * TILE and z < (rr + 2) * TILE {
                    cross = True;
                }
            }
            if not cross and self.is_road(rc, tile_of(z + 5.0)) {
                push_quad(out, xm - 1.0, z, xm + 1.0, z1, 0.2, yellow, 0.0);
            }
            z = z + 22.0;
        }
    }
    white = [0.86, 0.86, 0.84];
    for rr in self.road_rows {
        for rc in self.road_cols {
            ax = rc * TILE;
            az = rr * TILE;
            span = TILE * 2.0;
            push_quad(out, ax - 3.0, az + 2.0, ax - 1.0, az + span - 2.0, 0.2, white, 0.0);
            push_quad(out, ax + span + 1.0, az + 2.0, ax + span + 3.0, az + span - 2.0, 0.2, white, 0.0);
            push_quad(out, ax + 2.0, az - 3.0, ax + span - 2.0, az - 1.0, 0.2, white, 0.0);
            push_quad(out, ax + 2.0, az + span + 1.0, ax + span - 2.0, az + span + 3.0, 0.2, white, 0.0);
        }
    }
    k = 0;
    x = -6.0;
    while x < W + 6.0 {
        col = [0.85, 0.2, 0.18] if k % 2 == 0 else [0.9, 0.9, 0.88];
        push_box(out, x, 0.0, -6.0, x + 16.0, 7.0, 0.0, col, col, 0.0, 0.0);
        push_box(out, x, 0.0, H, x + 16.0, 7.0, H + 6.0, col, col, 0.0, 0.0);
        x = x + 16.0;
        k = k + 1;
    }
    z = 0.0;
    k = 0;
    while z < H {
        col = [0.85, 0.2, 0.18] if k % 2 == 0 else [0.9, 0.9, 0.88];
        push_box(out, -6.0, 0.0, z, 0.0, 7.0, z + 16.0, col, col, 0.0, 0.0);
        push_box(out, W, 0.0, z, W + 6.0, 7.0, z + 16.0, col, col, 0.0, 0.0);
        z = z + 16.0;
        k = k + 1;
    }
        return out;
    }
    side = [0.5, 0.5, 0.48];
    bank = [0.42, 0.4, 0.36];
    rail = [0.82, 0.8, 0.74];
    for r in range(r0, r1) {
        for c in range(c0, c1) {
            x0 = c * TILE;
            z0 = r * TILE;
            x1 = x0 + TILE;
            z1 = z0 + TILE;
            sh = self.shade[r * COLS + c];
            kind = self.cell(c, r);
            if kind == 1 {
                v = 0.24 + 0.012 * sh;
                push_quad(out, x0, z0, x1, z1, 0.0, [v, v + 0.02, v + 0.05], 0.0);
                continue;
            }
            if kind == 3 {
                push_quad(out, x0, z0, x1, z1, -3.0, [0.12, 0.36 + 0.01 * sh, 0.62], 0.0);
                continue;
            }
            if kind == 2 {
                push_quad(out, x0, z0, x1, z1, 0.0, [0.36, 0.34, 0.32], 0.0);
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    if self.cell(c + dc, r + dr) == 3 {
                        if dc == 1 {
                            push_box(out, x1 - 2.0, 0.0, z0, x1, 5.0, z1, rail, rail, 0.0, 0.0);
                        } elif dc == -1 {
                            push_box(out, x0, 0.0, z0, x0 + 2.0, 5.0, z1, rail, rail, 0.0, 0.0);
                        } elif dr == 1 {
                            push_box(out, x0, 0.0, z1 - 2.0, x1, 5.0, z1, rail, rail, 0.0, 0.0);
                        } else {
                            push_box(out, x0, 0.0, z0, x1, 5.0, z0 + 2.0, rail, rail, 0.0, 0.0);
                        }
                    }
                }
                if (c + r) % 2 == 0 {
                    push_box(out, x0 + 10.0, -3.0, z0 + 10.0, x1 - 10.0, 0.0, z1 - 10.0, bank, bank, 0.0, 0.0);
                }
                continue;
            }
            park = near_water(self, c, r);
            push_quad(out, x0, z0, x1, z1, 1.6, [0.3, 0.52, 0.3] if park else [0.56, 0.56, 0.53], 0.0);
            nb = self.cell(c, r + 1);
            lo = -3.0 if nb == 3 else 0.0;
            if nb != 0 {
                push_vert(out, x0, lo, z1, 0.0, 0.0, 1.0, side, 0.0);
                push_vert(out, x1, lo, z1, 0.0, 0.0, 1.0, side, 0.0);
                push_vert(out, x1, 1.6, z1, 0.0, 0.0, 1.0, side, 0.0);
                push_vert(out, x0, lo, z1, 0.0, 0.0, 1.0, side, 0.0);
                push_vert(out, x1, 1.6, z1, 0.0, 0.0, 1.0, side, 0.0);
                push_vert(out, x0, 1.6, z1, 0.0, 0.0, 1.0, side, 0.0);
            }
            nb = self.cell(c, r - 1);
            lo = -3.0 if nb == 3 else 0.0;
            if nb != 0 {
                push_vert(out, x1, lo, z0, 0.0, 0.0, -1.0, side, 0.0);
                push_vert(out, x0, lo, z0, 0.0, 0.0, -1.0, side, 0.0);
                push_vert(out, x0, 1.6, z0, 0.0, 0.0, -1.0, side, 0.0);
                push_vert(out, x1, lo, z0, 0.0, 0.0, -1.0, side, 0.0);
                push_vert(out, x0, 1.6, z0, 0.0, 0.0, -1.0, side, 0.0);
                push_vert(out, x1, 1.6, z0, 0.0, 0.0, -1.0, side, 0.0);
            }
            nb = self.cell(c + 1, r);
            lo = -3.0 if nb == 3 else 0.0;
            if nb != 0 {
                push_vert(out, x1, lo, z1, 1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x1, lo, z0, 1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x1, 1.6, z0, 1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x1, lo, z1, 1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x1, 1.6, z0, 1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x1, 1.6, z1, 1.0, 0.0, 0.0, side, 0.0);
            }
            nb = self.cell(c - 1, r);
            lo = -3.0 if nb == 3 else 0.0;
            if nb != 0 {
                push_vert(out, x0, lo, z0, -1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x0, lo, z1, -1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x0, 1.6, z1, -1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x0, lo, z0, -1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x0, 1.6, z1, -1.0, 0.0, 0.0, side, 0.0);
                push_vert(out, x0, 1.6, z0, -1.0, 0.0, 0.0, side, 0.0);
            }
        }
    }
    for r in range(r0, r1) {
        for c in range(c0, c1) {
            if self.cell(c, r) != 3 {
                continue;
            }
            x0 = c * TILE;
            z0 = r * TILE;
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                nb = self.cell(c + dc, r + dr);
                if nb == 1 or nb == 2 {
                    if dc == 1 {
                        push_box(out, x0 + TILE - 1.0, -3.0, z0, x0 + TILE, 4.0, z0 + TILE, rail, [0.95, 0.75, 0.2], 0.0, 0.0);
                    } elif dc == -1 {
                        push_box(out, x0, -3.0, z0, x0 + 1.0, 4.0, z0 + TILE, rail, [0.95, 0.75, 0.2], 0.0, 0.0);
                    } elif dr == 1 {
                        push_box(out, x0, -3.0, z0 + TILE - 1.0, x0 + TILE, 4.0, z0 + TILE, rail, [0.95, 0.75, 0.2], 0.0, 0.0);
                    } else {
                        push_box(out, x0, -3.0, z0, x0 + TILE, 4.0, z0 + 1.0, rail, [0.95, 0.75, 0.2], 0.0, 0.0);
                    }
                }
            }
        }
    }
    return out;
}

impl Game.attach(canvas: any) {
    self.canvas = canvas;
    self.hud = document.createElement("canvas");
    self.hud.width = 960;
    self.hud.height = 640;
    self.ctx = self.hud.getContext("2d", {"willReadFrequently": True});
    self.city = document.createElement("canvas");
    self.city.width = COLS * 4;
    self.city.height = ROWS * 4;
    self.draw_city();
    sc = Scene();
    if sc.open(canvas) {
        base = self.build_city_mesh(False, -1, -1, 0, 0);
        sc.city = sc.upload(base);
        sc.city_n = int(len(base) / 10);
        r = 0;
        while r < ROWS {
            c = 0;
            while c < COLS {
                c1 = c + CHUNK if c + CHUNK < COLS else COLS;
                r1 = r + CHUNK if r + CHUNK < ROWS else ROWS;
                g = self.build_city_mesh(False, c, r, c1, r1);
                t = self.build_city_mesh(True, c, r, c1, r1);
                sc.chunks.append([(c + c1) * TILE / 2.0, (r + r1) * TILE / 2.0, sc.upload(g), int(len(g) / 10), sc.upload(t), int(len(t) / 10)]);
                c = c1;
            }
            r = r + CHUNK;
        }
        self.scene = sc;
    }
}

impl Game.follow_camera(dt: float) {
    d = self.angle - self.cam_yaw;
    while d > PI {
        d = d - 2.0 * PI;
    }
    while d < 0.0 - PI {
        d = d + 2.0 * PI;
    }
    self.cam_yaw = self.cam_yaw + d * (1.0 - Math.exp(0.0 - 4.0 * dt));
    pk = 1.0 - Math.exp(0.0 - 9.0 * dt);
    self.cam_x = self.cam_x + (self.x - self.cam_x) * pk;
    self.cam_y = self.cam_y + (self.y - self.cam_y) * pk;
    tb = 62.0 if self.on_foot else 105.0;
    th = 54.0 if self.on_foot else 96.0;
    bk = 1.0 - Math.exp(0.0 - 3.0 * dt);
    self.cam_back = self.cam_back + (tb - self.cam_back) * bk;
    self.cam_h = self.cam_h + (th - self.cam_h) * bk;
    if self.cam_mode == "first" {
        self.cam_blend = 1.0;
    } else {
        self.cam_blend = self.cam_blend * Math.exp(0.0 - 5.0 * dt);
        if self.cam_blend < 0.002 {
            self.cam_blend = 0.0;
        }
    }
}

impl Game.camera_pos -> list[float] {
    v = self.camera_view();
    return [v[0], v[1], v[2]];
}

impl Game.draw_car3d(px: float, py: float, ang: float, body: list[float], roof: list[float], cop: bool, lit: bool, cargo: bool, inside: bool) {
    sc = self.scene;
    if sc is None {
        return;
    }
    c = Math.cos(ang);
    s = Math.sin(ang);
    dark = [0.08, 0.08, 0.09];
    parts: list[list[any]] = [
        [0.0, 6.0, 0.0, 26.0, 6.0, 15.0, body, 0.0],
        [-2.0, 11.5, 0.0, 13.0, 5.0, 12.5, roof, 0.0],
        [4.8, 11.0, 0.0, 1.6, 3.6, 11.5, [0.18, 0.26, 0.34], 0.15],
        [8.0, 3.6, 7.6, 6.0, 6.0, 2.4, dark, 0.0],
        [8.0, 3.6, -7.6, 6.0, 6.0, 2.4, dark, 0.0],
        [-8.0, 3.6, 7.6, 6.0, 6.0, 2.4, dark, 0.0],
        [-8.0, 3.6, -7.6, 6.0, 6.0, 2.4, dark, 0.0],
        [13.1, 6.5, 4.6, 0.8, 2.2, 3.4, [1.0, 0.96, 0.7], 1.0],
        [13.1, 6.5, -4.6, 0.8, 2.2, 3.4, [1.0, 0.96, 0.7], 1.0],
        [-13.1, 6.5, 4.6, 0.8, 2.0, 3.2, [0.85, 0.08, 0.06], 0.8],
        [-13.1, 6.5, -4.6, 0.8, 2.0, 3.2, [0.85, 0.08, 0.06], 0.8]
    ];
    if inside {
        parts = [parts[0]] + parts[3:];
    }
    if cop {
        on = int(performance.now() / 120.0) % 2 == 0;
        red = [1.0, 0.15, 0.12] if (on and lit) else [0.45, 0.1, 0.1];
        blue = [0.2, 0.4, 1.0] if (lit and not on) else [0.1, 0.15, 0.45];
        e = 1.0 if lit else 0.0;
        parts.append([-2.0, 15.0, 3.2, 3.0, 2.0, 5.0, red, e]);
        parts.append([-2.0, 15.0, -3.2, 3.0, 2.0, 5.0, blue, e]);
        parts.append([0.0, 6.2, 7.6, 10.0, 3.0, 0.4, [0.95, 0.95, 0.95], 0.0]);
        parts.append([0.0, 6.2, -7.6, 10.0, 3.0, 0.4, [0.95, 0.95, 0.95], 0.0]);
    } elif cargo and not inside {
        parts.append([-2.0, 16.5, 0.0, 8.0, 5.0, 8.0, [0.78, 0.53, 0.2], 0.0]);
    }
    for p in parts {
        lx: float = p[0];
        lz: float = p[2];
        sc.box(px + c * lx - s * lz, p[1], py + s * lx + c * lz, c, s, p[3], p[4], p[5], p[6], p[7]);
    }
}

impl Game.draw_scene {
    sc = self.scene;
    if sc is None {
        return;
    }
    view = self.camera_view();
    cam = [view[0], view[1], view[2]];
    first = self.cam_blend > 0.5;
    fdx = view[3] - view[0];
    fdz = view[5] - view[2];
    fl = Math.sqrt(fdx * fdx + fdz * fdz);
    if fl < 0.001 {
        fdx = Math.cos(self.angle);
        fdz = Math.sin(self.angle);
        fl = 1.0;
    }
    fdx = fdx / fl;
    fdz = fdz / fl;
    near = 1.5 if first else 4.0;
    vp = mat_mul(perspective(PI / 3.2, 1.5, near, 4000.0), look_at(cam[0], cam[1], cam[2], view[3], view[4], view[5]));
    if first {
        sc.begin(vp, cam[0], cam[1], cam[2], cam[0] + fdx * 0.5, cam[1], cam[2] + fdz * 0.5);
    } else {
        sc.begin(vp, cam[0], cam[1], cam[2], self.x, 8.0, self.y);
    }
    ident = model(0.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0);
    gl = sc.gl;
    sc.batch = [];
    glow: list[float] = [];
    now = performance.now() / 1000.0;
    pulse = 0.5 + 0.5 * Math.sin(now * 6.0);
    chasing = self.running and self.chasing;
    for cop in self.cops {
        self.draw_car3d(cop.x, cop.y, cop.ang, [0.11, 0.16, 0.42], [0.93, 0.93, 0.95], True, chasing, False, False);
        sc.add(sc.t_cyl, model(cop.x, 0.25, cop.y, 1.0, 0.0, 15.0, 0.1, 15.0), [0.13, 0.14, 0.16], 1.0, sc.batch);
    }
    body = [0.88, 0.25, 0.16] if not self.touching else [1.0, 0.55, 0.42];
    roof = [1.0, 0.83, 0.3] if self.target is not None else [0.48, 0.12, 0.07];
    for car in self.cars {
        mine = car.id == self.car_id and not self.on_foot;
        if mine {
            self.draw_car3d(self.x, self.y, self.angle, body, roof, False, False, self.target is not None, first);
        } else {
            dx = car.x - cam[0];
            dz = car.y - cam[2];
            if dx * dx + dz * dz > 1500.0 * 1500.0 or dx * fdx + dz * fdz < -60.0 {
                continue;
            }
            cr = [car.col[0] * 0.55, car.col[1] * 0.55, car.col[2] * 0.55];
            self.draw_car3d(car.x, car.y, car.ang, car.col, cr, False, False, False, False);
        }
        sc.add(sc.t_cyl, model(car.x, 0.25, car.y, 1.0, 0.0, 15.0, 0.1, 15.0), [0.13, 0.14, 0.16], 1.0, sc.batch);
    }
    for pp in self.people {
        dx = pp.x - cam[0];
        dz = pp.y - cam[2];
        if dx * dx + dz * dz > 1100.0 * 1100.0 or dx * fdx + dz * fdz < -40.0 {
            continue;
        }
        self.draw_walker(pp.x, pp.y, pp.ang, pp.phase, True, pp.shirt, pp.pants);
        sc.add(sc.t_cyl, model(pp.x, 0.25, pp.y, 1.0, 0.0, 5.0, 0.1, 5.0), [0.13, 0.14, 0.16], 1.0, sc.batch);
    }
    for hh in self.helis {
        self.draw_heli(hh);
        sl = 0.10 + 0.05 * pulse;
        sc.add(sc.t_cyl, model(self.x, 0.4, self.y, 1.0, 0.0, 26.0, 0.4, 26.0), [sl, sl, sl * 0.8], 1.0, glow);
    }
    self.draw_sites(cam);
    if self.on_foot and self.weapon != "" and not first {
        wc = Math.cos(self.angle);
        ws = Math.sin(self.angle);
        sc.box(self.x + wc * 3.0 - ws * 4.6, 9.0, self.y + ws * 3.0 + wc * 4.6, wc, ws, 7.0, 2.0, 1.4, [0.08, 0.08, 0.1], 0.0);
    }
    if self.on_foot {
        if not first {
            self.draw_person(self.x, self.y, self.angle, self.walk_phase, self.target is not None);
        }
        sc.add(sc.t_cyl, model(self.x, 0.25, self.y, 1.0, 0.0, 6.0, 0.1, 6.0), [0.13, 0.14, 0.16], 1.0, sc.batch);
    }
    p = self.pickup;
    if p is not None {
        bob = 13.0 + 3.0 * Math.sin(now * 3.0);
        spin = now * 1.6;
        cs = Math.cos(spin);
        sn = Math.sin(spin);
        sc.box(p.x, bob, p.y, cs, sn, 14.0, 14.0, 14.0, [0.78, 0.53, 0.2], 0.0);
        sc.box(p.x, bob, p.y, cs, sn, 14.6, 3.0, 14.6, [0.36, 0.23, 0.08], 0.0);
        sc.box(p.x, bob, p.y, cs, sn, 3.0, 14.6, 14.6, [0.36, 0.23, 0.08], 0.0);
        hr = 16.0 + 4.0 * pulse;
        ha = 0.25 + 0.2 * pulse;
        sc.add(sc.t_cyl, model(p.x, 0.3, p.y, 1.0, 0.0, hr, 0.4, hr), [ha, 0.78 * ha, 0.16 * ha], 1.0, glow);
    }
    tg = self.target;
    if tg is not None {
        rr = 13.0 + 2.0 * pulse;
        sc.add(sc.t_ring, model(tg.x, 0.0, tg.y, 1.0, 0.0, rr, 3.0, rr), [0.24, 0.9, 0.47], 0.55, sc.batch);
        sc.add(sc.t_cyl, model(tg.x, 0.0, tg.y, 1.0, 0.0, 4.0, 1.2, 4.0), [0.24, 0.9, 0.47], 0.8, sc.batch);
        spin = now * 1.2;
        sc.box(tg.x, 30.0 + 3.0 * pulse, tg.y, Math.cos(spin), Math.sin(spin), 6.0, 6.0, 6.0, [0.3, 1.0, 0.55], 0.9);
        hr = 18.0 + 4.0 * pulse;
        ha = 0.2 + 0.2 * pulse;
        sc.add(sc.t_cyl, model(tg.x, 0.3, tg.y, 1.0, 0.0, hr, 0.4, hr), [0.24 * ha, 0.9 * ha, 0.47 * ha], 1.0, glow);
    }
    goal = self.target if self.target is not None else self.pickup;
    gcol = [0.24, 0.9, 0.47] if self.target is not None else [1.0, 0.78, 0.16];
    if goal is not None and self.running {
        a = Math.atan2(goal.y - self.y, goal.x - self.x);
        if first {
            ax = cam[0] + fdx * 34.0;
            az = cam[2] + fdz * 34.0;
            sc.add(sc.t_arrow, model(ax, cam[1] + 1.5, az, Math.cos(a), Math.sin(a), 5.0, 2.5, 5.0), gcol, 0.6, sc.batch);
        } else {
            ah = 22.0 if self.on_foot else 26.0;
            sc.add(sc.t_arrow, model(self.x, ah, self.y, Math.cos(a), Math.sin(a), 16.0, 8.0, 16.0), gcol, 0.6, sc.batch);
        }
    }
    if goal is not None {
        ba = 0.16 + 0.08 * pulse;
        sc.add(sc.t_cyl, model(goal.x, 0.0, goal.y, 1.0, 0.0, 9.0, 240.0, 9.0), [gcol[0] * ba, gcol[1] * ba, gcol[2] * ba], 1.0, glow);
    }
    sc.flush(sc.batch);
    fx = fdx;
    fz = fdz;
    seen: list[any] = [];
    for ch in sc.chunks {
        dx: float = ch[0] - cam[0];
        dz: float = ch[1] - cam[2];
        ahead = dx * fx + dz * fz;
        if ahead < -240.0 or dx * dx + dz * dz > 1650.0 * 1650.0 {
            continue;
        }
        side = abs(dz * fx - dx * fz);
        if side > ahead * 1.05 + 260.0 {
            continue;
        }
        seen.append(ch);
    }
    sc.use_prog(sc.walls);
    for ch in seen {
        if ch[5] > 0 {
            sc.draw_mesh(ch[4], ch[5], ident, [1.0, 1.0, 1.0], 0.0, 1.0);
        }
    }
    sc.use_prog(sc.plain);
    for ch in seen {
        if ch[3] > 0 {
            sc.draw_mesh(ch[2], ch[3], ident, [1.0, 1.0, 1.0], 0.0, 1.0);
        }
    }
    sc.draw_mesh(sc.city, sc.city_n, ident, [1.0, 1.0, 1.0], 0.0, 1.0);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE);
    gl.depthMask(False);
    gl.disable(gl.CULL_FACE);
    sc.flush(glow);
    gl.depthMask(True);
    gl.disable(gl.BLEND);
}

impl Game.draw {
    now = performance.now();
    self.advance(now);
    self.frame_angle = self.angle;
    self.draw_mini();
    if self.scene is None {
        return;
    }
    key = self.hud_key();
    if not self.running and key == self.hud_sig and now - self.last_draw < 125.0 {
        return;
    }
    self.last_draw = now;
    self.draw_scene();
    fresh = key != self.hud_sig;
    if fresh {
        self.hud_sig = key;
        self.draw_hud();
    }
    rects: list[list[float]] = [[0.0, 0.0, 960.0, 34.0], [0.0, 612.0, 690.0, 640.0], [744.0, 40.0, 956.0, 92.0]];
    if not self.running {
        rects.append([180.0, 210.0, 780.0, 430.0]);
    } elif self.flash > 0.0 and self.flash_text != "" {
        rects.append([330.0, 290.0, 630.0, 340.0]);
    }
    self.scene.draw_hud(self.hud, fresh, rects);
}

impl Game.draw_minimap(g: any) {
}

impl near_water(gm: Game, c: int, r: int) -> bool {
    for dr in [-1, 0, 1] {
        for dc in [-1, 0, 1] {
            if gm.cell(c + dc, r + dr) == 3 {
                return True;
            }
        }
    }
    return False;
}

impl Game.attach_minimap(el: any) {
    self.mini = el;
    self.draw_mini();
}

impl Game.draw_mini {
    el = self.mini;
    if el is None or self.city is None {
        return;
    }
    g: any = el.getContext("2d");
    mw = el.width;
    mh = el.height;
    k = mw / W;
    g.clearRect(0, 0, mw, mh);
    g.drawImage(self.city, 0, 0, mw, mh);
    g.strokeStyle = "rgba(255,255,255,0.45)";
    g.lineWidth = 1;
    g.strokeRect(self.cam_x * k - 30.0, self.cam_y * k - 20.0, 60.0, 40.0);
    for car in self.cars {
        if car.id != self.car_id or self.on_foot {
            g.fillStyle = "#d8dce6" if car.driving else "#8f97a8";
            g.fillRect(car.x * k - 2.0, car.y * k - 2.0, 4, 4);
        }
    }
    for st in self.stores + self.stations {
        g.fillStyle = "#ff8c1a" if st.kind == "weapons" else "#3d6bff";
        g.fillRect(st.x * k - 2.5, st.y * k - 2.5, 5, 5);
    }
    g.fillStyle = "#ffe066";
    for pp in self.people {
        g.fillRect(pp.x * k - 1.5, pp.y * k - 1.5, 3, 3);
    }
    for cop in self.cops {
        g.fillStyle = "#ffffff";
        g.fillRect(cop.x * k - 3.5, cop.y * k - 3.5, 7, 7);
        g.fillStyle = "#ff3b3b" if (self.chasing and int(performance.now() / 200.0) % 2 == 0) else "#2f6bff";
        g.fillRect(cop.x * k - 2.5, cop.y * k - 2.5, 5, 5);
    }
    for hh in self.helis {
        g.save();
        g.translate(hh.x * k, hh.y * k);
        g.rotate(hh.rotor * 0.3);
        g.fillStyle = "#111318";
        g.fillRect(-6, -1.5, 12, 3);
        g.fillRect(-1.5, -6, 3, 12);
        g.restore();
        g.fillStyle = "#ff3b3b" if int(performance.now() / 250.0) % 2 == 0 else "#2f6bff";
        g.beginPath();
        g.arc(hh.x * k, hh.y * k, 2.5, 0, PI * 2);
        g.fill();
    }
    if self.on_foot {
        g.fillStyle = "#ffffff";
        g.beginPath();
        g.arc(self.x * k, self.y * k, 4.5, 0, PI * 2);
        g.fill();
        g.fillStyle = "#1fd0e0";
        g.beginPath();
        g.arc(self.x * k, self.y * k, 3.0, 0, PI * 2);
        g.fill();
        return;
    }
    g.save();
    g.translate(self.x * k, self.y * k);
    g.rotate(self.angle);
    g.fillStyle = "#ffffff";
    g.beginPath();
    g.moveTo(8, 0);
    g.lineTo(-5, -5.5);
    g.lineTo(-5, 5.5);
    g.closePath();
    g.fill();
    g.fillStyle = "#ff5a1e";
    g.beginPath();
    g.moveTo(6, 0);
    g.lineTo(-3.5, -3.8);
    g.lineTo(-3.5, 3.8);
    g.closePath();
    g.fill();
    g.restore();
}

impl Game.hud_key -> str {
    left = int(Math.ceil(ROUND_SECONDS - self.t));
    fl = self.flash_text if self.flash > 0.0 else "";
    parts: list[str] = [
        str(left), str(self.lives), str(self.score), str(self.deliveries),
        str(int(abs(self.speed) / 2.0)), str(self.running), str(self.over), fl,
        str(self.pickup is not None), str(self.target is not None),
        str(self.on_foot), self.cam_mode, str(self.wanted), self.weapon,
        str(self.arrests), str(self.near_store() is not None)
    ];
    return ",".join(parts);
}

impl Scene.next_buf -> any {
    self.dyn_at = (self.dyn_at + 1) % len(self.dyns);
    return self.dyns[self.dyn_at];
}
