impl rnd -> float {
    tex_seed = (tex_seed * 16807) % 2147483647;
    return float(tex_seed) / 2147483647.0;
}

impl rgb(r: float, g: float, b: float) -> str {
    return f"rgb({int(r)},{int(g)},{int(b)})";
}

impl rgba(r: float, g: float, b: float, a: float) -> str {
    return f"rgba({int(r)},{int(g)},{int(b)},{a})";
}

impl new_canvas(w: int, h: int) -> any {
    cv = js_global("document").createElement("canvas");
    cv.width = w;
    cv.height = h;
    return cv;
}

impl speckle(c: any, w: int, h: int, n: int, lo: float, hi: float, alpha: float, size: int) {
    for i in range(n) {
        g = lo + (hi - lo) * rnd();
        c.fillStyle = rgba(g, g, g, alpha);
        s = 1 + int(rnd() * float(size));
        c.fillRect(int(rnd() * float(w)), int(rnd() * float(h)), s, s);
    }
}

impl asphalt_fill(c: any, w: int, h: int) {
    c.fillStyle = "#47494d";
    c.fillRect(0, 0, w, h);
    n = w * h // 26;
    for i in range(n) {
        g = 30.0 + rnd() * 100.0;
        c.fillStyle = rgba(g, g, g + 3.0, 0.30);
        s = 1.0 + rnd() * 2.5;
        c.fillRect(rnd() * float(w), rnd() * float(h), s, s);
    }
    for i in range(w * h // 2600) {
        c.fillStyle = rgba(20.0, 20.0, 24.0, 0.10);
        c.beginPath();
        c.arc(rnd() * float(w), rnd() * float(h), 6.0 + rnd() * 16.0, 0, 6.2832);
        c.fill();
    }
}

impl paint_asphalt -> any {
    tex_seed = 101;
    cv = new_canvas(256, 256);
    c = cv.getContext("2d");
    asphalt_fill(c, 256, 256);
    c.strokeStyle = "rgba(22,22,25,0.5)";
    c.lineWidth = 1.5;
    for k in range(3) {
        x = rnd() * 256.0;
        y = rnd() * 200.0;
        c.beginPath();
        c.moveTo(x, y);
        for j in range(5) {
            x += rnd() * 44.0 - 22.0;
            y += rnd() * 30.0 - 4.0;
            c.lineTo(x, y);
        }
        c.stroke();
    }
    return cv;
}

impl paint_road(crossing: bool) -> any {
    tex_seed = 111 if crossing else 121;
    cv = new_canvas(512, 256);
    c = cv.getContext("2d");
    asphalt_fill(c, 512, 256);
    c.fillStyle = "rgba(20,20,22,0.10)";
    c.fillRect(150, 0, 60, 256);
    c.fillRect(302, 0, 60, 256);
    yellow = "#e6b422";
    white = "#e6e6e0";
    stop = 148.0 if crossing else 256.0;
    c.fillStyle = yellow;
    c.fillRect(246.0, 0.0, 5.0, stop);
    c.fillRect(261.0, 0.0, 5.0, stop);
    c.fillStyle = white;
    for k in range(4) {
        y = float(k) * 64.0 + 12.0;
        if y + 40.0 <= stop {
            c.fillRect(110.0, y, 4.5, 40.0);
            c.fillRect(397.5, y, 4.5, 40.0);
        }
    }
    if crossing {
        c.fillRect(56.0, 152.0, 190.0, 10.0);
        for q in range(-4, 5) {
            c.fillRect(256.0 + float(q) * 44.8 - 11.2, 174.0, 22.4, 62.0);
        }
    }
    for i in range(2600) {
        g = 50.0 + rnd() * 40.0;
        c.fillStyle = rgba(g, g, g, 0.22);
        c.fillRect(54.0 + rnd() * 404.0, rnd() * 256.0, 1.0 + rnd() * 3.0, 1.0 + rnd() * 3.0);
    }
    for side in range(2) {
        x0 = 0.0 if side == 0 else 464.0;
        c.fillStyle = "#b7b3a9";
        c.fillRect(x0, 0.0, 48.0, 256.0);
        for j in range(8) {
            for i in range(2) {
                g = 170.0 + rnd() * 30.0;
                c.fillStyle = rgb(g + 4.0, g, g - 8.0);
                c.fillRect(x0 + float(i) * 24.0 + 1.0, float(j) * 32.0 + 1.0, 22.0, 30.0);
            }
        }
        for i in range(500) {
            g = 110.0 + rnd() * 120.0;
            c.fillStyle = rgba(g, g, g, 0.2);
            c.fillRect(x0 + rnd() * 47.0, rnd() * 256.0, 2.0, 2.0);
        }
        c.fillStyle = "#77756f";
        kx = 48.0 if side == 0 else 458.0;
        c.fillRect(kx, 0.0, 6.0, 256.0);
        c.fillStyle = "rgba(0,0,0,0.25)";
        c.fillRect(54.0 if side == 0 else 456.0, 0.0, 2.0, 256.0);
    }
    return cv;
}

impl paint_pave -> any {
    tex_seed = 202;
    cv = new_canvas(128, 128);
    c = cv.getContext("2d");
    c.fillStyle = "#b4b0a6";
    c.fillRect(0, 0, 128, 128);
    for j in range(4) {
        for i in range(4) {
            g = 168.0 + rnd() * 34.0;
            c.fillStyle = rgb(g + 4.0, g, g - 8.0);
            c.fillRect(i * 32 + 1, j * 32 + 1, 30, 30);
        }
    }
    speckle(c, 128, 128, 1400, 110.0, 230.0, 0.22, 2);
    c.fillStyle = "rgba(70,68,62,0.55)";
    for i in range(4) {
        c.fillRect(i * 32, 0, 1, 128);
        c.fillRect(0, i * 32, 128, 1);
    }
    return cv;
}

impl paint_grass -> any {
    tex_seed = 303;
    cv = new_canvas(128, 128);
    c = cv.getContext("2d");
    c.fillStyle = "#5f9a44";
    c.fillRect(0, 0, 128, 128);
    for i in range(2600) {
        g = 110.0 + rnd() * 80.0;
        c.fillStyle = rgba(g * 0.55, g, g * 0.32, 0.5);
        c.fillRect(int(rnd() * 128.0), int(rnd() * 128.0), 1, 2 + int(rnd() * 3.0));
    }
    for i in range(60) {
        c.fillStyle = rgba(190.0, 200.0, 90.0, 0.10);
        c.beginPath();
        c.arc(rnd() * 128.0, rnd() * 128.0, 4.0 + rnd() * 9.0, 0, 6.2832);
        c.fill();
    }
    for i in range(40) {
        c.fillStyle = rgba(30.0, 70.0, 25.0, 0.10);
        c.beginPath();
        c.arc(rnd() * 128.0, rnd() * 128.0, 4.0 + rnd() * 9.0, 0, 6.2832);
        c.fill();
    }
    return cv;
}

impl paint_roof -> any {
    tex_seed = 404;
    cv = new_canvas(128, 128);
    c = cv.getContext("2d");
    c.fillStyle = "#8d8b88";
    c.fillRect(0, 0, 128, 128);
    speckle(c, 128, 128, 3000, 70.0, 200.0, 0.30, 2);
    c.fillStyle = "rgba(50,50,52,0.35)";
    c.fillRect(0, 62, 128, 2);
    c.fillRect(63, 0, 2, 128);
    c.fillStyle = "rgba(40,40,42,0.12)";
    for i in range(14) {
        c.beginPath();
        c.arc(rnd() * 128.0, rnd() * 128.0, 5.0 + rnd() * 12.0, 0, 6.2832);
        c.fill();
    }
    return cv;
}

impl window_pane(c: any, x: float, y: float, w: float, h: float, kind: int) {
    g = c.createLinearGradient(x, y, x + w, y + h);
    if kind == 0 {
        g.addColorStop(0.0, "#7fa6c4");
        g.addColorStop(0.45, "#3d5f7e");
        g.addColorStop(1.0, "#22384e");
    } elif kind == 1 {
        g.addColorStop(0.0, "#5b7f9c");
        g.addColorStop(0.6, "#2c4760");
        g.addColorStop(1.0, "#1b2c3e");
    } elif kind == 2 {
        g.addColorStop(0.0, "#a9c4d8");
        g.addColorStop(0.5, "#6088a6");
        g.addColorStop(1.0, "#35526c");
    } else {
        g.addColorStop(0.0, "#f1e3a8");
        g.addColorStop(1.0, "#c9a85e");
    }
    c.fillStyle = g;
    c.fillRect(x, y, w, h);
    c.fillStyle = "rgba(255,255,255,0.20)";
    c.beginPath();
    c.moveTo(x + w * 0.15, y);
    c.lineTo(x + w * 0.45, y);
    c.lineTo(x + w * 0.05, y + h);
    c.lineTo(x, y + h);
    c.lineTo(x, y + h * 0.5);
    c.closePath();
    c.fill();
}

impl paint_office -> any {
    tex_seed = 505;
    cv = new_canvas(256, 256);
    c = cv.getContext("2d");
    c.fillStyle = "#c9ced3";
    c.fillRect(0, 0, 256, 256);
    for j in range(2) {
        for i in range(2) {
            x = float(i * 128);
            y = float(j * 128);
            c.fillStyle = "#56646f";
            c.fillRect(x + 4.0, y + 92.0, 120.0, 32.0);
            c.fillStyle = "rgba(255,255,255,0.10)";
            c.fillRect(x + 4.0, y + 92.0, 120.0, 4.0);
            window_pane(c, x + 5.0, y + 6.0, 57.0, 84.0, (i + j * 2) % 3);
            window_pane(c, x + 66.0, y + 6.0, 57.0, 84.0, (i * 2 + j + 1) % 3);
            c.fillStyle = "#e6e9ec";
            c.fillRect(x, y, 128.0, 5.0);
            c.fillRect(x, y, 4.0, 128.0);
            c.fillStyle = "#9aa3ab";
            c.fillRect(x + 62.0, y + 5.0, 4.0, 87.0);
            c.fillRect(x + 124.0, y, 4.0, 128.0);
            c.fillRect(x, y + 124.0, 128.0, 4.0);
        }
    }
    return cv;
}

impl paint_brick -> any {
    tex_seed = 606;
    cv = new_canvas(256, 256);
    c = cv.getContext("2d");
    c.fillStyle = "#8a7466";
    c.fillRect(0, 0, 256, 256);
    for j in range(32) {
        off = 0 if j % 2 == 0 else 8;
        for i in range(-1, 16) {
            r = 150.0 + rnd() * 50.0;
            c.fillStyle = rgb(r, r * 0.50 + rnd() * 10.0, r * 0.38);
            c.fillRect(i * 16 + off, j * 8, 15, 7);
        }
    }
    for j in range(2) {
        for i in range(2) {
            x = float(i * 128 + 34);
            y = float(j * 128 + 26);
            c.fillStyle = "#e9e4d8";
            c.fillRect(x - 5.0, y - 9.0, 70.0, 9.0);
            c.fillRect(x - 4.0, y, 68.0, 80.0);
            c.fillStyle = "#cfc8b8";
            c.fillRect(x - 8.0, y + 80.0, 76.0, 7.0);
            c.fillStyle = "rgba(0,0,0,0.25)";
            c.fillRect(x - 8.0, y + 87.0, 76.0, 3.0);
            kind = 3 if (i == 1 and j == 0) else (i + j) % 2;
            window_pane(c, x, y + 4.0, 28.0, 72.0, kind);
            window_pane(c, x + 32.0, y + 4.0, 28.0, 72.0, kind);
            c.fillStyle = "#e9e4d8";
            c.fillRect(x, y + 36.0, 60.0, 4.0);
            if i == 0 and j == 1 {
                c.fillStyle = "rgba(235,230,215,0.85)";
                c.fillRect(x, y + 4.0, 60.0, 30.0);
            }
        }
    }
    return cv;
}

impl paint_stucco -> any {
    tex_seed = 707;
    cv = new_canvas(256, 256);
    c = cv.getContext("2d");
    c.fillStyle = "#e6e1d6";
    c.fillRect(0, 0, 256, 256);
    speckle(c, 256, 256, 3500, 170.0, 250.0, 0.16, 3);
    for j in range(2) {
        c.fillStyle = "rgba(120,110,95,0.35)";
        c.fillRect(0, j * 128 + 122, 256, 3);
        c.fillStyle = "rgba(255,255,255,0.35)";
        c.fillRect(0, j * 128 + 125, 256, 3);
        for i in range(2) {
            x = float(i * 128 + 30);
            y = float(j * 128 + 22);
            c.fillStyle = "#f7f5ee";
            c.fillRect(x - 4.0, y - 4.0, 76.0, 84.0);
            window_pane(c, x, y, 32.0, 76.0, (i + j * 2 + 1) % 3);
            window_pane(c, x + 36.0, y, 32.0, 76.0, (i * 2 + j) % 3);
            c.fillStyle = "#55585c";
            c.fillRect(x - 8.0, y + 80.0, 84.0, 3.0);
            c.fillStyle = "rgba(60,62,66,0.9)";
            for k in range(9) {
                c.fillRect(x - 8.0 + float(k) * 10.2, y + 56.0, 2.0, 26.0);
            }
            c.fillRect(x - 8.0, y + 55.0, 84.0, 3.0);
            if (i + j) % 2 == 0 {
                c.fillStyle = "rgba(240,238,228,0.8)";
                c.fillRect(x, y, 32.0, 34.0);
            }
        }
    }
    return cv;
}

impl paint_shop -> any {
    tex_seed = 808;
    cv = new_canvas(256, 128);
    c = cv.getContext("2d");
    c.fillStyle = "#d9d5cc";
    c.fillRect(0, 0, 256, 128);
    c.fillStyle = "#f2efe8";
    c.fillRect(0, 0, 256, 22);
    c.fillStyle = "rgba(0,0,0,0.25)";
    c.fillRect(0, 22, 256, 3);
    c.fillStyle = "#6f6a62";
    c.fillRect(0, 112, 256, 16);
    for i in range(2) {
        x = float(i * 128);
        c.fillStyle = "#3a3d42";
        c.fillRect(x + 6.0, 28.0, 116.0, 86.0);
        if i == 0 {
            window_pane(c, x + 10.0, 32.0, 62.0, 70.0, 2);
            c.fillStyle = "#2a2d31";
            c.fillRect(x + 78.0, 32.0, 40.0, 94.0);
            window_pane(c, x + 82.0, 36.0, 32.0, 60.0, 1);
            c.fillStyle = "#d8c06a";
            c.fillRect(x + 84.0, 80.0, 4.0, 12.0);
            c.fillStyle = "rgba(255,240,200,0.30)";
            c.fillRect(x + 10.0, 70.0, 62.0, 32.0);
        } else {
            window_pane(c, x + 10.0, 32.0, 108.0, 70.0, 0);
            c.fillStyle = "rgba(255,240,200,0.28)";
            c.fillRect(x + 10.0, 66.0, 108.0, 36.0);
            c.fillStyle = "rgba(40,30,20,0.55)";
            for k in range(5) {
                c.fillRect(
                    x + 18.0 + float(k) * 20.0,
                    78.0 - float((k * 7) % 12),
                    12.0,
                    24.0 + float((k * 7) % 12),
                );
            }
            c.fillStyle = "#3a3d42";
            c.fillRect(x + 62.0, 32.0, 3.0, 70.0);
        }
        c.fillStyle = "#b9b4aa";
        c.fillRect(x, 0.0, 5.0, 128.0);
        c.fillRect(x + 123.0, 0.0, 5.0, 128.0);
    }
    return cv;
}

impl paint_signs -> any {
    cv = new_canvas(256, 256);
    c = cv.getContext("2d");
    names = [
        "CAFE",
        "BOOKS",
        "PIZZA",
        "MARKET",
        "HOTEL",
        "BAKERY",
        "PHARMACY",
        "BANK",
        "DINER",
        "FLOWERS",
        "TOYS",
        "LAUNDRY",
        "BARBER",
        "CINEMA",
        "GUN SHOP",
        "POLICE",
    ];
    back = [
        "#b3261e",
        "#1f4e8c",
        "#2e7d32",
        "#f2b632",
        "#5e35b1",
        "#d9480f",
        "#00796b",
        "#263238",
        "#ad1457",
        "#33691e",
        "#ef6c00",
        "#0277bd",
        "#4e342e",
        "#c62828",
        "#37474f",
        "#1565c0",
    ];
    c.textAlign = "center";
    c.textBaseline = "middle";
    for k in range(16) {
        x = float((k % 2) * 128);
        y = float((k // 2) * 32);
        c.fillStyle = back[k];
        c.fillRect(x, y, 128.0, 32.0);
        c.strokeStyle = "rgba(255,255,255,0.85)";
        c.lineWidth = 2;
        c.strokeRect(x + 3.0, y + 3.0, 122.0, 26.0);
        c.fillStyle = "#1b1b1b" if k == 3 else "#ffffff";
        size = 20 if len(names[k]) <= 6 else 16;
        c.font = f"bold {size}px Arial, Helvetica, sans-serif";
        c.fillText(names[k], x + 64.0, y + 17.0);
    }
    return cv;
}

impl paint_water -> any {
    cv = new_canvas(128, 128);
    c = cv.getContext("2d");
    img = c.createImageData(128, 128);
    d = img.data;
    tau = 6.2831853;
    for y in range(128) {
        fy = float(y) / 128.0;
        for x in range(128) {
            fx = float(x) / 128.0;
            a = Math.sin(tau * (fx * 3.0 + fy * 1.0) + 2.0 * Math.sin(tau * fy * 2.0))
                + 0.6 * Math.sin(tau * (fx * 5.0 - fy * 4.0) + 1.3)
                + 0.4 * Math.sin(tau * (fx * 9.0 + fy * 7.0) + Math.sin(tau * fx * 3.0));
            b = Math.sin(tau * (fx * 2.0 - fy * 3.0) + 1.7 * Math.sin(tau * fx * 2.0) + 0.5)
                + 0.6 * Math.sin(tau * (fx * 6.0 + fy * 5.0) + 2.1)
                + 0.4 * Math.sin(tau * (fx * 8.0 - fy * 10.0) + Math.sin(tau * fy * 4.0));
            i = (y * 128 + x) * 4;
            d[i] = int(127.5 + 63.0 * a);
            d[i + 1] = int(127.5 + 63.0 * b);
            d[i + 2] = int(127.5 + 31.0 * (a + b));
            d[i + 3] = 255;
        }
    }
    c.putImageData(img, 0, 0);
    return cv;
}

impl paint_sky(sun_u: float, sun_v: float) -> any {
    tex_seed = 909;
    w = 1024;
    h = 512;
    cv = new_canvas(w, h);
    c = cv.getContext("2d");
    hor = float(h) * (1.0 - 6.0 / 96.0);
    g = c.createLinearGradient(0, 0, 0, hor);
    g.addColorStop(0.0, "#2f62b4");
    g.addColorStop(0.35, "#4c84cf");
    g.addColorStop(0.65, "#7fb0e4");
    g.addColorStop(0.88, "#b4d2ee");
    g.addColorStop(1.0, "#d3e2ee");
    c.fillStyle = g;
    c.fillRect(0, 0, w, h);
    c.fillStyle = "#c2d6eb";
    c.fillRect(0, hor, w, float(h) - hor);
    for dx in [-1024.0, 0.0, 1024.0] {
        sx = sun_u * float(w) + dx;
        sy = sun_v * float(h);
        sg = c.createRadialGradient(sx, sy, 0, sx, sy, 150);
        sg.addColorStop(0.0, "rgba(255,255,245,1)");
        sg.addColorStop(0.07, "rgba(255,252,225,0.98)");
        sg.addColorStop(0.12, "rgba(255,244,200,0.55)");
        sg.addColorStop(0.4, "rgba(255,240,200,0.18)");
        sg.addColorStop(1.0, "rgba(255,240,200,0)");
        c.fillStyle = sg;
        c.fillRect(sx - 150.0, sy - 150.0, 300.0, 300.0);
    }
    for k in range(46) {
        cx = rnd() * float(w);
        band = rnd();
        cy = hor - 28.0 - band * band * 300.0;
        scale = 0.45 + (hor - cy) / 300.0;
        puffs = 5 + int(rnd() * 6.0);
        for dx in [-1024.0, 0.0, 1024.0] {
            save = tex_seed;
            for p in range(puffs) {
                px = cx + dx + (rnd() - 0.5) * 120.0 * scale;
                py = cy + (rnd() - 0.5) * 16.0 * scale;
                r = (14.0 + rnd() * 22.0) * scale;
                cg = c.createRadialGradient(px, py - r * 0.2, 0, px, py, r);
                cg.addColorStop(0.0, "rgba(255,255,255,0.85)");
                cg.addColorStop(0.5, "rgba(250,251,253,0.55)");
                cg.addColorStop(1.0, "rgba(240,244,250,0)");
                c.fillStyle = cg;
                c.save();
                c.translate(px, py);
                c.scale(1.0, 0.5);
                c.beginPath();
                c.arc(0, 0, r, 0, 6.2832);
                c.fill();
                c.restore();
            }
            if dx < 1000.0 {
                tex_seed = save;
            }
        }
    }
    hz = c.createLinearGradient(0, hor - 60.0, 0, hor);
    hz.addColorStop(0.0, "rgba(211,226,238,0)");
    hz.addColorStop(1.0, "rgba(211,226,238,0.9)");
    c.fillStyle = hz;
    c.fillRect(0, hor - 60.0, w, 60.0);
    for layer in range(2) {
        c.fillStyle = "#a9bfd6" if layer == 0 else "#93adc4";
        c.beginPath();
        c.moveTo(0, float(h));
        for x in range(0, w + 1, 4) {
            a = 6.2831853 * float(x) / float(w);
            ph = float(layer) * 1.9;
            y = 7.0 * Math.sin(a * 3.0 + ph)
                + 4.0 * Math.sin(a * 7.0 + 1.0 + ph)
                + 2.5 * Math.sin(a * 17.0 + 2.0 + ph)
                + 1.5 * Math.sin(a * 41.0 + ph);
            top = hor - (12.0 if layer == 0 else 4.0) - y * (1.0 if layer == 0 else 0.6);
            c.lineTo(x, top);
        }
        c.lineTo(w, float(h));
        c.closePath();
        c.fill();
    }
    c.fillStyle = "#c2d6eb";
    c.fillRect(0, hor + 4.0, w, float(h) - hor);
    return cv;
}
