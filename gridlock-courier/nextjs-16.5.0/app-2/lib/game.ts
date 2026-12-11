// Gridlock Courier game engine: pure canvas drawing, no external assets.
export const W = 960;
export const H = 640;
const ROAD = 64;
const CELL = 16;
const CAR_R = 10;
const MAX_FWD = 270;
const MAX_REV = 90;
export const SPEED_LIMIT = 170;
const POLICE_SPEED = 205;
const ROUND = 120;
const LIVES = 3;
const MAX_DELIVERIES = 30;
const PICK_R = 20;

type Rect = { x: number; y: number; w: number; h: number; color: string; roof: string };
type Pt = { x: number; y: number };
type Police = { x: number; y: number; sx: number; sy: number; a: number };
export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight";

function mulberry32(seed: number) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export type GameState = {
  x: number; y: number; speed: number; score: number; timeLeft: number; lives: number; deliveries: number;
  over: boolean; collisions: number; pickup: Pt | null; target: Pt | null; police: Pt[];
};

export class Game {
  private seed: number;
  private rng: () => number = Math.random;
  private buildings: Rect[] = [];
  private vRoads: number[] = [];
  private hRoads: number[] = [];
  private spots: Pt[] = [];
  private grid: Uint8Array = new Uint8Array(0); // 1 = drivable
  private gw = Math.ceil(W / CELL);
  private gh = Math.ceil(H / CELL);
  private dist: Int32Array = new Int32Array(0);
  private distAge = 1e9;
  private start0: Pt & { a: number } = { x: 0, y: 0, a: 0 };

  x = 0; y = 0; a = 0; speed = 0;
  score = 0; timeLeft = ROUND; lives = LIVES; deliveries = 0; over = false; started = false; collisions = 0;
  pickup: Pt | null = null; target: Pt | null = null; pickedAt = 0; elapsed = 0;
  police: Police[] = [];
  chaseTimer = 0;
  private wasHit = false;
  flash = 0;
  lastMsg = ""; msgTimer = 0;
  keys = new Set<Key>();
  private pressCount = new Map<Key, number>();
  onRoundEnd: ((score: number) => void) | null = null;

  constructor(seed: number | null) {
    this.seed = seed === null ? Math.floor(Math.random() * 2 ** 31) : seed;
    this.buildCity();
    this.reset();
  }

  private buildCity() {
    const r = mulberry32(this.seed ^ 0x9e3779b9);
    const roads = (len: number) => {
      const out: number[] = [];
      let p = ROAD / 2 + 8 + Math.floor(r() * 40);
      while (p < len - ROAD / 2 - 8) {
        out.push(p);
        p += ROAD + 110 + Math.floor(r() * 110);
      }
      // ensure last road is near the far edge so blocks are not huge
      if (len - ROAD / 2 - 8 - out[out.length - 1] > ROAD + 70) out.push(len - ROAD / 2 - 8 - Math.floor(r() * 20));
      return out;
    };
    this.vRoads = roads(W);
    this.hRoads = roads(H);
    const palette = ["#7a5c58", "#5d6b7a", "#8a7a5a", "#6b5a7a", "#5a7a66", "#7a6a5a", "#606a72"];
    const roofs = ["#a4807a", "#8094a8", "#b5a57d", "#9480a6", "#7fa68c", "#a69280", "#8a959e"];
    const xs = [0, ...this.vRoads.flatMap((v) => [v - ROAD / 2, v + ROAD / 2]), W];
    const ys = [0, ...this.hRoads.flatMap((v) => [v - ROAD / 2, v + ROAD / 2]), H];
    this.buildings = [];
    for (let i = 0; i < xs.length; i += 2) {
      for (let j = 0; j < ys.length; j += 2) {
        const bx = xs[i], bx2 = xs[i + 1], by = ys[j], by2 = ys[j + 1];
        if (bx2 - bx < 4 || by2 - by < 4) continue;
        // split big blocks into 1-2 buildings for variety
        const split = bx2 - bx > 140 && r() < 0.5;
        const parts = split ? [[bx, (bx + bx2) / 2 - 3], [(bx + bx2) / 2 + 3, bx2]] : [[bx, bx2]];
        for (const [px, px2] of parts) {
          const c = Math.floor(r() * palette.length);
          this.buildings.push({ x: px, y: by, w: px2 - px, h: by2 - by, color: palette[c], roof: roofs[c] });
        }
      }
    }
    // drivable grid
    this.grid = new Uint8Array(this.gw * this.gh);
    for (let gy = 0; gy < this.gh; gy++)
      for (let gx = 0; gx < this.gw; gx++) {
        const cx = gx * CELL + CELL / 2, cy = gy * CELL + CELL / 2;
        this.grid[gy * this.gw + gx] = this.blocked(cx, cy, CAR_R) ? 0 : 1;
      }
    this.dist = new Int32Array(this.gw * this.gh);
    // spots for pickups/targets: points along roads, between intersections and at them
    this.spots = [];
    for (const vx of this.vRoads)
      for (let k = 0; k < this.hRoads.length; k++) {
        this.spots.push({ x: vx, y: this.hRoads[k] });
        if (k + 1 < this.hRoads.length) this.spots.push({ x: vx, y: Math.round((this.hRoads[k] + this.hRoads[k + 1]) / 2) });
      }
    for (const hy of this.hRoads)
      for (let k = 0; k + 1 < this.vRoads.length; k++) this.spots.push({ x: Math.round((this.vRoads[k] + this.vRoads[k + 1]) / 2), y: hy });
    this.start0 = { x: this.vRoads[0], y: this.hRoads[Math.floor((this.hRoads.length - 1) / 2)], a: 0 };
  }

  private blocked(x: number, y: number, r: number): boolean {
    if (x - r < 0 || y - r < 0 || x + r > W || y + r > H) return true;
    for (const b of this.buildings) {
      const nx = Math.max(b.x, Math.min(x, b.x + b.w));
      const ny = Math.max(b.y, Math.min(y, b.y + b.h));
      if ((x - nx) ** 2 + (y - ny) ** 2 < r * r) return true;
    }
    return false;
  }

  private pickSpot(avoid: Pt[], minD: number): Pt {
    for (let tries = 0; tries < 200; tries++) {
      const s = this.spots[Math.floor(this.rng() * this.spots.length)];
      if (avoid.every((p) => Math.hypot(p.x - s.x, p.y - s.y) >= minD)) return { ...s };
    }
    return { ...this.spots[Math.floor(this.rng() * this.spots.length)] };
  }

  reset() {
    this.rng = mulberry32(this.seed);
    this.x = this.start0.x; this.y = this.start0.y; this.a = this.start0.a; this.speed = 0;
    this.score = 0; this.timeLeft = ROUND; this.lives = LIVES; this.deliveries = 0; this.over = false;
    this.collisions = 0; this.wasHit = false; this.elapsed = 0; this.chaseTimer = 0; this.flash = 0;
    this.target = null;
    this.pickup = this.pickSpot([this.start0], 200);
    this.police = [];
    const used: Pt[] = [this.start0];
    for (let i = 0; i < 3; i++) {
      const p = this.pickSpot(used, 300);
      used.push(p);
      this.police.push({ x: p.x, y: p.y, sx: p.x, sy: p.y, a: 0 });
    }
  }

  start() {
    this.reset();
    this.started = true;
    this.keys.clear();
    this.pressCount.clear();
    this.message("Go! Deliver the packages.");
  }

  message(m: string) { this.lastMsg = m; this.msgTimer = 2.5; }

  keyDown(k: Key) { this.keys.add(k); }
  keyUp(k: Key) { if (!(this.pressCount.get(k)! > 0)) this.keys.delete(k); }

  press(k: Key, ms: number): Promise<void> {
    this.pressCount.set(k, (this.pressCount.get(k) || 0) + 1);
    this.keys.add(k);
    return new Promise((res) => {
      setTimeout(() => {
        const n = (this.pressCount.get(k) || 1) - 1;
        this.pressCount.set(k, n);
        if (n <= 0) this.keys.delete(k);
        res();
      }, Math.max(0, Number(ms) || 0));
    });
  }

  catchPlayer() {
    if (!this.started || this.over) return;
    this.lives = Math.max(0, this.lives - 1);
    for (const p of this.police) { p.x = p.sx; p.y = p.sy; }
    this.chaseTimer = 0;
    this.flash = 0.6;
    if (this.lives <= 0) this.end("Caught! No lives left.");
    else this.message("Caught by the police! -1 life");
  }

  finish() {
    if (!this.started || this.over) return;
    this.timeLeft = 0;
    this.end("Time's up!");
  }

  private end(msg: string) {
    if (this.over) return;
    this.over = true;
    this.speed = 0;
    this.message(msg);
    const s = this.score;
    try { this.onRoundEnd?.(s); } catch { /* ignore */ }
  }

  state(): GameState {
    return {
      x: this.x, y: this.y, speed: this.speed, score: this.score, timeLeft: this.timeLeft, lives: this.lives,
      deliveries: this.deliveries, over: this.over, collisions: this.collisions,
      pickup: this.pickup ? { ...this.pickup } : null, target: this.target ? { ...this.target } : null,
      police: this.police.map((p) => ({ x: p.x, y: p.y })),
    };
  }

  update(dt: number) {
    if (this.msgTimer > 0) this.msgTimer -= dt;
    if (this.flash > 0) this.flash -= dt;
    if (!this.started || this.over) return;
    this.elapsed += dt;
    this.timeLeft = Math.max(0, this.timeLeft - dt);
    if (this.timeLeft <= 0) { this.end("Time's up!"); return; }

    // car controls
    const up = this.keys.has("ArrowUp"), down = this.keys.has("ArrowDown");
    const left = this.keys.has("ArrowLeft"), right = this.keys.has("ArrowRight");
    if (up) this.speed += (this.speed < 0 ? 500 : 190) * dt;
    if (down) this.speed -= (this.speed > 0 ? 420 : 140) * dt;
    if (!up && !down) {
      const f = 90 * dt;
      this.speed = Math.abs(this.speed) <= f ? 0 : this.speed - Math.sign(this.speed) * f;
    }
    this.speed = Math.max(-MAX_REV, Math.min(MAX_FWD, this.speed));
    if (left || right) {
      const turnRate = 3.0 * Math.min(1, Math.abs(this.speed) / 60 + 0.25);
      const dir = (right ? 1 : 0) - (left ? 1 : 0);
      this.a += dir * turnRate * dt * (this.speed < 0 ? -1 : 1);
    }
    if (this.speed !== 0) {
      const nx = this.x + Math.cos(this.a) * this.speed * dt;
      const ny = this.y + Math.sin(this.a) * this.speed * dt;
      if (this.blocked(nx, ny, CAR_R)) {
        // slide along walls at low angles; otherwise it's a crash
        const canX = !this.blocked(nx, this.y, CAR_R), canY = !this.blocked(this.x, ny, CAR_R);
        const mx = Math.abs(nx - this.x), my = Math.abs(ny - this.y);
        if (!this.wasHit) this.collisions++;
        this.wasHit = true;
        this.speed = 0;
        this.flash = Math.max(this.flash, 0.15);
        // nudge only along the dominant axis to prevent getting stuck on corners
        if (canX && mx > my * 3) this.x = nx;
        else if (canY && my > mx * 3) this.y = ny;
      } else {
        this.x = nx; this.y = ny;
        this.wasHit = false;
      }
    }

    // packages
    if (this.pickup && Math.hypot(this.x - this.pickup.x, this.y - this.pickup.y) < PICK_R) {
      this.target = this.pickSpot([this.pickup, { x: this.x, y: this.y }], 260);
      this.pickup = null;
      this.pickedAt = this.elapsed;
      this.message("Package picked up! Deliver it to the green target.");
    } else if (this.target && Math.hypot(this.x - this.target.x, this.y - this.target.y) < PICK_R) {
      const s = Math.floor(this.elapsed - this.pickedAt);
      if (this.deliveries < MAX_DELIVERIES) {
        const pts = 100 + Math.max(0, 50 - 5 * s);
        this.score += pts;
        this.message(`Delivered in ${s}s: +${pts}`);
      } else this.message("Delivered (no more points this round)");
      this.deliveries++;
      this.pickup = this.pickSpot([this.target, { x: this.x, y: this.y }], 200);
      this.target = null;
    }

    // police
    if (this.speed > SPEED_LIMIT) this.chaseTimer = 2.0;
    else this.chaseTimer = Math.max(0, this.chaseTimer - dt);
    this.distAge += dt;
    if (this.chaseTimer > 0) {
      if (this.distAge > 0.15) { this.computeDist(); this.distAge = 0; }
      for (const p of this.police) {
        this.movePolice(p, dt);
        if (Math.hypot(p.x - this.x, p.y - this.y) < CAR_R + 11) { this.catchPlayer(); break; }
      }
    }
  }

  private cellOf(x: number, y: number) {
    const gx = Math.max(0, Math.min(this.gw - 1, Math.floor(x / CELL)));
    const gy = Math.max(0, Math.min(this.gh - 1, Math.floor(y / CELL)));
    return gy * this.gw + gx;
  }

  private computeDist() {
    const d = this.dist;
    d.fill(-1);
    const q = new Int32Array(this.gw * this.gh);
    let h = 0, t = 0;
    const s = this.cellOf(this.x, this.y);
    d[s] = 0; q[t++] = s;
    while (h < t) {
      const c = q[h++];
      const cx = c % this.gw, cy = (c - cx) / this.gw;
      const nb = [cx > 0 ? c - 1 : -1, cx < this.gw - 1 ? c + 1 : -1, cy > 0 ? c - this.gw : -1, cy < this.gh - 1 ? c + this.gw : -1];
      for (const n of nb) if (n >= 0 && d[n] < 0 && this.grid[n]) { d[n] = d[c] + 1; q[t++] = n; }
    }
  }

  private movePolice(p: Police, dt: number) {
    let step = POLICE_SPEED * dt;
    const direct = Math.hypot(this.x - p.x, this.y - p.y);
    let tx = this.x, ty = this.y;
    if (direct > CELL * 2) {
      const c = this.cellOf(p.x, p.y);
      const cx = c % this.gw, cy = (c - cx) / this.gw;
      let best = -1, bd = this.dist[c] < 0 ? 1e9 : this.dist[c];
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const nx = cx + dx, ny = cy + dy;
        if (nx < 0 || ny < 0 || nx >= this.gw || ny >= this.gh) continue;
        const n = ny * this.gw + nx;
        if (this.dist[n] >= 0 && this.dist[n] < bd) { bd = this.dist[n]; best = n; }
      }
      if (best >= 0) {
        const bx = best % this.gw, by = (best - bx) / this.gw;
        tx = bx * CELL + CELL / 2; ty = by * CELL + CELL / 2;
      }
    }
    const dx = tx - p.x, dy = ty - p.y, dl = Math.hypot(dx, dy);
    if (dl > 0.001) {
      step = Math.min(step, dl);
      p.x += (dx / dl) * step; p.y += (dy / dl) * step;
      p.a = Math.atan2(dy, dx);
    }
  }

  draw(ctx: CanvasRenderingContext2D, now: number) {
    // ground / roads
    ctx.fillStyle = "#3b3f45";
    ctx.fillRect(0, 0, W, H);
    // lane markings
    ctx.strokeStyle = "#d8c95a";
    ctx.lineWidth = 2;
    ctx.setLineDash([14, 12]);
    ctx.beginPath();
    for (const v of this.vRoads) { ctx.moveTo(v, 0); ctx.lineTo(v, H); }
    for (const h of this.hRoads) { ctx.moveTo(0, h); ctx.lineTo(W, h); }
    ctx.stroke();
    ctx.setLineDash([]);
    // buildings
    for (const b of this.buildings) {
      ctx.fillStyle = "#9a9a90"; // sidewalk
      ctx.fillRect(b.x, b.y, b.w, b.h);
      ctx.fillStyle = b.color;
      ctx.fillRect(b.x + 5, b.y + 5, b.w - 10, b.h - 10);
      ctx.fillStyle = b.roof;
      ctx.fillRect(b.x + 11, b.y + 11, b.w - 22, b.h - 22);
      ctx.fillStyle = "rgba(0,0,0,0.18)";
      for (let wx = b.x + 18; wx < b.x + b.w - 20; wx += 22)
        for (let wy = b.y + 18; wy < b.y + b.h - 20; wy += 22) ctx.fillRect(wx, wy, 8, 8);
    }
    // city edge
    ctx.strokeStyle = "#1c1e22";
    ctx.lineWidth = 6;
    ctx.strokeRect(3, 3, W - 6, H - 6);

    const pulse = 1 + Math.sin(now / 180) * 0.15;
    if (this.pickup) {
      ctx.fillStyle = "rgba(255,170,40,0.35)";
      ctx.beginPath(); ctx.arc(this.pickup.x, this.pickup.y, PICK_R * pulse, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = "#c27a1a";
      ctx.fillRect(this.pickup.x - 8, this.pickup.y - 8, 16, 16);
      ctx.strokeStyle = "#f4d79a"; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.moveTo(this.pickup.x - 8, this.pickup.y); ctx.lineTo(this.pickup.x + 8, this.pickup.y);
      ctx.moveTo(this.pickup.x, this.pickup.y - 8); ctx.lineTo(this.pickup.x, this.pickup.y + 8); ctx.stroke();
    }
    if (this.target) {
      ctx.strokeStyle = "#3be37a"; ctx.lineWidth = 4;
      ctx.beginPath(); ctx.arc(this.target.x, this.target.y, PICK_R * pulse, 0, Math.PI * 2); ctx.stroke();
      ctx.beginPath(); ctx.arc(this.target.x, this.target.y, 7, 0, Math.PI * 2); ctx.stroke();
    }

    // police
    for (const p of this.police) {
      ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.a);
      ctx.fillStyle = "#f2f2f2"; ctx.fillRect(-12, -7, 24, 14);
      ctx.fillStyle = "#1d2a4a"; ctx.fillRect(-6, -7, 12, 14);
      const on = this.chaseTimer > 0 && Math.floor(now / 150) % 2 === 0;
      ctx.fillStyle = on ? "#ff3030" : "#802020"; ctx.fillRect(-2, -6, 4, 5);
      ctx.fillStyle = on ? "#802020" : "#3060ff"; ctx.fillRect(-2, 1, 4, 5);
      ctx.restore();
    }

    // player car
    ctx.save(); ctx.translate(this.x, this.y); ctx.rotate(this.a);
    ctx.fillStyle = "#000000aa"; ctx.fillRect(-12, -6, 26, 14);
    ctx.fillStyle = this.flash > 0 ? "#ffffff" : "#e8452c"; ctx.fillRect(-13, -7, 26, 14);
    ctx.fillStyle = "#2a3540"; ctx.fillRect(2, -5, 6, 10);
    ctx.fillStyle = "#fff6a0"; ctx.fillRect(11, -6, 2, 3); ctx.fillRect(11, 3, 2, 3);
    if (!this.pickup && this.target) { ctx.fillStyle = "#c27a1a"; ctx.fillRect(-10, -4, 8, 8); }
    ctx.restore();

    // arrow toward objective
    const goal = this.pickup || this.target;
    if (goal && this.started && !this.over) {
      const ang = Math.atan2(goal.y - this.y, goal.x - this.x);
      ctx.save(); ctx.translate(this.x + Math.cos(ang) * 26, this.y + Math.sin(ang) * 26); ctx.rotate(ang);
      ctx.fillStyle = this.pickup ? "#ffb347" : "#3be37a";
      ctx.beginPath(); ctx.moveTo(6, 0); ctx.lineTo(-4, -5); ctx.lineTo(-4, 5); ctx.closePath(); ctx.fill();
      ctx.restore();
    }

    // HUD
    ctx.fillStyle = "rgba(10,12,16,0.75)";
    ctx.fillRect(8, 8, 944, 30);
    ctx.font = "bold 16px sans-serif";
    ctx.textBaseline = "middle";
    ctx.fillStyle = "#ffffff";
    ctx.textAlign = "left";
    ctx.fillText(`Score ${this.score}`, 18, 23);
    ctx.fillText(`Time ${Math.ceil(this.timeLeft)}`, 160, 23);
    ctx.fillText(`Lives ${"♥".repeat(this.lives)}`, 280, 23);
    ctx.fillText(`Deliveries ${this.deliveries}`, 420, 23);
    const kmh = Math.round(Math.abs(this.speed) / 3);
    const over = this.speed > SPEED_LIMIT;
    ctx.fillStyle = over ? "#ff5a5a" : "#9fe0a8";
    ctx.fillText(`Speed ${kmh} / limit ${Math.round(SPEED_LIMIT / 3)}`, 590, 23);
    if (this.chaseTimer > 0 && this.started && !this.over) {
      ctx.fillStyle = "#ff5a5a"; ctx.textAlign = "right"; ctx.fillText("POLICE CHASE!", 942, 23);
    }
    if (this.flash > 0.2) { ctx.fillStyle = `rgba(255,40,40,${(this.flash - 0.2) * 0.5})`; ctx.fillRect(0, 0, W, H); }
    ctx.textAlign = "center";
    if (this.msgTimer > 0 && this.started && !this.over) {
      ctx.fillStyle = "rgba(10,12,16,0.7)"; ctx.fillRect(W / 2 - 240, H - 50, 480, 32);
      ctx.fillStyle = "#fff"; ctx.fillText(this.lastMsg, W / 2, H - 34);
    }
    if (!this.started || this.over) {
      ctx.fillStyle = "rgba(10,12,16,0.72)"; ctx.fillRect(W / 2 - 260, H / 2 - 80, 520, 160);
      ctx.fillStyle = "#ffd25a"; ctx.font = "bold 34px sans-serif";
      ctx.fillText(this.over ? "Round over" : "Gridlock Courier", W / 2, H / 2 - 40);
      ctx.font = "18px sans-serif"; ctx.fillStyle = "#fff";
      ctx.fillText(this.over ? `${this.lastMsg}  Final score: ${this.score}` : "Pick up packages, deliver them fast, watch the speed limit.", W / 2, H / 2 + 4);
      ctx.fillText("Press Enter or click Start to play", W / 2, H / 2 + 40);
    }
  }
}
