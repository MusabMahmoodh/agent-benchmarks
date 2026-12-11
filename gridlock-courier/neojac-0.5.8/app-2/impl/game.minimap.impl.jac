impl attach_minimap(canvas: any) {
    if not canvas {
        return;
    }
    mini_canvas = canvas;
    mini_canvas.width = int(WIDTH * MINI_SCALE);
    mini_canvas.height = int(HEIGHT * MINI_SCALE);
    mini_ctx = canvas.getContext("2d");
    built_mini_seed = -1;
    draw_minimap();
}

impl paint_minimap_bg {
    w = world;
    mw = int(WIDTH * MINI_SCALE);
    mh = int(HEIGHT * MINI_SCALE);
    if mini_bg is None {
        mini_bg = document.createElement("canvas");
    }
    mini_bg.width = mw;
    mini_bg.height = mh;
    bc: any = mini_bg.getContext("2d");
    bc.fillStyle = "#4a4e57";
    bc.fillRect(0, 0, mw, mh);
    ts = TILE * MINI_SCALE;
    shades = ["#2d313a", "#353a44", "#30343d", "#383c46", "#2a2e36", "#333743", "#2f3440"];
    for r in range(ROWS) {
        for c in range(COLS) {
            i = r * COLS + c;
            g = w.grid[i];
            if g == 0 and not w.bridge[i] {
                continue;
            }
            if g == WATER {
                bc.fillStyle = "#2f7fd0";
            } elif g == 0 {
                bc.fillStyle = "#d8b878";
            } elif g == 2 {
                bc.fillStyle = "#3f7a3a";
            } else {
                bc.fillStyle = shades[w.shade[i] % len(shades)];
            }
            bc.fillRect(c * ts, r * ts, ts, ts);
        }
    }
    built_mini_seed = w.seed;
}

impl draw_minimap {
    if mini_ctx is None {
        return;
    }
    w = world;
    if built_mini_seed != w.seed {
        paint_minimap_bg();
    }
    mc: any = mini_ctx;
    mc.drawImage(mini_bg, 0, 0);
    k = MINI_SCALE;
    mc.lineWidth = 1.5;
    for car in w.cars {
        if (not w.on_foot) and car.id == w.car_id {
            continue;
        }
        mc.fillStyle = rgb_css(CAR_COLORS[car.color % len(CAR_COLORS)]);
        mc.fillRect(car.x * k - 2.0, car.y * k - 2.0, 4.0, 4.0);
        mc.strokeStyle = "#ffffff" if car.driver == 0 else "#222222";
        mc.lineWidth = 1.0;
        mc.strokeRect(car.x * k - 2.0, car.y * k - 2.0, 4.0, 4.0);
    }
    for shop in w.stores + [w.station] {
        mc.fillStyle = "#3b7bff" if shop.kind == "police" else "#ff7a2a";
        mc.fillRect(shop.x * k - 3.5, shop.y * k - 3.5, 7.0, 7.0);
        mc.strokeStyle = "#ffffff";
        mc.lineWidth = 1.0;
        mc.strokeRect(shop.x * k - 3.5, shop.y * k - 3.5, 7.0, 7.0);
    }
    mc.fillStyle = "#f3d9ff";
    for pp in w.people {
        mc.fillRect(pp.x * k - 1.2, pp.y * k - 1.2, 2.4, 2.4);
    }
    mc.lineWidth = 1.5;
    for cop in w.cops {
        mc.beginPath();
        mc.arc(cop.x * k, cop.y * k, 3.6, 0, 6.283185307);
        blink = w.chasing and int(w.flash * 6) % 2 == 0;
        mc.fillStyle = "#ff4040" if blink else "#3b7bff";
        mc.fill();
        mc.strokeStyle = "#ffffff";
        mc.stroke();
    }
    for hh in w.helis {
        hx = hh.x * k;
        hy = hh.y * k;
        mc.strokeStyle = "#111111";
        mc.lineWidth = 3.0;
        mc.beginPath();
        mc.moveTo(hx - 5.0, hy - 5.0);
        mc.lineTo(hx + 5.0, hy + 5.0);
        mc.moveTo(hx + 5.0, hy - 5.0);
        mc.lineTo(hx - 5.0, hy + 5.0);
        mc.stroke();
        mc.strokeStyle = "#ff4040" if int(w.flash * 6) % 2 == 0 else "#7fb0ff";
        mc.lineWidth = 1.6;
        mc.stroke();
    }
    mc.lineWidth = 1.5;
    px = w.car_x * k;
    py = w.car_y * k;
    ca = Math.cos(w.angle);
    sa = Math.sin(w.angle);
    mc.beginPath();
    mc.moveTo(px + ca * 7.0, py + sa * 7.0);
    mc.lineTo(px - ca * 4.5 - sa * 4.5, py - sa * 4.5 + ca * 4.5);
    mc.lineTo(px - ca * 2.0, py - sa * 2.0);
    mc.lineTo(px - ca * 4.5 + sa * 4.5, py - sa * 4.5 - ca * 4.5);
    mc.closePath();
    mc.fillStyle = "#ffd60a";
    mc.fill();
    mc.strokeStyle = "#111111";
    mc.stroke();
}
