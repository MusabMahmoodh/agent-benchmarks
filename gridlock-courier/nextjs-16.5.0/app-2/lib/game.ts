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

export type Rect = { x: number; y: number; w: number; h: number; color: string; roof: string; height: number };
export type Pt = { x: number; y: number };
export type Vec3 = { x: number; y: number; z: number };
export type Police = { x: number; y: number; sx: number; sy: number; a: number };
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
  over: boolean; collisions: number; pickup: Pt | null; target: Pt | null; police: Pt[]; camera: Vec3;
  chasing: boolean; sound: { engine: boolean; siren: boolean }; heading: number;
};

// Camera rig: the scene uses X = map x, Z = map y, Y = height above the street (map units).
export const CAM_BACK = 120;
export const CAM_HEIGHT = 115;
export const CAM_LOOK_AHEAD = 60;


export class Game {
  private seed: number;
  private rng: () => number = Math.random;
  buildings: Rect[] = [];
  vRoads: number[] = [];
  hRoads: number[] = [];
  // camera (scene coordinates) and the heading it follows
  cam: Vec3 = { x: 0, y: CAM_HEIGHT, z: 0 };
  camLook: Vec3 = { x: 0, y: 0, z: 0 };
  camAngle = 0;
  private camDist = CAM_BACK;
  private spots: Pt[] = [];
  private grid: Uint8Array = new Uint8Array(0); // 1 = drivable
  private gw = Math.ceil(W / CELL);
  private gh = Math.ceil(H / CELL);
  private dist: Int32Array = new Int32Array(0);
  private distAge = 1e9;
  private start0: Pt & { a: number } = { x: 0, y: 0, a: 0 };

  x = 0; y = 0; a = 0; speed = 0;
  steer = 0; // -1..1, eases toward the held direction so turns build up gradually
  score = 0; timeLeft = ROUND; lives = LIVES; deliveries = 0; over = false; started = false; collisions = 0;
  pickup: Pt | null = null; target: Pt | null = null; pickedAt = 0; elapsed = 0;
  police: Police[] = [];
  chaseTimer = 0;
  private wasHit = false;
  flash = 0;
  lastMsg = ""; msgTimer = 0;
  drawNow = false; // ask the renderer for an immediate frame (e.g. when a round starts)
  keys = new Set<Key>();
  private pressCount = new Map<Key, number>();
  onRoundEnd: ((score: number) => void) | null = null;
  // Sound hook: given the game, brings the sound in line and reports what is playing.
  syncSound: ((g: Game) => { engine: boolean; siren: boolean }) | null = null;

  get chasing(): boolean { return this.started && !this.over && this.chaseTimer > 0; }

  soundNow(): { engine: boolean; siren: boolean } {
    try { return this.syncSound ? this.syncSound(this) : { engine: false, siren: false }; }
    catch { return { engine: false, siren: false }; }
  }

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
          this.buildings.push({ x: px, y: by, w: px2 - px, h: by2 - by, color: palette[c], roof: roofs[c], height: 0 });
        }
      }
    }
    // building heights come from their own random stream so the 2D layout stays as before
    const hr = mulberry32(this.seed ^ 0x51ed270b);
    for (const b of this.buildings) b.height = Math.round(45 + hr() * 95 + Math.min(b.w, b.h) * 0.15);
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
    this.x = this.start0.x; this.y = this.start0.y; this.a = this.start0.a; this.speed = 0; this.steer = 0;
    this.score = 0; this.timeLeft = ROUND; this.lives = LIVES; this.deliveries = 0; this.over = false;
    this.collisions = 0; this.wasHit = false; this.elapsed = 0; this.chaseTimer = 0; this.flash = 0;
    this.target = null;
    this.snapCamera();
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
    this.drawNow = true;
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
    this.drawNow = true;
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
      camera: { x: this.cam.x, y: this.cam.y, z: this.cam.z },
      chasing: this.chasing,
      sound: this.soundNow(),
      heading: this.a,
    };
  }

  // How far back the camera can sit behind the car before a building gets in the way.
  private clearBehind(ang: number): number {
    const cx = Math.cos(ang), cy = Math.sin(ang);
    for (let d = 8; d <= CAM_BACK; d += 4) {
      const px = this.x - cx * d, py = this.y - cy * d;
      if (px < -40 || py < -40 || px > W + 40 || py > H + 40) return d;
      for (const b of this.buildings)
        if (px > b.x - 2 && px < b.x + b.w + 2 && py > b.y - 2 && py < b.y + b.h + 2) return Math.max(30, d - 6);
    }
    return CAM_BACK;
  }

  private placeCamera() {
    const ca = this.camAngle;
    const k = this.camDist / CAM_BACK;
    this.cam = { x: this.x - Math.cos(ca) * this.camDist, y: CAM_HEIGHT * (0.55 + 0.45 * k), z: this.y - Math.sin(ca) * this.camDist };
    this.camLook = { x: this.x + Math.cos(ca) * CAM_LOOK_AHEAD, y: 0, z: this.y + Math.sin(ca) * CAM_LOOK_AHEAD };
  }

  snapCamera() {
    this.camAngle = this.a;
    this.camDist = this.clearBehind(this.a);
    this.placeCamera();
  }

  updateCamera(dt: number) {
    let da = this.a - this.camAngle;
    da = Math.atan2(Math.sin(da), Math.cos(da));
    this.camAngle += da * (1 - Math.exp(-dt * 3.2));
    const want = this.clearBehind(this.camAngle);
    const rate = want < this.camDist ? 10 : 2;
    this.camDist += (want - this.camDist) * (1 - Math.exp(-dt * rate));
    this.placeCamera();
  }

  update(dt: number) {
    this.step(dt);
    // the camera follows where the car is after this step, so it never lags a step behind
    this.updateCamera(dt);
  }

  private step(dt: number) {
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
    const dir = (right ? 1 : 0) - (left ? 1 : 0);
    const ds = dir - this.steer, maxDs = 7 * dt;
    this.steer = Math.abs(ds) <= maxDs ? dir : this.steer + Math.sign(ds) * maxDs;
    if (this.steer !== 0) {
      const turnRate = 2.4 * Math.min(1, Math.abs(this.speed) / 60 + 0.25);
      this.a += this.steer * turnRate * dt * (this.speed < 0 ? -1 : 1);
      this.a = Math.atan2(Math.sin(this.a), Math.cos(this.a));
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
      // turn the police car's body gradually toward where it is driving
      let da = Math.atan2(dy, dx) - p.a;
      da = Math.atan2(Math.sin(da), Math.cos(da));
      p.a += da * (1 - Math.exp(-dt * 12));
    }
  }

  // Everything the HUD shows; the renderer redraws the HUD only when this changes.
  hudKey(): string {
    const chase = this.chaseTimer > 0 && this.started && !this.over;
    const msg = this.msgTimer > 0 && this.started && !this.over;
    return [this.score, Math.ceil(this.timeLeft), this.lives, this.deliveries, Math.round(Math.abs(this.speed) / 3),
      this.speed > SPEED_LIMIT, chase, msg, this.started, this.over, this.lastMsg].join("|");
  }

  // HUD layer, drawn on a transparent 2D canvas that the WebGL renderer lays over the 3D scene.
  drawHud(ctx: CanvasRenderingContext2D) {
    ctx.clearRect(0, 0, W, H);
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
