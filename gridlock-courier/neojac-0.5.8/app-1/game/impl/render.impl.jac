impl init_gl(canvas: any) -> bool {
    opts = new(js_global("Object"));
    js_set_item(opts, "antialias", False);
    js_set_item(opts, "preserveDrawingBuffer", False);
    js_set_item(opts, "alpha", False);
    js_set_item(opts, "stencil", True);
    js_set_item(opts, "powerPreference", "high-performance");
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
    info = c.getExtension("WEBGL_debug_renderer_info");
    if info {
        name = str(c.getParameter(info.UNMASKED_RENDERER_WEBGL)).lower();
        soft_gl = "swiftshader" in name or "llvmpipe" in name or "software" in name;
    }
    vs = """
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
uniform vec2 uShInv;
varying vec3 vAmb;
varying vec3 vUvf;
#ifdef SHADOW
varying vec3 vDif;
varying vec3 vSh;
#endif
void main() {
    vec4 w = uModel * vec4(aPos, 1.0);
    mat3 r = mat3(uModel[0].xyz, uModel[1].xyz, uModel[2].xyz);
    vec3 n = normalize(r * (aNor / (uScale * uScale)) + vec3(0.0, 0.00001, 0.0));
    float d = max(dot(n, uSun), 0.0) * 0.92;
    vec3 sky = mix(vec3(0.44, 0.40, 0.36), vec3(0.60, 0.70, 0.90), 0.5 + 0.5 * n.y) * 0.68;
    vec3 sun = vec3(1.0, 0.94, 0.82);
    vec3 base = aCol * uTint;
    vUvf = vec3(aUvw.xy, clamp((length(w.xyz - uEye) - 330.0) / 600.0, 0.0, 1.0));
#ifdef SHADOW
    vAmb = base * sky + uEmit;
    vDif = base * sun * d;
    vSh = vec3((w.xz + n.xz * 2.2) * uShInv, w.y);
#else
    vAmb = base * (sky + sun * (d * aUvw.z)) + uEmit;
#endif
    gl_Position = uVP * w;
}
""";
    fs = """
precision mediump float;
uniform sampler2D uTex;
uniform sampler2D uShadow;
uniform vec3 uFog;
uniform float uAlpha;
uniform float uCast;
varying vec3 vAmb;
varying vec3 vUvf;
#ifdef SHADOW
varying vec3 vDif;
varying vec3 vSh;
#endif
void main() {
    float a = 1.0;
#ifdef SHADOW
    float h = texture2D(uShadow, vSh.xy).r * 182.143 - 8.0;
    float lit = clamp((vSh.z + 1.9 - h) * 0.667, 0.0, 1.0);
    vec3 c = vAmb + vDif * lit;
#ifdef ACTOR
    a = uAlpha * mix(1.0, lit, uCast);
#endif
#else
    vec3 c = vAmb;
#endif
#ifdef TEX
    c *= texture2D(uTex, vUvf.xy).rgb;
#endif
    gl_FragColor = vec4(mix(c, uFog, vUvf.z), a);
}
""";
    prog = link("#define SHADOW\n#define ACTOR\n" + vs, "#define SHADOW\n#define ACTOR\n" + fs);
    flat_prog = link(vs, fs);
    tex_prog = link("#define TEX\n" + vs, "#define TEX\n" + fs);
    ground_prog = link("#define SHADOW\n#define TEX\n" + vs, "#define SHADOW\n#define TEX\n" + fs);
    water_prog = link("""
attribute vec3 aPos;
attribute vec3 aUvw;
uniform mat4 uVP;
uniform vec3 uEye;
uniform vec2 uShInv;
uniform float uTime;
varying vec4 vUv;
varying vec4 vSh;
varying float vFr;
void main() {
    vec3 v = normalize(uEye - aPos);
    vFr = pow(1.0 - max(v.y, 0.0), 3.0);
    vUv = vec4(aUvw.xy + uTime * vec2(0.020, 0.011), aUvw.xy * 1.7 + uTime * vec2(-0.016, 0.019));
    float fog = clamp((length(aPos - uEye) - 330.0) / 600.0, 0.0, 1.0);
    vSh = vec4(aPos.xz * uShInv, aPos.y, fog);
    gl_Position = uVP * vec4(aPos, 1.0);
}
""", """
precision mediump float;
uniform sampler2D uTex;
uniform sampler2D uShadow;
uniform vec3 uFog;
uniform vec3 uSky;
varying vec4 vUv;
varying vec4 vSh;
varying float vFr;
void main() {
    float h = texture2D(uShadow, vSh.xy).r * 182.143 - 8.0;
    float lit = clamp((vSh.z + 1.9 - h) * 0.667, 0.0, 1.0);
    float r = texture2D(uTex, vUv.xy).r * texture2D(uTex, vUv.zw).g * 1.7;
    vec3 c = mix(vec3(0.05, 0.23, 0.31), vec3(0.20, 0.50, 0.58), r);
    c = mix(c, uSky, vFr * 0.7);
    c += vec3(1.0, 0.96, 0.84) * smoothstep(0.60, 0.95, r) * 0.6 * lit;
    c *= 0.58 + 0.42 * lit;
    gl_FragColor = vec4(mix(c, uFog, vSh.w), 1.0);
}
""");
    sky_prog = link("""
attribute vec3 aPos;
attribute vec3 aUvw;
uniform mat4 uVP;
uniform vec3 uEye;
varying vec2 vT;
void main() {
    vT = aUvw.xy;
    vec4 p = uVP * vec4(uEye + aPos * 600.0, 1.0);
    gl_Position = p.xyww;
}
""", """
precision mediump float;
uniform sampler2D uTex;
varying vec2 vT;
void main() {
    gl_FragColor = vec4(texture2D(uTex, vT).rgb, 1.0);
}
""");
    if prog is None
        or water_prog is None
        or sky_prog is None
        or flat_prog is None
        or tex_prog is None
        or ground_prog is None
    {
        return False;
    }
    for name in ["aPos", "aNor", "aCol", "aUvw"] {
        attr[name] = int(gl.getAttribLocation(prog, name));
        wattr[name] = int(gl.getAttribLocation(water_prog, name));
        sattr[name] = int(gl.getAttribLocation(sky_prog, name));
    }
    names = [
        "uVP",
        "uModel",
        "uScale",
        "uTex",
        "uShadow",
        "uTint",
        "uEmit",
        "uSun",
        "uEye",
        "uFog",
        "uAlpha",
        "uCast",
        "uShInv",
    ];
    locate(prog, names, uni);
    locate(flat_prog, names, funi);
    locate(tex_prog, names, tuni);
    locate(ground_prog, names, guni);
    locate(water_prog, ["uVP", "uTex", "uShadow", "uEye", "uFog", "uSky", "uShInv", "uTime"], wuni);
    locate(sky_prog, ["uVP", "uTex", "uEye"], suni);
    white = new_canvas(2, 2);
    wc = white.getContext("2d");
    wc.fillStyle = "#ffffff";
    wc.fillRect(0, 0, 2, 2);
    white_tex = make_tex(white);
    mat_tex = [
        white_tex,
        make_tex(paint_asphalt()),
        make_tex(paint_pave()),
        make_tex(paint_grass()),
        make_tex(paint_office()),
        make_tex(paint_brick()),
        make_tex(paint_stucco()),
        make_tex(paint_shop()),
        make_tex(paint_roof()),
        make_tex(paint_signs()),
        make_tex(paint_water()),
        white_tex,
        make_tex(paint_road(False)),
        make_tex(paint_road(True)),
    ];
    az = Math.atan2(SUN[2], SUN[0]);
    if az < 0.0 {
        az += Math.PI * 2.0;
    }
    el = Math.asin(SUN[1]) * 180.0 / Math.PI;
    sky_tex = make_tex(paint_sky(az / (Math.PI * 2.0), 1.0 - (el + 6.0) / 96.0));
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    tex_count = len(mat_tex) - 1;
    ident = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0];
    build_shapes();
    build_car();
    build_heli();
    build_sky();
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
    gl.bindAttribLocation(p, 0, "aPos");
    gl.bindAttribLocation(p, 1, "aNor");
    gl.bindAttribLocation(p, 2, "aCol");
    gl.bindAttribLocation(p, 3, "aUvw");
    gl.linkProgram(p);
    if not gl.getProgramParameter(p, gl.LINK_STATUS) {
        js_global("console").error("program: " + str(gl.getProgramInfoLog(p)));
        return None;
    }
    return p;
}

impl locate(p: any, names: list[str], into: dict[str, any]) {
    for name in names {
        into[name] = gl.getUniformLocation(p, name);
    }
}

impl upload(data: list[float]) -> Mesh {
    m = Mesh();
    if len(data) == 0 {
        return m;
    }
    m.buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    gl.bufferData(gl.ARRAY_BUFFER, new(js_global("Float32Array"), js_array(data)), gl.STATIC_DRAW);
    m.count = len(data) // FLOATS;
    bound_buf = None;
    return m;
}

impl make_tex(cv: any) -> any {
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

impl build_city(g: Game) {
    city = build_city_data(g);
    chunk_mesh = [];
    for parts in city.parts {
        row: list[Mesh] = [];
        for data in parts {
            row.append(upload(data));
        }
        chunk_mesh.append(row);
    }
    outer_mesh = [];
    for data in city.outer {
        outer_mesh.append(upload(data));
    }
    chunk_x = city.cx;
    chunk_z = city.cz;
    shadow_tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, shadow_tex);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    gl.texImage2D(
        gl.TEXTURE_2D,
        0,
        gl.LUMINANCE,
        city.sw,
        city.sh,
        0,
        gl.LUMINANCE,
        gl.UNSIGNED_BYTE,
        city.shadow,
    );
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
}

impl build_shapes {
    white = [1.0, 1.0, 1.0];
    v: list[float] = [];
    add_box(v, -0.5, -0.5, -0.5, 0.5, 0.5, 0.5, white, white, 0.0);
    quad(
        v,
        [[-0.5, -0.5, -0.5], [-0.5, -0.5, 0.5], [0.5, -0.5, 0.5], [0.5, -0.5, -0.5]],
        [0.0, -1.0, 0.0],
        white,
        [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
        0.0,
    );
    box_mesh = upload(v);
    d: list[float] = [];
    prism(d, 0.0, 0.0, 1.0, 1.0, 0.0, 1.0, 24, white, white, 0.0);
    disc_mesh = upload(d);
    a: list[float] = [];
    pts = [[1.0, 0.0], [-0.6, -0.7], [-0.25, 0.0], [-0.6, 0.7]];
    for y in [0.15, -0.15] {
        n = [0.0, 1.0 if y > 0.0 else -1.0, 0.0];
        for t3 in [[0, 1, 2], [0, 2, 3]] {
            for k in t3 {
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

impl build_car {
    white = [1.0, 1.0, 1.0];
    shade = [0.90, 0.90, 0.90];
    b: list[float] = [];
    frustum(b, [-11.7, 11.7, -6.3, 6.3], 2.3, [-12.0, 12.0, -6.5, 6.5], 5.2, shade, white, 0.0);
    frustum(b, [-12.0, 12.0, -6.5, 6.5], 5.2, [-11.4, 11.1, -6.1, 6.1], 8.1, white, white, 0.0);
    car_body = upload(b);
    t: list[float] = [];
    frustum(t, [-6.95, 1.95, -5.25, 5.25], 12.05, [-6.4, 1.3, -4.8, 4.8], 12.8, white, white, 0.0);
    frustum(t, [-3.1, -2.1, -6.0, 6.0], 8.1, [-3.1, -2.1, -5.27, 5.27], 12.1, white, white, 0.0);
    frustum(t, [-9.1, -8.3, -6.0, 6.0], 8.1, [-7.0, -6.4, -5.27, 5.27], 12.1, white, white, 0.0);
    frustum(t, [3.9, 4.7, -6.0, -5.2], 8.1, [1.5, 2.0, -5.27, -4.7], 12.1, white, white, 0.0);
    frustum(t, [3.9, 4.7, 5.2, 6.0], 8.1, [1.5, 2.0, 4.7, 5.27], 12.1, white, white, 0.0);
    car_top = upload(t);
    gl_side = [0.12, 0.17, 0.24];
    gl_top = [0.16, 0.22, 0.30];
    g: list[float] = [];
    frustum(g, [-9.0, 4.6, -5.95, 5.95], 8.1, [-6.9, 1.9, -5.2, 5.2], 12.1, gl_side, gl_top, 0.0);
    car_glass = upload(g);
    dark = [0.13, 0.13, 0.14];
    black = [0.05, 0.05, 0.06];
    plate = [0.92, 0.92, 0.88];
    r: list[float] = [];
    add_box(r, 11.5, 2.4, -6.4, 12.6, 4.5, 6.4, dark, [0.2, 0.2, 0.21], 0.0);
    add_box(r, -12.6, 2.4, -6.4, -11.5, 4.5, 6.4, dark, [0.2, 0.2, 0.21], 0.0);
    add_box(r, 11.8, 4.6, -3.2, 12.12, 5.5, 3.2, black, black, 0.0);
    add_box(r, 12.5, 2.9, -1.9, 12.72, 4.0, 1.9, plate, plate, 0.0);
    add_box(r, -12.72, 2.9, -1.9, -12.5, 4.0, 1.9, plate, plate, 0.0);
    for wx in [-7.4, 7.4] {
        add_box(r, wx - 3.8, 2.3, -6.62, wx + 3.8, 6.7, -6.2, black, black, 0.0);
        add_box(r, wx - 3.8, 2.3, 6.2, wx + 3.8, 6.7, 6.62, black, black, 0.0);
    }
    add_box(r, 3.4, 8.2, -7.5, 4.5, 9.3, -6.0, dark, dark, 0.0);
    add_box(r, 3.4, 8.2, 6.0, 4.5, 9.3, 7.5, dark, dark, 0.0);
    car_trim = upload(r);
    lamp = [1.0, 0.97, 0.85];
    h: list[float] = [];
    add_box(h, 11.5, 5.6, -6.0, 12.16, 7.0, -3.5, lamp, lamp, 0.0);
    add_box(h, 11.5, 5.6, 3.5, 12.16, 7.0, 6.0, lamp, lamp, 0.0);
    car_head = upload(h);
    red = [0.85, 0.08, 0.08];
    tl: list[float] = [];
    add_box(tl, -12.16, 5.6, -6.05, -11.5, 6.9, -3.3, red, red, 0.0);
    add_box(tl, -12.16, 5.6, 3.3, -11.5, 6.9, 6.05, red, red, 0.0);
    car_tail = upload(tl);
    tyre = [0.07, 0.07, 0.08];
    hub_a = [0.78, 0.79, 0.82];
    hub_b = [0.22, 0.22, 0.24];
    segs = 8;
    hw = 1.3;
    rr = WHEEL_R;
    hr = 1.9;
    for sd in [-1.0, 1.0] {
        w: list[float] = [];
        nz = [0.0, 0.0, sd];
        zz = sd * hw;
        for i in range(segs) {
            a0 = Math.PI * 2.0 * float(i) / float(segs);
            a1 = Math.PI * 2.0 * float(i + 1) / float(segs);
            c0 = Math.cos(a0);
            s0 = Math.sin(a0);
            c1 = Math.cos(a1);
            s1 = Math.sin(a1);
            n0 = [c0, s0, 0.0];
            n1 = [c1, s1, 0.0];
            vert(w, c0 * rr, s0 * rr, -hw, n0, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * rr, s1 * rr, -hw, n1, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * rr, s1 * rr, hw, n1, tyre, 0.0, 0.0, 0.0);
            vert(w, c0 * rr, s0 * rr, -hw, n0, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * rr, s1 * rr, hw, n1, tyre, 0.0, 0.0, 0.0);
            vert(w, c0 * rr, s0 * rr, hw, n0, tyre, 0.0, 0.0, 0.0);
            hub = hub_a if i % 2 == 0 else hub_b;
            vert(w, 0.0, 0.0, zz * 1.05, nz, hub, 0.0, 0.0, 0.0);
            vert(w, c0 * hr, s0 * hr, zz, nz, hub, 0.0, 0.0, 0.0);
            vert(w, c1 * hr, s1 * hr, zz, nz, hub, 0.0, 0.0, 0.0);
            vert(w, c0 * hr, s0 * hr, zz, nz, tyre, 0.0, 0.0, 0.0);
            vert(w, c0 * rr, s0 * rr, zz, nz, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * rr, s1 * rr, zz, nz, tyre, 0.0, 0.0, 0.0);
            vert(w, c0 * hr, s0 * hr, zz, nz, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * rr, s1 * rr, zz, nz, tyre, 0.0, 0.0, 0.0);
            vert(w, c1 * hr, s1 * hr, zz, nz, tyre, 0.0, 0.0, 0.0);
        }
        if sd < 0.0 {
            wheel_l = upload(w);
        } else {
            wheel_r = upload(w);
        }
    }
    blue = [0.08, 0.18, 0.62];
    navy = [0.05, 0.07, 0.16];
    p: list[float] = [];
    add_box(p, -9.6, 4.0, -6.62, 9.6, 6.2, -6.4, blue, blue, 0.0);
    add_box(p, -9.6, 4.0, 6.4, 9.6, 6.2, 6.62, blue, blue, 0.0);
    for k in range(6) {
        x0 = -9.0 + float(k) * 3.2;
        add_box(p, x0, 6.2, -6.6, x0 + 1.6, 6.9, -6.38, [0.95, 0.85, 0.15], white, 0.0);
        add_box(p, x0, 6.2, 6.38, x0 + 1.6, 6.9, 6.6, [0.95, 0.85, 0.15], white, 0.0);
    }
    frustum(p, [4.9, 11.2, -6.0, 6.0], 8.1, [4.9, 11.0, -5.9, 5.9], 8.22, navy, navy, 0.0);
    frustum(p, [-11.3, -9.3, -6.0, 6.0], 8.1, [-11.3, -9.3, -5.9, 5.9], 8.22, navy, navy, 0.0);
    add_box(p, -4.0, 12.8, -4.4, -1.2, 13.3, 4.4, dark, dark, 0.0);
    add_box(p, 12.6, 2.6, -4.6, 13.0, 6.4, -4.0, black, black, 0.0);
    add_box(p, 12.6, 2.6, 4.0, 13.0, 6.4, 4.6, black, black, 0.0);
    add_box(p, 12.6, 5.6, -4.6, 13.0, 6.4, 4.6, black, black, 0.0);
    police_trim = upload(p);
    br: list[float] = [];
    add_box(br, -3.7, 13.3, -4.2, -1.5, 14.6, -0.3, white, white, 0.0);
    bar_red = upload(br);
    bb: list[float] = [];
    add_box(bb, -3.7, 13.3, 0.3, -1.5, 14.6, 4.2, white, white, 0.0);
    bar_blue = upload(bb);
}

impl build_heli {
    body = [0.10, 0.16, 0.42];
    white = [0.92, 0.92, 0.94];
    dark = [0.16, 0.17, 0.19];
    b: list[float] = [];
    frustum(b, [-8.0, 8.5, -3.6, 3.6], -5.5, [-10.0, 11.5, -5.4, 5.4], -1.0, white, white, 0.0);
    frustum(b, [-10.0, 6.0, -5.4, 5.4], -1.0, [-8.0, 4.5, -3.8, 3.8], 5.6, body, body, 0.0);
    hexa(
        b,
        [[-8.5, -1.5, -2.6], [-8.5, 4.6, -2.6], [-8.5, 4.6, 2.6], [-8.5, -1.5, 2.6]],
        [[-31.0, 1.6, -0.8], [-31.0, 4.0, -0.8], [-31.0, 4.0, 0.8], [-31.0, 1.6, 0.8]],
        body,
        0.0,
    );
    hexa(
        b,
        [[-26.5, 3.6, -0.4], [-31.5, 3.6, -0.4], [-31.5, 3.6, 0.4], [-26.5, 3.6, 0.4]],
        [[-30.0, 11.5, -0.3], [-33.5, 11.5, -0.3], [-33.5, 11.5, 0.3], [-30.0, 11.5, 0.3]],
        white,
        0.0,
    );
    add_box(b, -30.5, 3.0, -4.0, -27.5, 3.5, 4.0, body, body, 0.0);
    add_box(b, -2.2, 5.6, -2.0, 2.6, 7.4, 2.0, dark, dark, 0.0);
    add_box(b, -0.6, 7.4, -0.6, 0.6, 9.4, 0.6, dark, dark, 0.0);
    for oz in [-5.2, 5.2] {
        add_box(b, -9.0, -9.6, oz - 0.5, 10.0, -8.7, oz + 0.5, dark, dark, 0.0);
        add_box(b, -5.5, -8.7, oz - 0.4, -4.7, -5.0, oz + 0.4, dark, dark, 0.0);
        add_box(b, 4.7, -8.7, oz - 0.4, 5.5, -5.0, oz + 0.4, dark, dark, 0.0);
    }
    add_box(b, 7.0, -6.6, -1.0, 9.0, -5.4, 1.0, [1.6, 1.6, 1.3], [1.6, 1.6, 1.3], 0.0);
    for k in range(4) {
        x0 = -7.0 + float(k) * 3.4;
        add_box(b, x0, -0.6, -5.48, x0 + 1.7, 0.6, -5.3, [0.95, 0.85, 0.15], white, 0.0);
        add_box(b, x0, -0.6, 5.3, x0 + 1.7, 0.6, 5.48, [0.95, 0.85, 0.15], white, 0.0);
    }
    heli_body = upload(b);
    glass = [0.20, 0.34, 0.48];
    g: list[float] = [];
    frustum(
        g, [5.5, 12.6, -5.0, 5.0], -1.0, [4.0, 8.0, -3.5, 3.5], 5.2, glass, [0.30, 0.46, 0.60], 0.0
    );
    heli_glass = upload(g);
}

impl build_sky {
    v: list[float] = [];
    els = [-35.0, -6.0, 0.0, 5.0, 12.0, 24.0, 42.0, 65.0, 90.0];
    segs = 24;
    n = [0.0, 1.0, 0.0];
    c = [1.0, 1.0, 1.0];
    for j in range(len(els) - 1) {
        e0 = els[j] * Math.PI / 180.0;
        e1 = els[j + 1] * Math.PI / 180.0;
        v0 = min(0.996, 1.0 - (els[j] + 6.0) / 96.0);
        v1 = min(0.996, 1.0 - (els[j + 1] + 6.0) / 96.0);
        for i in range(segs) {
            u0 = float(i) / float(segs);
            u1 = float(i + 1) / float(segs);
            a0 = u0 * Math.PI * 2.0;
            a1 = u1 * Math.PI * 2.0;
            pts = [[a0, e0, u0, v0], [a1, e0, u1, v0], [a1, e1, u1, v1], [a0, e1, u0, v1]];
            for k in [0, 1, 2, 0, 2, 3] {
                q = pts[k];
                vert(
                    v,
                    Math.cos(q[1]) * Math.cos(q[0]),
                    Math.sin(q[1]),
                    Math.cos(q[1]) * Math.sin(q[0]),
                    n,
                    c,
                    q[2],
                    q[3],
                    1.0,
                );
            }
        }
    }
    sky_mesh = upload(v);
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

impl bind_mesh(m: Mesh, at: dict[str, int]) {
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    bound_buf = m.buf;
    gl.vertexAttribPointer(at["aPos"], 3, gl.FLOAT, False, 48, 0);
    if at["aNor"] >= 0 {
        gl.vertexAttribPointer(at["aNor"], 3, gl.FLOAT, False, 48, 12);
    }
    if at["aCol"] >= 0 {
        gl.vertexAttribPointer(at["aCol"], 3, gl.FLOAT, False, 48, 24);
    }
    gl.vertexAttribPointer(at["aUvw"], 3, gl.FLOAT, False, 48, 36);
}

impl draw_static(m: Mesh) {
    if m.count == 0 {
        return;
    }
    bind_mesh(m, attr);
    gl.drawArrays(gl.TRIANGLES, 0, m.count);
    tri_count += m.count // 3;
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
    if m.count == 0 {
        return;
    }
    if bound_buf is None or bound_buf != m.buf {
        bind_mesh(m, attr);
    }
    gl.uniformMatrix4fv(uni["uModel"], False, js_array(model));
    gl.uniform3f(uni["uScale"], sx, sy, sz);
    gl.uniform3f(uni["uTint"], tint[0], tint[1], tint[2]);
    gl.uniform3f(uni["uEmit"], emit[0], emit[1], emit[2]);
    gl.uniform1f(uni["uAlpha"], alpha);
    gl.drawArrays(gl.TRIANGLES, 0, m.count);
    tri_count += m.count // 3;
}

impl put(
    m: Mesh,
    x: float,
    z: float,
    ang: float,
    pivot: list[float],
    rot: float,
    off: list[float],
    size: list[float],
    col: list[float],
    emit: list[float],
    alpha: float,
) {
    ca = Math.cos(ang);
    sa = Math.sin(ang);
    c = Math.cos(rot);
    s = Math.sin(rot);
    sx = size[0];
    sy = size[1];
    sz = size[2];
    tx = pivot[0] + off[0] * c - off[1] * s;
    ty = pivot[1] + off[0] * s + off[1] * c;
    tz = pivot[2] + off[2];
    model = [
        sx * c * ca,
        sx * s,
        sx * c * sa,
        0.0,
        -sy * s * ca,
        sy * c,
        -sy * s * sa,
        0.0,
        -sz * sa,
        0.0,
        sz * ca,
        0.0,
        x + tx * ca - tz * sa,
        ty,
        z + tx * sa + tz * ca,
        1.0,
    ];
    if shadow_pass {
        kx = SUN[0] / SUN[1];
        kz = SUN[2] / SUN[1];
        for i in range(3) {
            my = model[i * 4 + 1];
            model[i * 4] -= kx * my;
            model[i * 4 + 2] -= kz * my;
            model[i * 4 + 1] = 0.0;
        }
        lift = model[13] - SHADOW_Y;
        model[12] -= kx * lift;
        model[14] -= kz * lift;
        model[13] = SHADOW_Y;
        draw_mesh(m, model, 1.0, 1.0, 1.0, [0.0, 0.0, 0.0], [0.02, 0.03, 0.06], 0.55);
        return;
    }
    draw_mesh(m, model, sx, sy, sz, col, emit, alpha);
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
    put(box_mesh, x, z, ang, [ox, oy, oz], 0.0, [0.0, 0.0, 0.0], [sx, sy, sz], col, emit, alpha);
}

impl draw_car(
    x: float,
    z: float,
    ang: float,
    body: list[float],
    police: bool,
    lights: int,
    spin: float,
    inside: bool,
    near: bool,
) {
    none = [0.0, 0.0, 0.0];
    white = [1.0, 1.0, 1.0];
    one = [1.0, 1.0, 1.0];
    o = [0.0, 0.0, 0.0];
    paint = [0.93, 0.94, 0.96] if police else body;
    put(car_body, x, z, ang, o, 0.0, o, one, paint, none, 1.0);
    if not inside {
        put(car_top, x, z, ang, o, 0.0, o, one, paint, none, 1.0);
    }
    if shadow_pass {
        return;
    }
    if inside {
        dash = [0.10, 0.10, 0.11];
        part(x, z, ang, 4.4, 7.9, 0.0, 1.4, 0.9, 11.6, dash, none, 1.0);
        part(x, z, ang, 3.6, 8.2, -3.0, 0.3, 0.9, 2.0, [0.04, 0.04, 0.05], none, 1.0);
    } else {
        put(car_glass, x, z, ang, o, 0.0, o, one, white, none, 1.0);
    }
    put(car_head, x, z, ang, o, 0.0, o, one, white, [0.45, 0.42, 0.28], 1.0);
    put(car_tail, x, z, ang, o, 0.0, o, one, white, [0.30, 0.01, 0.01], 1.0);
    if police {
        put(police_trim, x, z, ang, o, 0.0, o, one, white, none, 1.0);
        put(
            bar_red,
            x,
            z,
            ang,
            o,
            0.0,
            o,
            one,
            [0.80, 0.10, 0.10],
            [1.0, 0.15, 0.1] if lights == 1 else none,
            1.0,
        );
        put(
            bar_blue,
            x,
            z,
            ang,
            o,
            0.0,
            o,
            one,
            [0.10, 0.25, 0.85],
            [0.15, 0.35, 1.0] if lights == 2 else none,
            1.0,
        );
    }
    if not near {
        return;
    }
    put(car_trim, x, z, ang, o, 0.0, o, one, white, none, 1.0);
    for wx in [-7.4, 7.4] {
        put(wheel_l, x, z, ang, [wx, WHEEL_R, -5.75], -spin, o, one, white, none, 1.0);
        put(wheel_r, x, z, ang, [wx, WHEEL_R, 5.75], -spin, o, one, white, none, 1.0);
    }
}

impl draw_body(
    x: float,
    z: float,
    ang: float,
    phase: float,
    swing: float,
    shirt: list[float],
    pants: list[float],
    carrying: bool,
) {
    none = [0.0, 0.0, 0.0];
    o = [0.0, 0.0, 0.0];
    tone = int(shirt[0] * 97.0 + pants[2] * 61.0);
    skins = [[0.93, 0.76, 0.62], [0.80, 0.60, 0.46], [0.60, 0.42, 0.30], [0.96, 0.82, 0.70]];
    hairs = [[0.16, 0.11, 0.08], [0.42, 0.28, 0.14], [0.08, 0.08, 0.09], [0.72, 0.58, 0.30]];
    skin = skins[tone % 4];
    hair = hairs[(tone // 4) % 4];
    shoe = [0.10, 0.09, 0.09];
    sw = Math.sin(phase) * swing;
    bob = abs(Math.cos(phase)) * 0.35 * (swing / 0.6);
    hip = 7.4 + bob;
    for sd in [-1.0, 1.0] {
        a = sw * sd;
        put(
            box_mesh,
            x,
            z,
            ang,
            [0.0, hip, sd * 1.25],
            a,
            [0.0, -3.4, 0.0],
            [1.9, 6.8, 1.9],
            pants,
            none,
            1.0,
        );
        if not shadow_pass {
            put(
                box_mesh,
                x,
                z,
                ang,
                [0.0, hip, sd * 1.25],
                a,
                [0.5, -6.9, 0.0],
                [3.0, 1.0, 2.0],
                shoe,
                none,
                1.0,
            );
        }
        arm = 1.25 if carrying else -sw * sd * 1.1;
        put(
            box_mesh,
            x,
            z,
            ang,
            [0.0, hip + 5.2, sd * 3.2],
            arm,
            [0.0, -2.6, 0.0],
            [1.5, 5.2, 1.5],
            shirt,
            none,
            1.0,
        );
        if not shadow_pass {
            put(
                box_mesh,
                x,
                z,
                ang,
                [0.0, hip + 5.2, sd * 3.2],
                arm,
                [0.0, -5.7, 0.0],
                [1.3, 1.3, 1.3],
                skin,
                none,
                1.0,
            );
        }
    }
    put(box_mesh, x, z, ang, [0.0, hip + 2.8, 0.0], 0.0, o, [2.8, 5.8, 5.0], shirt, none, 1.0);
    put(box_mesh, x, z, ang, [0.1, hip + 7.4, 0.0], 0.0, o, [2.8, 2.9, 2.8], skin, none, 1.0);
    if shadow_pass {
        return;
    }
    put(box_mesh, x, z, ang, [0.0, hip + 6.0, 0.0], 0.0, o, [1.3, 0.9, 1.3], skin, none, 1.0);
    put(box_mesh, x, z, ang, [-0.2, hip + 8.6, 0.0], 0.0, o, [3.1, 1.2, 3.0], hair, none, 1.0);
    put(box_mesh, x, z, ang, [-1.35, hip + 7.6, 0.0], 0.0, o, [0.6, 2.4, 3.0], hair, none, 1.0);
    if carrying {
        put(
            box_mesh,
            x,
            z,
            ang,
            [5.2, hip + 2.6, 0.0],
            0.0,
            o,
            [4.6, 4.6, 5.4],
            [0.80, 0.60, 0.32],
            [0.08, 0.05, 0.0],
            1.0,
        );
    }
}

impl draw_heli(x: float, z: float, ang: float, clock: float) {
    none = [0.0, 0.0, 0.0];
    white = [1.0, 1.0, 1.0];
    one = [1.0, 1.0, 1.0];
    o = [0.0, 0.0, 0.0];
    blade = [0.13, 0.13, 0.14];
    y = HELI_HEIGHT + 2.0 * Math.sin(clock * 2.0);
    put(heli_body, x, z, ang, [0.0, y, 0.0], 0.0, o, one, white, none, 1.0);
    ra = clock * 26.0;
    put(box_mesh, x, z, ra, [0.0, y + 9.2, 0.0], 0.0, o, [56.0, 0.4, 2.6], blade, none, 1.0);
    put(
        box_mesh,
        x,
        z,
        ra + Math.PI / 2.0,
        [0.0, y + 9.2, 0.0],
        0.0,
        o,
        [56.0, 0.4, 2.6],
        blade,
        none,
        1.0,
    );
    if shadow_pass {
        return;
    }
    put(heli_glass, x, z, ang, [0.0, y, 0.0], 0.0, o, one, white, [0.04, 0.06, 0.09], 1.0);
    put(
        box_mesh,
        x,
        z,
        ang,
        [-31.0, y + 7.6, 1.3],
        clock * 40.0,
        o,
        [0.9, 9.0, 0.3],
        blade,
        none,
        1.0,
    );
    put(
        box_mesh,
        x,
        z,
        ang,
        [-31.0, y + 7.6, 1.3],
        clock * 40.0 + Math.PI / 2.0,
        o,
        [0.9, 9.0, 0.3],
        blade,
        none,
        1.0,
    );
    on = int(clock * 6.0) % 2 == 0;
    part(
        x,
        z,
        ang,
        -3.0,
        y + 6.2,
        -3.0,
        1.6,
        1.2,
        1.6,
        [0.95, 0.15, 0.15],
        [0.9, 0.1, 0.1] if on else none,
        1.0,
    );
    part(
        x,
        z,
        ang,
        -3.0,
        y + 6.2,
        3.0,
        1.6,
        1.2,
        1.6,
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

impl set_view(cam: Cam, g: Game, kind: str) {
    if kind not in VIEW_KINDS {
        cam.mode = "chase";
        cam.view = "";
        update_camera(cam, g, 0.0, True);
        return;
    }
    cam.mode = "view";
    cam.view = kind;
    cam.target = -1;
    cam.side = 0;
    best = 1.0e12;
    if kind == "person" {
        for i in range(len(g.people)) {
            q = g.people[i];
            d = (q.x - g.x) * (q.x - g.x) + (q.y - g.y) * (q.y - g.y);
            if d < best {
                best = d;
                cam.target = i;
            }
        }
    } elif kind == "car" {
        mine = g.car_id();
        for i in range(len(g.cars)) {
            c = g.cars[i];
            d = (c.x - g.x) * (c.x - g.x) + (c.y - g.y) * (c.y - g.y);
            if c.id != mine and d < best {
                best = d;
                cam.target = i;
            }
        }
    } elif kind == "police" {
        for i in range(len(g.police)) {
            p = g.police[i];
            d = (p.x - g.x) * (p.x - g.x) + (p.y - g.y) * (p.y - g.y);
            if d < best {
                best = d;
                cam.target = i;
            }
        }
    } elif kind == "helicopter" {
        for i in range(len(g.helis)) {
            h = g.helis[i];
            d = (h.x - g.x) * (h.x - g.x) + (h.y - g.y) * (h.y - g.y);
            if d < best {
                best = d;
                cam.target = i;
            }
        }
    }
    update_camera(cam, g, 0.0, True);
}

impl view_spot(cam: Cam, g: Game, tx: float, tz: float, th: float, dist: float) -> list[float] {
    offs = [0.75, -0.75, 2.3, -2.3, 0.0, 3.14159, 1.5708, -1.5708];
    for k in range(len(offs)) {
        i = (cam.side + k) % len(offs);
        a = th + offs[i];
        px = tx + Math.cos(a) * dist;
        pz = tz + Math.sin(a) * dist;
        ok = True;
        for f in [1.0, 0.75, 0.5] {
            kind = g.terrain(tx + Math.cos(a) * dist * f, tz + Math.sin(a) * dist * f);
            if kind != "road" and kind != "bridge" {
                ok = False;
            }
        }
        if ok {
            cam.side = i;
            return [px, pz];
        }
    }
    a = th + offs[cam.side];
    return [tx + Math.cos(a) * dist * 0.6, tz + Math.sin(a) * dist * 0.6];
}

impl view_camera(cam: Cam, g: Game) {
    kind = cam.view;
    if kind == "city" {
        px = min(max(g.x, 60.0), WORLD_W - 60.0);
        pz = min(max(g.y, 60.0), WORLD_H - 60.0);
        dx = WORLD_W / 2.0 - px;
        dz = WORLD_H / 2.0 - pz;
        dl = Math.sqrt(dx * dx + dz * dz);
        if dl < 80.0 {
            dx = 1.0;
            dz = 0.35;
            dl = Math.sqrt(dx * dx + dz * dz);
        }
        dx /= dl;
        dz /= dl;
        cam.x = px - dx * 40.0;
        cam.z = pz - dz * 40.0;
        cam.y = 215.0;
        cam.lx = cam.x + dx * 400.0;
        cam.lz = cam.z + dz * 400.0;
        cam.ly = 117.0;
        cam.heading = Math.atan2(dz, dx);
        return;
    }
    tx = g.x;
    tz = g.y;
    th = g.angle;
    ty = 6.5;
    dist = 46.0;
    high = 15.0;
    person = False;
    if kind == "person" and cam.target >= 0 and cam.target < len(g.people) {
        q = g.people[cam.target];
        tx = q.x;
        tz = q.y;
        th = q.angle;
        person = True;
    } elif kind == "car" and cam.target >= 0 and cam.target < len(g.cars) {
        c = g.cars[cam.target];
        tx = c.x;
        tz = c.y;
        th = c.angle;
    } elif kind == "police" and cam.target >= 0 and cam.target < len(g.police) {
        p = g.police[cam.target];
        tx = p.x;
        tz = p.y;
        th = p.angle;
    } elif kind == "helicopter" {
        if cam.target < 0 or cam.target >= len(g.helis) {
            cam.target = 0 if len(g.helis) > 0 else -1;
        }
        hx = g.x;
        hz = g.y;
        ha = g.angle;
        if cam.target >= 0 {
            h = g.helis[cam.target];
            hx = h.x;
            hz = h.y;
            ha = h.angle;
        }
        cam.x = hx + Math.cos(ha + 0.8) * 66.0;
        cam.z = hz + Math.sin(ha + 0.8) * 66.0;
        cam.y = HELI_HEIGHT + 16.0;
        cam.lx = hx;
        cam.ly = HELI_HEIGHT + 1.0;
        cam.lz = hz;
        cam.heading = Math.atan2(hz - cam.z, hx - cam.x);
        return;
    } elif kind == "player" and g.on_foot {
        person = True;
    }
    if person {
        ty = 9.0;
        dist = 30.0;
        high = 13.0;
    }
    spot = view_spot(cam, g, tx, tz, th, dist);
    cam.x = spot[0];
    cam.z = spot[1];
    cam.y = high;
    cam.lx = tx;
    cam.ly = ty;
    cam.lz = tz;
    cam.heading = Math.atan2(tz - cam.z, tx - cam.x);
}

impl update_camera(cam: Cam, g: Game, dt: float, snap: bool) {
    if cam.mode == "view" {
        view_camera(cam, g);
        return;
    }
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
    return side - ahead * cull_k < 40.0;
}

impl frame_uniforms(p: any, u: dict[str, any], cam: Cam, vp: list[float], clock: float) {
    gl.useProgram(p);
    gl.uniformMatrix4fv(u["uVP"], False, js_array(vp));
    gl.uniform3f(u["uEye"], cam.x, cam.y, cam.z);
    gl.uniform1i(u["uTex"], 0);
    gl.uniform3f(u["uFog"], 0.76, 0.84, 0.92);
    gl.uniform1i(u["uShadow"], 1);
    gl.uniform2f(u["uShInv"], 1.0 / WORLD_W, 1.0 / WORLD_H);
    if "uSun" in u {
        gl.uniform3f(u["uSun"], SUN[0], SUN[1], SUN[2]);
        gl.uniformMatrix4fv(u["uModel"], False, js_array(ident));
        gl.uniform3f(u["uScale"], 1.0, 1.0, 1.0);
        gl.uniform3f(u["uTint"], 1.0, 1.0, 1.0);
        gl.uniform3f(u["uEmit"], 0.0, 0.0, 0.0);
        gl.uniform1f(u["uAlpha"], 1.0);
        gl.uniform1f(u["uCast"], 0.0);
    }
    if "uTime" in u {
        gl.uniform1f(u["uTime"], clock % 1000.0);
        gl.uniform3f(u["uSky"], 0.66, 0.80, 0.95);
    }
}

impl draw_actors(g: Game, cam: Cam, clock: float, show_car: bool) {
    lights = 0;
    if g.chasing {
        lights = 1 if int(clock * 8.0) % 2 == 0 else 2;
    }
    mine = g.car_id();
    first = cam.mode == "first";
    lod = LOD_DIST * LOD_DIST;
    for i in range(len(g.police)) {
        p = g.police[i];
        if in_view(cam, p.x, p.y) {
            near = (p.x - cam.x) * (p.x - cam.x) + (p.y - cam.z) * (p.y - cam.z) < lod;
            if near or not shadow_pass {
                draw_car(
                    p.x,
                    p.y,
                    p.angle,
                    [1.0, 1.0, 1.0],
                    True,
                    0 if p.disabled else lights,
                    wheel_ang.get(1000 + i, 0.0),
                    False,
                    near,
                );
            }
        }
    }
    for car in g.cars {
        if car.id == mine {
            continue;
        }
        if in_view(cam, car.x, car.y) {
            near = (car.x - cam.x) * (car.x - cam.x) + (car.y - cam.z) * (car.y - cam.z) < lod;
            if near or not shadow_pass {
                draw_car(
                    car.x,
                    car.y,
                    car.angle,
                    car.color,
                    False,
                    0,
                    wheel_ang.get(car.id, 0.0),
                    False,
                    near,
                );
            }
        }
    }
    if show_car and mine >= 0 and not (first and shadow_pass) {
        draw_car(
            g.x,
            g.y,
            g.angle,
            g.cars[g.car_idx].color,
            False,
            0,
            wheel_ang.get(mine, 0.0),
            first,
            True,
        );
    }
    if g.on_foot and not first and show_car {
        moving = g.speed != 0.0;
        draw_body(
            g.x,
            g.y,
            g.angle,
            g.walk_phase,
            0.6 if moving else 0.0,
            [0.98, 0.62, 0.12],
            [0.16, 0.22, 0.40],
            g.carrying(),
        );
    }
    for q in g.people {
        if in_view(cam, q.x, q.y) {
            near = (q.x - cam.x) * (q.x - cam.x) + (q.y - cam.z) * (q.y - cam.z) < lod;
            if near or not shadow_pass {
                draw_body(
                    q.x,
                    q.y,
                    q.angle,
                    q.phase,
                    1.0 if q.flee > 0.0 else 0.6,
                    q.shirt,
                    q.pants,
                    False,
                );
            }
        }
    }
    if not shadow_pass {
        for p in g.police {
            if p.disabled and in_view(cam, p.x, p.y) {
                for k in range(3) {
                    t = (clock * 0.6 + k * 0.33) % 1.0;
                    sz = 3.0 + 5.0 * t;
                    grey = [0.30, 0.30, 0.32];
                    part(
                        p.x,
                        p.y,
                        p.angle + t * 2.0,
                        9.0,
                        9.0 + 22.0 * t,
                        0.0,
                        sz,
                        sz,
                        sz,
                        grey,
                        [0.0, 0.0, 0.0],
                        0.6 * (1.0 - t),
                    );
                }
            }
        }
        if g.shot_left > 0.0 {
            hot = [1.0, 0.85, 0.35];
            ln = max(4.0, g.shot_len - 8.0);
            part(
                g.shot_x,
                g.shot_y,
                g.shot_angle,
                8.0 + ln / 2.0,
                10.0,
                0.0,
                ln,
                0.5,
                0.5,
                hot,
                hot,
                1.0,
            );
            part(g.shot_x, g.shot_y, g.shot_angle, 8.0, 10.0, 0.0, 3.0, 3.0, 3.0, hot, hot, 1.0);
        }
    }
    for f in g.officers {
        draw_body(f.x, f.y, f.angle, f.phase, 0.6, [0.10, 0.16, 0.42], [0.06, 0.08, 0.16], False);
    }
    for h in g.helis {
        draw_heli(h.x, h.y, h.angle, clock);
    }
}

impl render(g: Game, cam: Cam, clock: float, show_car: bool) {
    if gl is None {
        return;
    }
    bw = float(gl.drawingBufferWidth);
    bh = float(gl.drawingBufferHeight);
    if bw < 1.0 or bh < 1.0 {
        return;
    }
    dt = 0.0 if prev_clock < 0.0 else min(0.25, max(0.0, clock - prev_clock));
    prev_clock = clock;
    mine = g.car_id();
    st_spin = False;
    for car in g.cars {
        sp = g.speed if car.id == mine else car.speed;
        if sp != 0.0 and dt > 0.0 {
            wheel_ang[car.id] = (wheel_ang.get(car.id, 0.0) + sp * dt / WHEEL_R) % 6283.0;
            if car.id == mine {
                st_spin = True;
            }
        }
    }
    for i in range(len(g.police)) {
        sp = g.police[i].speed;
        if sp != 0.0 and dt > 0.0 {
            wheel_ang[1000 + i] = (wheel_ang.get(1000 + i, 0.0) + sp * dt / WHEEL_R) % 6283.0;
        }
    }
    st_anim = 0;
    for i in range(len(g.people)) {
        ph = g.people[i].phase;
        if i < len(prev_phase) {
            if ph != prev_phase[i] {
                st_anim += 1;
            }
            prev_phase[i] = ph;
        } else {
            prev_phase.append(ph);
        }
    }
    rotor = clock * 26.0;
    st_rotors = len(g.helis) if rotor != prev_rotor else 0;
    prev_rotor = rotor;
    tri_count = 0;
    view_aspect = bw / bh;
    cull_k = max(0.85, Math.tan(FOV / 2.0) * view_aspect * 1.1);
    none = [0.0, 0.0, 0.0];
    gl.viewport(0, 0, int(bw), int(bh));
    gl.clearColor(0.76, 0.84, 0.92, 1.0);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.depthMask(True);
    gl.disable(gl.BLEND);
    gl.disable(gl.STENCIL_TEST);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT | gl.STENCIL_BUFFER_BIT);
    near = 0.8 if cam.mode == "first" else 4.0;
    proj = perspective(FOV, view_aspect, near, DRAW_DIST + 400.0);
    view = look_at(cam.x, cam.y, cam.z, cam.lx, cam.ly, cam.lz);
    vp = mul(proj, view);
    for name in ["aPos", "aNor", "aCol", "aUvw"] {
        if attr[name] >= 0 {
            gl.enableVertexAttribArray(attr[name]);
        }
    }
    bound_buf = None;
    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, shadow_tex);
    gl.activeTexture(gl.TEXTURE0);
    order: list[int] = [];
    if len(chunk_mesh) > 0 {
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
        for k in range(len(chunk_mesh)) {
            dx = chunk_x[k] - cam.x;
            dz = chunk_z[k] - cam.z;
            d = dx * dx + dz * dz;
            ahead = dx * fx + dz * fz;
            side = abs(dx * fz - dz * fx);
            if ahead < -reach or d > (DRAW_DIST + reach) * (DRAW_DIST + reach) {
                continue;
            }
            if side - ahead * (cull_k - 0.05) > reach * 1.3 {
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
        gl.enable(gl.CULL_FACE);
        gl.frontFace(gl.CW);
        gl.cullFace(gl.BACK);
        groups = [
            [M_OFFICE, M_BRICK, M_STUCCO, M_SHOP, M_SIGN],
            [M_FLAT, M_PROP],
            [M_ROOF, M_PAVE, M_ROAD, M_ROADX, M_ASPHALT, M_GRASS],
        ];
        for gi in range(3) {
            if gi == 0 {
                frame_uniforms(tex_prog, tuni, cam, vp, clock);
            } elif gi == 1 {
                frame_uniforms(flat_prog, funi, cam, vp, clock);
            } else {
                frame_uniforms(ground_prog, guni, cam, vp, clock);
            }
            for m in groups[gi] {
                gl.bindTexture(gl.TEXTURE_2D, mat_tex[m]);
                for i in range(len(order)) {
                    if m == M_PROP and dist[i] > PROP_DIST * PROP_DIST {
                        break;
                    }
                    draw_static(chunk_mesh[order[i]][m]);
                }
                draw_static(outer_mesh[m]);
            }
        }
        frame_uniforms(water_prog, wuni, cam, vp, clock);
        gl.bindTexture(gl.TEXTURE_2D, mat_tex[M_WATER]);
        for k in order {
            mw = chunk_mesh[k][M_WATER];
            if mw.count > 0 {
                bind_mesh(mw, wattr);
                gl.drawArrays(gl.TRIANGLES, 0, mw.count);
                tri_count += mw.count // 3;
            }
        }
        gl.disable(gl.CULL_FACE);
    }
    frame_uniforms(prog, uni, cam, vp, clock);
    bound_buf = None;
    gl.bindTexture(gl.TEXTURE_2D, white_tex);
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
    draw_actors(g, cam, clock, show_car);
    first = cam.mode == "first";
    for st in g.stores + [g.station] {
        if in_view(cam, st.x, st.y) {
            draw_shop_icon(st.x + 6.0, st.y, st.kind, clock);
        }
    }
    if show_car and mine >= 0 and not first and pk is None and tg is not None {
        part(
            g.x,
            g.y,
            g.angle,
            -2.5,
            15.3,
            0.0,
            7.0,
            5.0,
            7.0,
            [0.80, 0.60, 0.32],
            [0.08, 0.05, 0.0],
            1.0,
        );
    }
    goal = pk if pk is not None else tg;
    if goal is not None and g.running and not g.over and cam.mode != "view" {
        gx = goal.x - g.x;
        gz = goal.y - g.y;
        if gx * gx + gz * gz > 60.0 * 60.0 {
            col = pickup_col if pk is not None else target_col;
            ga = Math.atan2(gz, gx);
            ay = 27.0 + 1.5 * Math.sin(clock * 4.0);
            ax = g.x;
            az = g.y;
            asz = 10.0;
            if first {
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
    gl.useProgram(sky_prog);
    gl.uniformMatrix4fv(suni["uVP"], False, js_array(vp));
    gl.uniform3f(suni["uEye"], cam.x, cam.y, cam.z);
    gl.uniform1i(suni["uTex"], 0);
    gl.bindTexture(gl.TEXTURE_2D, sky_tex);
    bind_mesh(sky_mesh, sattr);
    gl.drawArrays(gl.TRIANGLES, 0, sky_mesh.count);
    tri_count += sky_mesh.count // 3;
    gl.useProgram(prog);
    bound_buf = None;
    gl.bindTexture(gl.TEXTURE_2D, white_tex);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(False);
    gl.enable(gl.STENCIL_TEST);
    gl.stencilFunc(gl.EQUAL, 0, 255);
    gl.stencilOp(gl.KEEP, gl.KEEP, gl.INCR);
    gl.uniform1f(uni["uCast"], 1.0);
    shadow_pass = True;
    draw_actors(g, cam, clock, show_car);
    shadow_pass = False;
    gl.uniform1f(uni["uCast"], 0.0);
    gl.disable(gl.STENCIL_TEST);
    for h in g.helis {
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
    gl.depthMask(True);
    gl.disable(gl.BLEND);
    st_tris = tri_count;
}

impl scene_stats(g: Game) -> any {
    o = new(js_global("Object"));
    people = new(js_global("Object"));
    js_set_item(people, "count", len(g.people));
    js_set_item(people, "minParts", 6);
    js_set_item(people, "animatedNow", st_anim);
    js_set_item(o, "people", people);
    cars = new(js_global("Object"));
    js_set_item(cars, "count", len(g.cars) + len(g.police));
    js_set_item(cars, "minWheels", 4);
    js_set_item(cars, "playerWheelsSpinning", st_spin and not g.on_foot);
    js_set_item(cars, "minHeadlights", 2);
    js_set_item(cars, "minTaillights", 2);
    js_set_item(o, "cars", cars);
    police = new(js_global("Object"));
    js_set_item(police, "count", len(g.police));
    js_set_item(police, "lightbars", len(g.police));
    js_set_item(o, "police", police);
    helis = new(js_global("Object"));
    js_set_item(helis, "count", len(g.helis));
    js_set_item(helis, "rotorsSpinning", min(st_rotors, len(g.helis)));
    js_set_item(o, "helicopters", helis);
    js_set_item(o, "lights", 2);
    js_set_item(o, "shadows", shadow_tex is not None);
    js_set_item(o, "textures", tex_count);
    js_set_item(o, "sky", sky_tex is not None);
    js_set_item(o, "triangles", st_tris);
    return o;
}
