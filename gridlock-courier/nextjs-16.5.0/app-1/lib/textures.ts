// Every texture of the city is painted here, in code, onto canvases or pixel arrays (no image files).

export type Pixels = { w: number; h: number; data: Uint8Array };
export type TexSource = HTMLCanvasElement | Pixels;

export function rng(seed: number) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function canvas(w: number, h: number): [HTMLCanvasElement, CanvasRenderingContext2D] {
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  return [c, c.getContext("2d", { willReadFrequently: true })!];
}

const rgb = (r: number, g: number, b: number) => `rgb(${r | 0},${g | 0},${b | 0})`;
const grey = (v: number) => rgb(v, v, v);

/** Smooth noise that repeats every `size` pixels: `cells` lattice cells across, a few octaves. Values 0..1. */
export function tileNoise(size: number, cells: number, octaves: number, r: () => number): Float32Array {
  const out = new Float32Array(size * size);
  let amp = 1, total = 0;
  for (let o = 0; o < octaves; o++) {
    const n = cells << o;
    const g = new Float32Array(n * n);
    for (let i = 0; i < g.length; i++) g[i] = r();
    const k = n / size;
    for (let y = 0; y < size; y++) {
      const fy = y * k, y0 = Math.floor(fy), ty = fy - y0, sy = ty * ty * (3 - 2 * ty);
      const ya = (y0 % n) * n, yb = ((y0 + 1) % n) * n;
      for (let x = 0; x < size; x++) {
        const fx = x * k, x0 = Math.floor(fx), tx = fx - x0, sx = tx * tx * (3 - 2 * tx);
        const xa = x0 % n, xb = (x0 + 1) % n;
        const a = g[ya + xa] + (g[ya + xb] - g[ya + xa]) * sx;
        const b = g[yb + xa] + (g[yb + xb] - g[yb + xa]) * sx;
        out[y * size + x] += amp * (a + (b - a) * sy);
      }
    }
    total += amp;
    amp *= 0.5;
  }
  for (let i = 0; i < out.length; i++) out[i] /= total;
  return out;
}

/** A grey "multiplier" texture from a function of (x, y, noise). */
function greyTex(size: number, f: (x: number, y: number) => number): Pixels {
  const data = new Uint8Array(size * size * 4);
  for (let y = 0; y < size; y++)
    for (let x = 0; x < size; x++) {
      const v = Math.max(0, Math.min(255, f(x, y) * 255));
      const i = (y * size + x) * 4;
      data[i] = data[i + 1] = data[i + 2] = v;
      data[i + 3] = 255;
    }
  return { w: size, h: size, data };
}

/**
 * Colour and mask canvases combined: where the mask is white the texture's colour is multiplied by the
 * building's own colour (alpha 1), where it is black the colour is used as painted (glass, frames, signs).
 */
function withMask(col: CanvasRenderingContext2D, mask: CanvasRenderingContext2D, w: number, h: number): Pixels {
  const a = col.getImageData(0, 0, w, h).data, m = mask.getImageData(0, 0, w, h).data;
  const data = new Uint8Array(w * h * 4);
  // rows are flipped so that v grows upwards on the wall
  for (let y = 0; y < h; y++) {
    const src = (h - 1 - y) * w * 4, dst = y * w * 4;
    for (let x = 0; x < w * 4; x += 4) {
      data[dst + x] = a[src + x];
      data[dst + x + 1] = a[src + x + 1];
      data[dst + x + 2] = a[src + x + 2];
      data[dst + x + 3] = m[src + x];
    }
  }
  return { w, h, data };
}

function glass(g: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: () => number, dark = 1) {
  // a window reflects the sky: lighter towards the bottom, with a faint diagonal sheen
  const k = (0.75 + 0.35 * r()) * dark;
  const gr = g.createLinearGradient(0, y, 0, y + h);
  gr.addColorStop(0, rgb(52 * k, 78 * k, 108 * k));
  gr.addColorStop(1, rgb(128 * k, 164 * k, 192 * k));
  g.fillStyle = gr;
  g.fillRect(x, y, w, h);
  g.save();
  g.beginPath();
  g.rect(x, y, w, h);
  g.clip();
  g.fillStyle = "rgba(255,255,255,0.10)";
  const o = r() * w;
  g.beginPath();
  g.moveTo(x + o, y); g.lineTo(x + o + w * 0.3, y); g.lineTo(x + o - h * 0.5 + w * 0.3, y + h); g.lineTo(x + o - h * 0.5, y + h);
  g.fill();
  g.restore();
}

/** Office facade: 4 x 4 bays of glazing between light piers, with spandrel bands. */
export function officeTexture(): Pixels {
  const S = 512, C = 128;
  const [, g] = canvas(S, S);
  const [, m] = canvas(S, S);
  const r = rng(11);
  g.fillStyle = grey(235);
  g.fillRect(0, 0, S, S);
  m.fillStyle = "#fff";
  m.fillRect(0, 0, S, S);
  for (let j = 0; j < 4; j++)
    for (let i = 0; i < 4; i++) {
      const x = i * C, y = j * C;
      // spandrel band under the glazing
      g.fillStyle = grey(196);
      g.fillRect(x, y + C - 36, C, 36);
      g.fillStyle = grey(170);
      g.fillRect(x, y + C - 36, C, 3);
      g.fillStyle = grey(250);
      g.fillRect(x, y + C - 5, C, 5);
      // piers
      g.fillStyle = grey(222);
      g.fillRect(x, y, 9, C);
      g.fillRect(x + C - 9, y, 9, C);
      g.fillStyle = grey(180);
      g.fillRect(x + 8, y, 2, C - 36);
      // the glass
      const gx = x + 10, gy = y + 4, gw = C - 20, gh = C - 42;
      glass(g, gx, gy, gw, gh, r, 1.15);
      const kind = r();
      if (kind < 0.3) {
        // blinds part of the way down
        const bh = gh * (0.25 + 0.5 * r());
        for (let yy = 0; yy < bh; yy += 4) {
          g.fillStyle = "rgba(226,222,208,0.92)";
          g.fillRect(gx, gy + yy, gw, 3);
        }
      } else if (kind < 0.4) {
        g.fillStyle = "rgba(255,214,140,0.55)";
        g.fillRect(gx, gy, gw, gh);
        g.fillStyle = "rgba(255,240,200,0.5)";
        g.fillRect(gx + 8, gy + 4, gw - 16, 5);
      }
      m.fillStyle = "#000";
      m.fillRect(gx, gy, gw, gh);
      // mullions
      g.fillStyle = grey(70);
      g.fillRect(gx + gw / 2 - 1.5, gy, 3, gh);
      g.fillRect(gx, gy, gw, 2);
      g.fillRect(gx, gy + gh - 2, gw, 2);
    }
  return withMask(g, m, S, S);
}

/** Brick facade: 4 x 4 bays, each with a framed sash window, a lintel and a sill. */
export function brickTexture(): Pixels {
  const S = 512, C = 128;
  const [, g] = canvas(S, S);
  const [, m] = canvas(S, S);
  const r = rng(23);
  m.fillStyle = "#fff";
  m.fillRect(0, 0, S, S);
  // bricks: courses 8 px high, bricks 20 px long, every other course shifted
  g.fillStyle = grey(168);
  g.fillRect(0, 0, S, S);
  for (let y = 0; y < S; y += 8) {
    const off = (y / 8) % 2 ? 10 : 0;
    for (let x = -20; x < S; x += 20) {
      const v = 205 + r() * 50;
      g.fillStyle = grey(v);
      g.fillRect(x + off + 1, y + 1, 18, 6);
      if (x + off < 0) g.fillRect(x + off + 1 + S, y + 1, 18, 6);
    }
  }
  for (let j = 0; j < 4; j++)
    for (let i = 0; i < 4; i++) {
      const x = i * C, y = j * C;
      const wx = x + 34, wy = y + 22, ww = 60, wh = 78;
      // lintel and sill
      g.fillStyle = rgb(214, 208, 194);
      g.fillRect(wx - 8, wy - 12, ww + 16, 12);
      g.fillRect(wx - 10, wy + wh, ww + 20, 8);
      g.fillStyle = rgb(150, 145, 135);
      g.fillRect(wx - 10, wy + wh + 8, ww + 20, 3);
      m.fillStyle = "#000";
      m.fillRect(wx - 8, wy - 12, ww + 16, 12);
      m.fillRect(wx - 10, wy + wh, ww + 20, 11);
      m.fillRect(wx, wy, ww, wh);
      // frame, glass
      g.fillStyle = rgb(232, 229, 220);
      g.fillRect(wx, wy, ww, wh);
      glass(g, wx + 5, wy + 5, ww - 10, wh - 10, r, 0.7);
      const kind = r();
      if (kind < 0.45) {
        // curtains
        const cc = [[214, 200, 176], [196, 170, 160], [170, 186, 190], [226, 222, 210]][Math.floor(r() * 4)];
        g.fillStyle = rgb(cc[0], cc[1], cc[2]);
        const cw = 8 + r() * 10;
        g.fillRect(wx + 5, wy + 5, cw, wh - 10);
        g.fillRect(wx + ww - 5 - cw, wy + 5, cw, wh - 10);
      } else if (kind < 0.6) {
        g.fillStyle = "rgba(230,226,214,0.9)";
        g.fillRect(wx + 5, wy + 5, ww - 10, (wh - 10) * (0.3 + 0.4 * r()));
      } else if (kind < 0.68) {
        g.fillStyle = "rgba(255,210,130,0.5)";
        g.fillRect(wx + 5, wy + 5, ww - 10, wh - 10);
      }
      g.fillStyle = rgb(232, 229, 220);
      g.fillRect(wx, wy + wh / 2 - 2, ww, 4);
      g.fillRect(wx + ww / 2 - 1.5, wy, 3, wh);
      // shade under the lintel
      g.fillStyle = "rgba(0,0,0,0.25)";
      g.fillRect(wx + 5, wy + 5, ww - 10, 4);
    }
  return withMask(g, m, S, S);
}

/** Ground floors: four bays of shop fronts (door, display windows, awning) under a coloured fascia. */
export function shopTexture(): Pixels {
  const W = 512, H = 128, C = 128;
  const [, g] = canvas(W, H);
  const [, m] = canvas(W, H);
  const r = rng(37);
  g.fillStyle = grey(225);
  g.fillRect(0, 0, W, H);
  m.fillStyle = "#fff";
  m.fillRect(0, 0, W, H);
  const fascia = [[34, 78, 60], [120, 36, 40], [30, 52, 96], [176, 128, 40]];
  for (let i = 0; i < 4; i++) {
    const x = i * C;
    m.fillStyle = "#000";
    m.fillRect(x + 6, 6, C - 12, H - 16);
    // fascia with lettering blocks
    const f = fascia[i];
    g.fillStyle = rgb(f[0], f[1], f[2]);
    g.fillRect(x + 6, 6, C - 12, 24);
    g.fillStyle = "rgba(255,248,225,0.92)";
    let lx = x + 20;
    while (lx < x + C - 26) {
      const lw = 4 + r() * 7;
      g.fillRect(lx, 13, lw, 10);
      lx += lw + 3 + (r() < 0.2 ? 7 : 0);
    }
    // glazing
    glass(g, x + 6, 30, C - 12, H - 40, r, 0.6);
    // things on display: warm shapes behind the glass
    for (let k = 0; k < 5; k++) {
      g.fillStyle = `rgba(${200 + r() * 55},${150 + r() * 80},${90 + r() * 90},0.5)`;
      const sw = 8 + r() * 16, shh = 10 + r() * 22;
      g.fillRect(x + 12 + r() * (C - 40), H - 12 - shh, sw, shh);
    }
    g.fillStyle = grey(40);
    if (i === 0 || i === 2) {
      // a door on the right of the bay
      g.fillRect(x + 78, 30, 4, H - 40);
      g.fillStyle = rgb(60, 44, 34);
      g.fillRect(x + 82, 30, 36, H - 40);
      glass(g, x + 88, 38, 24, 50, r, 0.55);
      g.fillStyle = rgb(220, 190, 90);
      g.fillRect(x + 86, 96, 3, 10);
    } else {
      g.fillRect(x + C / 2 - 2, 30, 4, H - 40);
    }
    if (i === 1 || i === 2) {
      // striped awning
      for (let s = 0; s < C - 12; s += 12) {
        g.fillStyle = (s / 12) % 2 ? rgb(236, 232, 220) : rgb(f[0] * 1.3, f[1] * 1.3, f[2] * 1.3);
        g.fillRect(x + 6 + s, 30, 12, 15);
      }
      g.fillStyle = "rgba(0,0,0,0.3)";
      g.fillRect(x + 6, 45, C - 12, 5);
    }
    // plinth
    g.fillStyle = grey(96);
    g.fillRect(x, H - 10, C, 10);
    m.fillStyle = "#fff";
    m.fillRect(x, H - 10, C, 10);
  }
  return withMask(g, m, W, H);
}

/** Asphalt: grain, darker patches and a few cracks. */
export function asphaltTexture(): Pixels {
  const S = 512;
  const r = rng(41);
  const big = tileNoise(S, 4, 3, r), fine = tileNoise(S, 64, 2, r);
  const cracks = new Float32Array(S * S);
  for (let k = 0; k < 9; k++) {
    let x = r() * S, y = r() * S, a = r() * 6.28;
    for (let i = 0; i < 180; i++) {
      a += (r() - 0.5) * 0.7;
      x += Math.cos(a); y += Math.sin(a);
      cracks[(((y | 0) + S) % S) * S + (((x | 0) + S) % S)] = 1;
    }
  }
  return greyTex(S, (x, y) => {
    const i = y * S + x;
    return 0.74 + 0.2 * big[i] + 0.22 * (fine[i] - 0.5) + (r() - 0.5) * 0.1 - 0.3 * cracks[i];
  });
}

/** Paving slabs: 4 x 4 slabs with joints, each slab a slightly different shade. */
export function pavingTexture(): Pixels {
  const S = 256, C = 64;
  const r = rng(43);
  const shade: number[] = [];
  for (let i = 0; i < 16; i++) shade.push(0.86 + r() * 0.14);
  const fine = tileNoise(S, 32, 2, r);
  return greyTex(S, (x, y) => {
    const lx = x % C, ly = y % C;
    if (lx < 2 || ly < 2) return 0.6;
    return shade[(y >> 6) * 4 + (x >> 6)] + 0.1 * (fine[y * S + x] - 0.5) + (r() - 0.5) * 0.04;
  });
}

/** Grass: mottled, with fine blades. */
export function grassTexture(): Pixels {
  const S = 256;
  const r = rng(47);
  const big = tileNoise(S, 4, 4, r), fine = tileNoise(S, 64, 1, r);
  return greyTex(S, (x, y) => 0.7 + 0.32 * big[y * S + x] + 0.2 * (fine[y * S + x] - 0.5) + (r() - 0.5) * 0.12);
}

/** Roof felt and gravel. */
export function roofTexture(): Pixels {
  const S = 128;
  const r = rng(49);
  const big = tileNoise(S, 4, 3, r);
  return greyTex(S, (x, y) => 0.78 + 0.25 * big[y * S + x] + (r() - 0.5) * 0.16);
}

/** Water: two layers of ripples (red, green) and scattered glints (blue). */
export function waterTexture(): Pixels {
  const S = 256;
  const r = rng(53);
  const a = tileNoise(S, 8, 3, r), b = tileNoise(S, 6, 3, r), c = tileNoise(S, 32, 2, r);
  const data = new Uint8Array(S * S * 4);
  for (let i = 0; i < S * S; i++) {
    data[i * 4] = Math.min(255, a[i] * 255);
    data[i * 4 + 1] = Math.min(255, b[i] * 255);
    data[i * 4 + 2] = Math.max(0, Math.min(255, (c[i] - 0.56) * 1400));
    data[i * 4 + 3] = 255;
  }
  return { w: S, h: S, data };
}

/** The sky's lowest and highest elevation on the panorama, in radians. */
export const SKY_EL0 = -0.14, SKY_EL1 = Math.PI / 2;

/**
 * The sky as a panorama (azimuth across, elevation up): a gradient from the horizon's haze to deep blue, the sun
 * and its glow, clouds laid out on a flat layer so that they shrink towards the horizon, and hazy hills.
 */
export function skyTexture(sun: number[], horizon: number[]): Pixels {
  const W = 2048, H = 1024;
  const data = new Uint8Array(W * H * 4);
  const r = rng(61);
  // lattice noise for the clouds
  const N = 256, lat = new Float32Array(N * N);
  for (let i = 0; i < lat.length; i++) lat[i] = r();
  const noise = (x: number, y: number) => {
    const x0 = Math.floor(x), y0 = Math.floor(y);
    let tx = x - x0, ty = y - y0;
    tx = tx * tx * (3 - 2 * tx); ty = ty * ty * (3 - 2 * ty);
    const xa = x0 & 255, xb = (x0 + 1) & 255, ya = (y0 & 255) << 8, yb = ((y0 + 1) & 255) << 8;
    const a = lat[ya + xa] + (lat[ya + xb] - lat[ya + xa]) * tx;
    const b = lat[yb + xa] + (lat[yb + xb] - lat[yb + xa]) * tx;
    return a + (b - a) * ty;
  };
  const fbm = (x: number, y: number) => 0.5 * noise(x, y) + 0.25 * noise(x * 2.03 + 17, y * 2.03 + 9) + 0.125 * noise(x * 4.1 + 40, y * 4.1 + 23) + 0.0625 * noise(x * 8.3 + 71, y * 8.3 + 5);
  // the hills' outline, as an elevation for every column (two ridges)
  const ridge = (seed: number, base: number, amp: number) => {
    const rr = rng(seed), out = new Float32Array(W);
    const parts: number[][] = [];
    for (let k = 1; k <= 9; k++) parts.push([k * 5 + Math.floor(rr() * 4), rr() * 6.28, 1.6 / (k + 1)]);
    for (let x = 0; x < W; x++) {
      let v = 0;
      for (const p of parts) v += p[2] * Math.sin((x / W) * 6.2832 * p[0] + p[1]);
      out[x] = base + amp * (0.5 + 0.3 * v);
    }
    return out;
  };
  const far = ridge(71, 0.02, 0.06), nearR = ridge(73, 0.006, 0.03);
  const ss = Math.hypot(sun[0], sun[1], sun[2]);
  const L = [sun[0] / ss, sun[1] / ss, sun[2] / ss];
  const smooth = (a: number, b: number, v: number) => {
    const t = Math.max(0, Math.min(1, (v - a) / (b - a)));
    return t * t * (3 - 2 * t);
  };
  for (let y = 0; y < H; y++) {
    const el = SKY_EL0 + ((y + 0.5) / H) * (SKY_EL1 - SKY_EL0);
    const sz = Math.sin(el), cz = Math.cos(el);
    const hgt = Math.max(sz, 0);
    const k = 1 - Math.exp(-hgt * 3.2);
    const base = [horizon[0] + (0.2 - horizon[0]) * k, horizon[1] + (0.42 - horizon[1]) * k, horizon[2] + (0.8 - horizon[2]) * k];
    for (let x = 0; x < W; x++) {
      const az = ((x + 0.5) / W) * 6.2831853;
      const dx = Math.cos(az) * cz, dy = Math.sin(az) * cz;
      let cr = base[0], cg = base[1], cb = base[2];
      const s = Math.max(dx * L[0] + dy * L[1] + sz * L[2], 0);
      if (s > 0.5) {
        const glow = Math.pow(s, 400) * 1.5 + Math.pow(s, 10) * 0.15;
        cr += glow; cg += 0.9 * glow; cb += 0.7 * glow;
      }
      if (sz > 0) {
        const px = (dx / (sz + 0.2)) * 1.5 + 40, py = (dy / (sz + 0.2)) * 1.5 + 40;
        const n = fbm(px, py) * 1.07;
        const c = smooth(0.46, 0.72, n) * smooth(0, 0.14, sz) * 0.92;
        if (c > 0) {
          // clouds are lit from above: the thick middles are a little grey
          const sh = 1 - 0.22 * smooth(0.6, 0.95, n);
          cr += (1.0 * sh - cr) * c; cg += (0.99 * sh - cg) * c; cb += (0.98 * sh - cb) * c;
        }
      }
      // hills in the haze
      if (el < far[x]) {
        const t = 0.1 + 0.3 * smooth(0, 0.05, el);
        cr += (0.52 - cr) * t; cg += (0.62 - cg) * t; cb += (0.7 - cb) * t;
      }
      if (el < nearR[x]) {
        const t = 0.12 + 0.4 * smooth(0, 0.03, el);
        cr += (0.4 - cr) * t; cg += (0.52 - cg) * t; cb += (0.5 - cb) * t;
      }
      if (el < 0.004) {
        // below the horizon: the fog's colour, so the land's far edge melts into it
        const t = smooth(0.004, -0.004, el);
        cr += (horizon[0] - cr) * t; cg += (horizon[1] - cg) * t; cb += (horizon[2] - cb) * t;
      }
      const i = (y * W + x) * 4;
      data[i] = Math.min(255, cr * 255);
      data[i + 1] = Math.min(255, cg * 255);
      data[i + 2] = Math.min(255, cb * 255);
      data[i + 3] = 255;
    }
  }
  return { w: W, h: H, data };
}

export const SIGN_COLS = 2, SIGN_ROWS = 16;
const SIGNS: [string, string, string][] = [
  ["CAFE LUNA", "#7a2a1e", "#fff1d6"], ["BOOKS", "#1f4b3a", "#f2e9c9"], ["HOTEL", "#16233f", "#ffd76a"], ["BAKERY", "#f1e3c2", "#6b3a1c"],
  ["PHARMACY", "#f4f6f4", "#1c8a4a"], ["MARKET", "#e3b021", "#2a2313"], ["FLOWERS", "#f6dfe6", "#9b2f5c"], ["BIKES", "#2b2b2f", "#f2f2f2"],
  ["PIZZA", "#b3261b", "#fff6dd"], ["TAILOR", "#3d2f52", "#f0e2ff"], ["RECORDS", "#111418", "#ff6a3d"], ["LAUNDRY", "#d7ecf6", "#1d5f86"],
  ["DINER", "#c9302c", "#ffffff"], ["BANK", "#22324a", "#e9eef5"], ["GROCER", "#2f6b2c", "#fbf3cf"], ["CINEMA", "#1a1a1e", "#ffd23d"],
];
/** How many shop signs there are; after them on the sheet come the signs with a fixed use. */
export const SIGN_COUNT = SIGNS.length;
export const SIGN_POLICE = SIGN_COUNT;
const ALL_SIGNS: [string, string, string][] = [...SIGNS, ["POLICE", "#1d49c9", "#ffffff"]];

/** A sheet of shop signs and billboards: two columns of eight. */
export function signTexture(): HTMLCanvasElement {
  const W = 512, H = 1024, cw = W / SIGN_COLS, ch = H / SIGN_ROWS;
  const [c, g] = canvas(W, H);
  g.fillStyle = "#222";
  g.fillRect(0, 0, W, H);
  ALL_SIGNS.forEach(([text, bg, fg], i) => {
    const x = (i % SIGN_COLS) * cw, y = Math.floor(i / SIGN_COLS) * ch;
    g.fillStyle = bg;
    g.fillRect(x, y, cw, ch);
    g.strokeStyle = fg;
    g.lineWidth = 3;
    g.strokeRect(x + 5.5, y + 5.5, cw - 11, ch - 11);
    g.fillStyle = fg;
    g.font = `bold ${text.length > 7 ? 34 : 40}px Georgia, "Times New Roman", serif`;
    g.textAlign = "center";
    g.textBaseline = "middle";
    g.fillText(text, x + cw / 2, y + ch / 2 + 2, cw - 24);
  });
  return c;
}

export type Caster =
  | { t: 0; x0: number; y0: number; x1: number; y1: number; z: number } // a box standing on the ground
  | { t: 1; x: number; y: number; z: number; r: number } // a ball (a tree's crown) at height z
  | { t: 2; x: number; y: number; z: number; w: number }; // a pole of height z and width w

/**
 * The sun's shadows on the ground, drawn once from above: white where the sun reaches, black where a building,
 * a tree or a lamp post is in its way. `px` is the number of pixels per map unit.
 */
export function shadowMap(casters: Caster[], worldW: number, worldH: number, w: number, h: number, sun: number[]): HTMLCanvasElement {
  const [raw, g] = canvas(w, h);
  const sx = w / worldW, sy = h / worldH;
  const ox = -sun[0] / sun[2], oy = -sun[1] / sun[2]; // where a point one unit up lands
  g.fillStyle = "#fff";
  g.fillRect(0, 0, w, h);
  g.fillStyle = "#000";
  g.strokeStyle = "#000";
  g.setTransform(sx, 0, 0, sy, 0, 0);
  for (const c of casters) {
    if (c.t === 0) {
      const dx = ox * c.z, dy = oy * c.z;
      // the footprint, the footprint moved along the shadow, and the four bands that join them
      g.beginPath();
      g.rect(c.x0, c.y0, c.x1 - c.x0, c.y1 - c.y0);
      g.rect(c.x0 + dx, c.y0 + dy, c.x1 - c.x0, c.y1 - c.y0);
      g.fill();
      const P = [[c.x0, c.y0], [c.x1, c.y0], [c.x1, c.y1], [c.x0, c.y1]];
      for (let i = 0; i < 4; i++) {
        const a = P[i], b = P[(i + 1) % 4];
        g.beginPath();
        g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]); g.lineTo(b[0] + dx, b[1] + dy); g.lineTo(a[0] + dx, a[1] + dy);
        g.closePath();
        g.fill();
        g.lineWidth = 0.4;
        g.stroke();
      }
    } else if (c.t === 1) {
      g.beginPath();
      g.ellipse(c.x + ox * c.z, c.y + oy * c.z, c.r * 1.15, c.r, Math.atan2(oy, ox), 0, 6.2832);
      g.fill();
    } else {
      g.lineWidth = c.w;
      g.beginPath();
      g.moveTo(c.x, c.y);
      g.lineTo(c.x + ox * c.z, c.y + oy * c.z);
      g.stroke();
    }
  }
  // soften the edges a little
  const [out, o] = canvas(w, h);
  o.fillStyle = "#fff";
  o.fillRect(0, 0, w, h);
  try {
    o.filter = `blur(${Math.max(0.6, 0.7 * sx)}px)`;
  } catch {
    /* no filter: hard edges */
  }
  o.drawImage(raw, 0, 0);
  o.filter = "none";
  // the border stays lit, so that the land beyond the city (which repeats the edge) is in the sun
  o.strokeStyle = "#fff";
  o.lineWidth = 4;
  o.strokeRect(0, 0, w, h);
  return out;
}
