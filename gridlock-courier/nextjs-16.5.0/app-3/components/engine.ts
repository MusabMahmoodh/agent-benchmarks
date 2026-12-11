// Gridlock Courier game engine: simulation and canvas drawing.
// Everything is drawn with plain shapes; no images, sounds or fonts are loaded.

export const W = 960;
export const H = 640;
export const TILE = 32;
export const COLS = W / TILE; // 30
export const ROWS = H / TILE; // 20

export const ROUND_SECONDS = 120;
export const START_LIVES = 3;
export const MAX_DELIVERIES = 30;
export const SPEED_LIMIT = 150; // px/s
const MAX_SPEED = 270;
const MAX_REVERSE = 90;
const ACCEL = 260;
const BRAKE = 480;
const DRAG = 90;
const TURN_RATE = 3.0; // rad/s at full steering
const CAR_RADIUS = 9;
const POINT_RADIUS = 20;
const POLICE_CHASE_SPEED = 185;
const POLICE_RETURN_SPEED = 110;
const CATCH_DIST = 20;
const STEP = 1 / 120;
const GRACE_SECONDS = 2.5;

export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight";
const KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"];

export interface Pt { x: number; y: number }

export interface GameState {
  x: number; y: number; speed: number; score: number; timeLeft: number; lives: number;
  deliveries: number; over: boolean; collisions: number;
  pickup: Pt | null; target: Pt | null; police: Pt[];
}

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

function hashSeed(n: number, salt: number) {
  let h = (n ^ (salt * 0x9e3779b1)) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) >>> 0;
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0;
  return (h ^ (h >>> 16)) >>> 0;
}

interface Building { x: number; y: number; w: number; h: number; color: string; roof: string; kind: number }

interface Police { x: number; y: number; homeX: number; homeY: number; angle: number; field: Int16Array | null }

const BUILDING_COLORS = [
  ["#5b6378", "#6c758c"], ["#7a5c4f", "#8d6d5f"], ["#4f6a73", "#5f7d87"], ["#6b5b7a", "#7d6c8e"],
  ["#5c6e52", "#6d8162"], ["#806a45", "#947c55"], ["#4a5568", "#5a667c"], ["#735050", "#866060"],
];

export class Game {
  readonly seed: number;
  // grid: 1 = road, 0 = blocked
  grid: Uint8Array = new Uint8Array(COLS * ROWS);
  roadCols: number[] = [];
  roadRows: number[] = [];
  buildings: Building[] = [];
  parks: { x: number; y: number; w: number; h: number; trees: Pt[] }[] = [];
  startPos: Pt = { x: 0, y: 0 };
  policeHomes: Pt[] = [];

  // round state
  x = 0; y = 0; angle = 0; speed = 0;
  score = 0; lives = START_LIVES; deliveries = 0; collisions = 0;
  elapsed = 0; over = false; started = false;
  pickup: Pt | null = null; target: Pt | null = null; pickupTime = 0;
  police: Police[] = [];
  chasing = false;
  graceUntil = 0; // after a catch, police hold off for a moment
  private touchingWall = false;
  private spawnRng: () => number = Math.random;
  private keyCount: Record<Key, number> = { ArrowUp: 0, ArrowDown: 0, ArrowLeft: 0, ArrowRight: 0 };
  private fieldTimer = 0;
  private playerField: Int16Array | null = null;
  private flash: { text: string; until: number; color: string } | null = null;
  private lastTick = 0;
  private acc = 0;
  private timer: ReturnType<typeof setInterval> | null = null;
  private ctx: CanvasRenderingContext2D | null = null;
  private cityLayer: HTMLCanvasElement | null = null;
  onRoundEnd: ((score: number) => void) | null = null;

  constructor(seed: number) {
    this.seed = seed >>> 0;
    this.buildCity();
    this.resetRound();
    this.started = false;
  }

  // ---------- city generation ----------
  private buildCity() {
    const rng = mulberry32(hashSeed(this.seed, 1));
    const ri = (a: number, b: number) => a + Math.floor(rng() * (b - a + 1));
    const pickLines = (count: number) => {
      // roads are 2 tiles wide; blocks between them are 3..6 tiles
      for (;;) {
        const lines: number[] = [];
        let p = ri(1, 3);
        while (p + 2 <= count - 1) {
          lines.push(p);
          p += 2 + ri(3, 6);
        }
        if (lines.length >= 3 && count - (lines[lines.length - 1] + 2) <= 5) return lines;
      }
    };
    this.roadCols = pickLines(COLS);
    this.roadRows = pickLines(ROWS);
    this.grid.fill(0);
    for (const c of this.roadCols) for (let r = 0; r < ROWS; r++) { this.grid[r * COLS + c] = 1; this.grid[r * COLS + c + 1] = 1; }
    for (const r of this.roadRows) for (let c = 0; c < COLS; c++) { this.grid[r * COLS + c] = 1; this.grid[(r + 1) * COLS + c] = 1; }

    // Close a few road segments with buildings for variety, keeping the network connected.
    const segs: { cells: number[] }[] = [];
    for (let i = 0; i < this.roadRows.length; i++) {
      for (let j = 0; j + 1 < this.roadCols.length; j++) {
        const r = this.roadRows[i], c0 = this.roadCols[j] + 2, c1 = this.roadCols[j + 1];
        const cells: number[] = [];
        for (let c = c0; c < c1; c++) cells.push(r * COLS + c, (r + 1) * COLS + c);
        segs.push({ cells });
      }
    }
    for (let j = 0; j < this.roadCols.length; j++) {
      for (let i = 0; i + 1 < this.roadRows.length; i++) {
        const c = this.roadCols[j], r0 = this.roadRows[i] + 2, r1 = this.roadRows[i + 1];
        const cells: number[] = [];
        for (let r = r0; r < r1; r++) cells.push(r * COLS + c, r * COLS + c + 1);
        segs.push({ cells });
      }
    }
    const closeCount = ri(2, 4);
    for (let k = 0, tries = 0; k < closeCount && tries < 40; tries++) {
      const s = segs[Math.floor(rng() * segs.length)];
      if (s.cells.length === 0 || this.grid[s.cells[0]] === 0) continue;
      for (const i of s.cells) this.grid[i] = 0;
      if (this.connected()) k++;
      else for (const i of s.cells) this.grid[i] = 1;
    }

    // Buildings: fill each maximal blocked rectangle area tile region with lots.
    const used = new Uint8Array(COLS * ROWS);
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const i = r * COLS + c;
        if (this.grid[i] || used[i]) continue;
        let w = 0;
        while (c + w < COLS && !this.grid[r * COLS + c + w] && !used[r * COLS + c + w]) w++;
        let h = 0;
        outer: while (r + h < ROWS) {
          for (let k = 0; k < w; k++) if (this.grid[(r + h) * COLS + c + k] || used[(r + h) * COLS + c + k]) break outer;
          h++;
        }
        for (let rr = r; rr < r + h; rr++) for (let cc = c; cc < c + w; cc++) used[rr * COLS + cc] = 1;
        this.fillBlock(c * TILE, r * TILE, w * TILE, h * TILE, rng);
      }
    }

    // Start: an intersection, facing right along its road.
    const inter: Pt[] = [];
    for (const r of this.roadRows) for (const c of this.roadCols) inter.push({ x: (c + 1) * TILE, y: (r + 1) * TILE });
    const midRows = this.roadRows.slice(1, -1).length ? this.roadRows.slice(1, -1) : this.roadRows;
    const sr = midRows[Math.floor(rng() * midRows.length)];
    const sc = this.roadCols[Math.floor(rng() * Math.min(2, this.roadCols.length))];
    this.startPos = { x: (sc + 1) * TILE, y: (sr + 1) * TILE };

    // Police homes: intersections far from the start.
    // Never on the start's own road, so a fresh car does not drive straight into a parked patrol.
    const offRow = inter.filter((p) => p.y !== this.startPos.y && p.x !== this.startPos.x);
    const far = offRow.filter((p) => Math.hypot(p.x - this.startPos.x, p.y - this.startPos.y) > 380);
    const pool = far.length >= 3 ? far : offRow.length >= 3 ? offRow : inter.filter((p) => p.x !== this.startPos.x || p.y !== this.startPos.y);
    const homes: Pt[] = [];
    const nPolice = 3;
    while (homes.length < nPolice && pool.length) {
      const k = Math.floor(rng() * pool.length);
      homes.push(pool.splice(k, 1)[0]);
    }
    this.policeHomes = homes;
  }

  private fillBlock(x: number, y: number, w: number, h: number, rng: () => number) {
    // Occasionally a park, otherwise several buildings with a sidewalk margin.
    if (w >= 96 && h >= 96 && rng() < 0.15) {
      const trees: Pt[] = [];
      const n = Math.floor((w * h) / 2200);
      for (let i = 0; i < n; i++) trees.push({ x: x + 12 + rng() * (w - 24), y: y + 12 + rng() * (h - 24) });
      this.parks.push({ x, y, w, h, trees });
      return;
    }
    const m = 5;
    const split = (bx: number, by: number, bw: number, bh: number, depth: number) => {
      if (depth > 0 && (bw > 70 || bh > 70) && rng() < 0.85) {
        if (bw >= bh) {
          const cut = Math.round(bw * (0.35 + rng() * 0.3));
          split(bx, by, cut, bh, depth - 1);
          split(bx + cut, by, bw - cut, bh, depth - 1);
        } else {
          const cut = Math.round(bh * (0.35 + rng() * 0.3));
          split(bx, by, bw, cut, depth - 1);
          split(bx, by + cut, bw, bh - cut, depth - 1);
        }
        return;
      }
      const col = BUILDING_COLORS[Math.floor(rng() * BUILDING_COLORS.length)];
      this.buildings.push({ x: bx + 2, y: by + 2, w: bw - 4, h: bh - 4, color: col[0], roof: col[1], kind: Math.floor(rng() * 3) });
    };
    split(x + m, y + m, w - 2 * m, h - 2 * m, 3);
  }

  private connected(): boolean {
    const start = this.grid.indexOf(1);
    if (start < 0) return false;
    const seen = new Uint8Array(COLS * ROWS);
    const q = [start];
    seen[start] = 1;
    let n = 1;
    while (q.length) {
      const i = q.pop()!;
      const c = i % COLS, r = (i / COLS) | 0;
      const nb = [c > 0 ? i - 1 : -1, c < COLS - 1 ? i + 1 : -1, r > 0 ? i - COLS : -1, r < ROWS - 1 ? i + COLS : -1];
      for (const j of nb) if (j >= 0 && this.grid[j] && !seen[j]) { seen[j] = 1; n++; q.push(j); }
    }
    let total = 0;
    for (let i = 0; i < this.grid.length; i++) total += this.grid[i];
    return n === total;
  }

  isRoad(px: number, py: number) {
    if (px < 0 || py < 0 || px >= W || py >= H) return false;
    return this.grid[((py / TILE) | 0) * COLS + ((px / TILE) | 0)] === 1;
  }

  // circle vs blocked tiles and city edge
  private blocked(px: number, py: number, rad: number) {
    if (px - rad < 0 || py - rad < 0 || px + rad > W || py + rad > H) return true;
    const c0 = Math.floor((px - rad) / TILE), c1 = Math.floor((px + rad) / TILE);
    const r0 = Math.floor((py - rad) / TILE), r1 = Math.floor((py + rad) / TILE);
    for (let r = r0; r <= r1; r++) {
      for (let c = c0; c <= c1; c++) {
        if (c < 0 || r < 0 || c >= COLS || r >= ROWS) continue;
        if (this.grid[r * COLS + c]) continue;
        const nx = Math.max(c * TILE, Math.min(px, (c + 1) * TILE));
        const ny = Math.max(r * TILE, Math.min(py, (r + 1) * TILE));
        if ((px - nx) ** 2 + (py - ny) ** 2 < rad * rad) return true;
      }
    }
    return false;
  }

  // ---------- round control ----------
  resetRound() {
    this.x = this.startPos.x; this.y = this.startPos.y; this.angle = 0; this.speed = 0;
    this.score = 0; this.lives = START_LIVES; this.deliveries = 0; this.collisions = 0;
    this.elapsed = 0; this.over = false; this.started = true; this.chasing = false; this.graceUntil = 0;
    this.touchingWall = false; this.flash = null; this.fieldTimer = 0; this.playerField = null;
    this.spawnRng = mulberry32(hashSeed(this.seed, 2));
    this.police = this.policeHomes.map((p) => ({ x: p.x, y: p.y, homeX: p.x, homeY: p.y, angle: 0, field: null }));
    for (const p of this.police) p.field = this.distanceField(p.homeX, p.homeY);
    this.target = null;
    this.pickup = this.spawnPoint();
    this.pickupTime = 0;
  }

  private spawnPoint(): Pt {
    const cells: number[] = [];
    for (let i = 0; i < this.grid.length; i++) if (this.grid[i]) cells.push(i);
    for (let tries = 0; tries < 200; tries++) {
      const i = cells[Math.floor(this.spawnRng() * cells.length)];
      const p = { x: (i % COLS) * TILE + TILE / 2, y: ((i / COLS) | 0) * TILE + TILE / 2 };
      if (Math.hypot(p.x - this.x, p.y - this.y) >= 260) return p;
    }
    const i = cells[Math.floor(this.spawnRng() * cells.length)];
    return { x: (i % COLS) * TILE + TILE / 2, y: ((i / COLS) | 0) * TILE + TILE / 2 };
  }

  start() {
    this.resetRound();
    for (const k of KEYS) this.keyCount[k] = 0;
    this.lastTick = performance.now();
    this.acc = 0;
    this.say("GO!", "#9fe0a8", 1);
  }

  finish() {
    if (!this.started || this.over) return;
    this.endRound("TIME UP");
  }

  catchPlayer() {
    if (!this.started || this.over) return;
    this.lives = Math.max(0, this.lives - 1);
    for (const p of this.police) { p.x = p.homeX; p.y = p.homeY; }
    this.chasing = false;
    this.graceUntil = this.elapsed + GRACE_SECONDS;
    if (this.lives <= 0) this.endRound("BUSTED");
    else this.say("CAUGHT! -1 life", "#ff7b7b", 1.5);
  }

  private endRound(reason: string) {
    this.over = true;
    this.speed = 0;
    for (const k of KEYS) this.keyCount[k] = 0;
    this.say(reason, "#f5b942", 9999);
    this.draw();
    if (this.onRoundEnd) this.onRoundEnd(this.score);
  }

  private say(text: string, color: string, secs: number) {
    this.flash = { text, color, until: this.elapsed + secs };
  }

  keyDown(k: Key) { this.keyCount[k]++; }
  keyUp(k: Key) { this.keyCount[k] = Math.max(0, this.keyCount[k] - 1); }
  setKey(k: Key, down: boolean) {
    // used by the real keyboard: one virtual "hold" slot per key
    if (down && !this.kbd[k]) { this.kbd[k] = true; this.keyDown(k); }
    else if (!down && this.kbd[k]) { this.kbd[k] = false; this.keyUp(k); }
  }
  releaseKeyboard() { for (const k of KEYS) this.setKey(k, false); }
  private kbd: Record<Key, boolean> = { ArrowUp: false, ArrowDown: false, ArrowLeft: false, ArrowRight: false };
  private held(k: Key) { return this.keyCount[k] > 0; }

  press(key: string, ms: number): Promise<void> {
    if (!KEYS.includes(key as Key)) return Promise.reject(new Error(`unknown key ${key}`));
    const k = key as Key;
    const dur = Math.max(0, Number(ms) || 0);
    this.keyDown(k);
    return new Promise((resolve) => {
      setTimeout(() => {
        this.keyUp(k);
        resolve();
      }, dur);
    });
  }

  state(): GameState {
    return {
      x: this.x, y: this.y, speed: this.speed, score: this.score,
      timeLeft: Math.max(0, ROUND_SECONDS - this.elapsed), lives: this.lives,
      deliveries: this.deliveries, over: this.over, collisions: this.collisions,
      pickup: this.pickup ? { ...this.pickup } : null,
      target: this.target ? { ...this.target } : null,
      police: this.police.map((p) => ({ x: p.x, y: p.y })),
    };
  }

  // ---------- simulation ----------
  private distanceField(px: number, py: number): Int16Array {
    const f = new Int16Array(COLS * ROWS).fill(-1);
    let c = Math.floor(px / TILE), r = Math.floor(py / TILE);
    c = Math.max(0, Math.min(COLS - 1, c)); r = Math.max(0, Math.min(ROWS - 1, r));
    const s = r * COLS + c;
    const q = [s];
    f[s] = 0;
    for (let h = 0; h < q.length; h++) {
      const i = q[h];
      const cc = i % COLS, rr = (i / COLS) | 0;
      const nb = [cc > 0 ? i - 1 : -1, cc < COLS - 1 ? i + 1 : -1, rr > 0 ? i - COLS : -1, rr < ROWS - 1 ? i + COLS : -1];
      for (const j of nb) if (j >= 0 && this.grid[j] && f[j] < 0) { f[j] = f[i] + 1; q.push(j); }
    }
    return f;
  }

  private stepToward(p: Police, field: Int16Array, goalX: number, goalY: number, speed: number, dt: number) {
    const c = Math.floor(p.x / TILE), r = Math.floor(p.y / TILE);
    const i = r * COLS + c;
    let tx = goalX, ty = goalY;
    const here = field[i];
    if (here > 1) {
      let best = -1, bestD = here;
      const nb = [c > 0 ? i - 1 : -1, c < COLS - 1 ? i + 1 : -1, r > 0 ? i - COLS : -1, r < ROWS - 1 ? i + COLS : -1];
      for (const j of nb) if (j >= 0 && field[j] >= 0 && field[j] < bestD) { bestD = field[j]; best = j; }
      if (best >= 0) { tx = (best % COLS) * TILE + TILE / 2; ty = ((best / COLS) | 0) * TILE + TILE / 2; }
    }
    const dx = tx - p.x, dy = ty - p.y, d = Math.hypot(dx, dy);
    if (d < 0.01) return;
    const mv = Math.min(d, speed * dt);
    const nx = p.x + (dx / d) * mv, ny = p.y + (dy / d) * mv;
    if (this.isRoad(nx, ny)) { p.x = nx; p.y = ny; }
    p.angle = Math.atan2(dy, dx);
  }

  private update(dt: number) {
    if (!this.started || this.over) return;
    this.elapsed += dt;
    if (this.elapsed >= ROUND_SECONDS) {
      this.elapsed = ROUND_SECONDS;
      this.endRound("TIME UP");
      return;
    }

    // --- car ---
    const up = this.held("ArrowUp"), down = this.held("ArrowDown");
    const left = this.held("ArrowLeft"), right = this.held("ArrowRight");
    if (up && !down) {
      this.speed += (this.speed < 0 ? BRAKE : ACCEL) * dt;
    } else if (down && !up) {
      this.speed -= (this.speed > 0 ? BRAKE : ACCEL * 0.6) * dt;
    } else {
      const d = DRAG * dt;
      this.speed = Math.abs(this.speed) <= d ? 0 : this.speed - Math.sign(this.speed) * d;
    }
    this.speed = Math.max(-MAX_REVERSE, Math.min(MAX_SPEED, this.speed));
    const steer = (right ? 1 : 0) - (left ? 1 : 0);
    if (steer !== 0 && this.speed !== 0) {
      const grip = Math.min(1, Math.abs(this.speed) / 50);
      this.angle += steer * TURN_RATE * grip * Math.sign(this.speed) * dt;
    }
    if (this.speed !== 0) {
      const nx = this.x + Math.cos(this.angle) * this.speed * dt;
      const ny = this.y + Math.sin(this.angle) * this.speed * dt;
      if (this.blocked(nx, ny, CAR_RADIUS)) {
        if (!this.touchingWall) {
          this.collisions++;
          this.say("BUMP!", "#ffb36b", 0.6);
        }
        this.touchingWall = true;
        this.speed = 0;
      } else {
        this.x = nx; this.y = ny;
        // Still pressed up against the wall (creeping forward a fraction of a pixel)?
        // Then it is the same contact, not a new collision.
        const dir = Math.sign(this.speed) * 2;
        this.touchingWall = this.touchingWall &&
          this.blocked(nx + Math.cos(this.angle) * dir, ny + Math.sin(this.angle) * dir, CAR_RADIUS);
      }
    }

    // --- packages ---
    if (this.pickup && Math.hypot(this.x - this.pickup.x, this.y - this.pickup.y) < POINT_RADIUS) {
      this.pickup = null;
      this.pickupTime = this.elapsed;
      this.target = this.spawnPoint();
      this.say("Package picked up", "#ffd36b", 1);
    } else if (this.target && Math.hypot(this.x - this.target.x, this.y - this.target.y) < POINT_RADIUS) {
      const s = Math.floor(this.elapsed - this.pickupTime);
      const bonus = Math.max(0, 50 - 5 * s);
      if (this.deliveries < MAX_DELIVERIES) {
        this.deliveries++;
        this.score += 100 + bonus;
        this.say(`Delivered! +${100 + bonus}`, "#9fe0a8", 1.2);
      } else {
        this.say("Delivered (no more points this round)", "#9aa3b5", 1.2);
      }
      this.target = null;
      this.pickup = this.spawnPoint();
    }

    // --- police ---
    this.chasing = Math.abs(this.speed) > SPEED_LIMIT && this.elapsed >= this.graceUntil;
    if (this.chasing) {
      this.fieldTimer -= dt;
      if (this.fieldTimer <= 0 || !this.playerField) {
        this.playerField = this.distanceField(this.x, this.y);
        this.fieldTimer = 0.2;
      }
    }
    for (const p of this.police) {
      if (this.chasing) this.stepToward(p, this.playerField!, this.x, this.y, POLICE_CHASE_SPEED, dt);
      else if (p.x !== p.homeX || p.y !== p.homeY) this.stepToward(p, p.field!, p.homeX, p.homeY, POLICE_RETURN_SPEED, dt);
    }
    for (const p of this.police) {
      if (this.elapsed < this.graceUntil) break; // brief grace period right after a catch
      if (Math.hypot(p.x - this.x, p.y - this.y) < CATCH_DIST) {
        this.catchPlayer();
        break;
      }
    }
  }

  // ---------- loop ----------
  attach(canvas: HTMLCanvasElement) {
    this.ctx = canvas.getContext("2d");
    this.cityLayer = null;
    this.lastTick = performance.now();
    if (this.timer) clearInterval(this.timer);
    this.timer = setInterval(() => this.tick(), 1000 / 60);
    this.draw();
  }

  detach() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    this.ctx = null;
  }

  private tick() {
    const now = performance.now();
    let dt = (now - this.lastTick) / 1000;
    this.lastTick = now;
    if (dt > 0.5) dt = 0.5; // after a long stall, don't jump too far
    this.acc += dt;
    while (this.acc >= STEP) {
      this.update(STEP);
      this.acc -= STEP;
    }
    this.draw();
  }

  // ---------- drawing ----------
  private renderCity(): HTMLCanvasElement {
    const cv = document.createElement("canvas");
    cv.width = W; cv.height = H;
    const g = cv.getContext("2d")!;
    // sidewalks/ground under blocks
    g.fillStyle = "#3b3f47";
    g.fillRect(0, 0, W, H);
    // roads
    g.fillStyle = "#2a2d33";
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) if (this.grid[r * COLS + c]) g.fillRect(c * TILE, r * TILE, TILE, TILE);
    // lane markings
    g.strokeStyle = "#c9b458";
    g.lineWidth = 2;
    g.setLineDash([10, 10]);
    for (const r of this.roadRows) {
      const y = (r + 1) * TILE;
      let c = 0;
      while (c < COLS) {
        if (!this.grid[r * COLS + c] || this.roadCols.some((rc) => c === rc || c === rc + 1)) { c++; continue; }
        const c0 = c;
        while (c < COLS && this.grid[r * COLS + c] && !this.roadCols.some((rc) => c === rc || c === rc + 1)) c++;
        g.beginPath(); g.moveTo(c0 * TILE + 4, y); g.lineTo(c * TILE - 4, y); g.stroke();
      }
    }
    for (const cc of this.roadCols) {
      const x = (cc + 1) * TILE;
      let r = 0;
      while (r < ROWS) {
        if (!this.grid[r * COLS + cc] || this.roadRows.some((rr) => r === rr || r === rr + 1)) { r++; continue; }
        const r0 = r;
        while (r < ROWS && this.grid[r * COLS + cc] && !this.roadRows.some((rr) => r === rr || r === rr + 1)) r++;
        g.beginPath(); g.moveTo(x, r0 * TILE + 4); g.lineTo(x, r * TILE - 4); g.stroke();
      }
    }
    g.setLineDash([]);
    // crosswalk stripes at intersections
    g.fillStyle = "rgba(230,230,230,0.25)";
    for (const r of this.roadRows) for (const c of this.roadCols) {
      if (!this.grid[r * COLS + c]) continue;
      const x = c * TILE, y = r * TILE;
      for (let k = 0; k < 6; k++) {
        if (this.isRoad(x - 4, y + 4)) g.fillRect(x - 6, y + 4 + k * 10, 5, 6);
        if (this.isRoad(x + 2 * TILE + 4, y + 4)) g.fillRect(x + 2 * TILE + 1, y + 4 + k * 10, 5, 6);
        if (this.isRoad(x + 4, y - 4)) g.fillRect(x + 4 + k * 10, y - 6, 6, 5);
        if (this.isRoad(x + 4, y + 2 * TILE + 4)) g.fillRect(x + 4 + k * 10, y + 2 * TILE + 1, 6, 5);
      }
    }
    // parks
    for (const p of this.parks) {
      g.fillStyle = "#355e3b";
      g.fillRect(p.x + 4, p.y + 4, p.w - 8, p.h - 8);
      g.fillStyle = "#7a6a4a";
      g.fillRect(p.x + p.w / 2 - 3, p.y + 4, 6, p.h - 8);
      for (const t of p.trees) {
        g.fillStyle = "#24452a"; g.beginPath(); g.arc(t.x + 2, t.y + 2, 8, 0, Math.PI * 2); g.fill();
        g.fillStyle = "#4c8a52"; g.beginPath(); g.arc(t.x, t.y, 8, 0, Math.PI * 2); g.fill();
      }
    }
    // buildings with shadows
    for (const b of this.buildings) {
      g.fillStyle = "rgba(0,0,0,0.35)";
      g.fillRect(b.x + 4, b.y + 4, b.w, b.h);
      g.fillStyle = b.color;
      g.fillRect(b.x, b.y, b.w, b.h);
      g.fillStyle = b.roof;
      g.fillRect(b.x + 4, b.y + 4, b.w - 8, b.h - 8);
      if (b.kind === 0 && b.w > 24 && b.h > 24) {
        g.fillStyle = "rgba(0,0,0,0.25)";
        g.fillRect(b.x + b.w / 2 - 6, b.y + b.h / 2 - 6, 12, 12);
      } else if (b.kind === 1) {
        g.strokeStyle = "rgba(255,255,255,0.08)";
        g.lineWidth = 1;
        for (let yy = b.y + 8; yy < b.y + b.h - 6; yy += 8) { g.beginPath(); g.moveTo(b.x + 6, yy); g.lineTo(b.x + b.w - 6, yy); g.stroke(); }
      } else if (b.w > 20 && b.h > 20) {
        g.fillStyle = "rgba(160,200,220,0.25)";
        g.beginPath(); g.arc(b.x + b.w - 12, b.y + 12, 5, 0, Math.PI * 2); g.fill();
      }
    }
    // city edge
    g.strokeStyle = "#151820";
    g.lineWidth = 4;
    g.strokeRect(2, 2, W - 4, H - 4);
    return cv;
  }

  private drawCar(g: CanvasRenderingContext2D, x: number, y: number, a: number, body: string, police: boolean, t: number) {
    g.save();
    g.translate(x, y);
    g.rotate(a);
    g.fillStyle = "rgba(0,0,0,0.4)";
    g.fillRect(-11, -6, 24, 15);
    g.fillStyle = body;
    g.beginPath();
    g.roundRect(-12, -7, 24, 14, 3);
    g.fill();
    g.fillStyle = police ? "#e8ecf2" : "#2b3a4a";
    g.fillRect(2, -5, 5, 10); // windshield
    g.fillStyle = police ? "#e8ecf2" : "#22303d";
    g.fillRect(-9, -5, 4, 10); // rear window
    if (police) {
      const on = Math.floor(t * 8) % 2 === 0;
      g.fillStyle = on ? "#ff3b3b" : "#3b6bff";
      g.fillRect(-3, -6, 3, 6);
      g.fillStyle = on ? "#3b6bff" : "#ff3b3b";
      g.fillRect(-3, 0, 3, 6);
    } else {
      g.fillStyle = "#fff6c0";
      g.fillRect(10, -6, 2, 3);
      g.fillRect(10, 3, 2, 3);
    }
    g.restore();
  }

  draw() {
    const g = this.ctx;
    if (!g) return;
    if (!this.cityLayer) this.cityLayer = this.renderCity();
    const t = this.elapsed;
    const wall = performance.now() / 1000;
    g.drawImage(this.cityLayer, 0, 0);

    // pickup and target
    if (this.pickup) {
      const pulse = 1 + 0.15 * Math.sin(wall * 6);
      g.save();
      g.translate(this.pickup.x, this.pickup.y);
      g.fillStyle = "rgba(245,185,66,0.25)";
      g.beginPath(); g.arc(0, 0, POINT_RADIUS * pulse, 0, Math.PI * 2); g.fill();
      g.fillStyle = "#c98a2b";
      g.fillRect(-8, -8, 16, 16);
      g.strokeStyle = "#f7e2a8"; g.lineWidth = 2;
      g.beginPath(); g.moveTo(0, -8); g.lineTo(0, 8); g.moveTo(-8, 0); g.lineTo(8, 0); g.stroke();
      g.restore();
    }
    if (this.target) {
      const pulse = 1 + 0.2 * Math.sin(wall * 5);
      g.save();
      g.translate(this.target.x, this.target.y);
      g.strokeStyle = "#5fe08a"; g.lineWidth = 3;
      g.beginPath(); g.arc(0, 0, POINT_RADIUS * pulse * 0.8, 0, Math.PI * 2); g.stroke();
      g.beginPath(); g.arc(0, 0, 6, 0, Math.PI * 2); g.fillStyle = "#5fe08a"; g.fill();
      g.restore();
    }

    // police
    for (const p of this.police) this.drawCar(g, p.x, p.y, p.angle, "#1c2a6b", true, wall);
    // player car
    this.drawCar(g, this.x, this.y, this.angle, this.target ? "#e0a020" : "#d6453b", false, wall);

    // direction arrow to current goal
    const goal = this.pickup || this.target;
    if (goal && this.started && !this.over) {
      const dx = goal.x - this.x, dy = goal.y - this.y, d = Math.hypot(dx, dy);
      if (d > 60) {
        const a = Math.atan2(dy, dx);
        g.save();
        g.translate(this.x + Math.cos(a) * 26, this.y + Math.sin(a) * 26);
        g.rotate(a);
        g.fillStyle = this.pickup ? "#f5b942" : "#5fe08a";
        g.beginPath(); g.moveTo(7, 0); g.lineTo(-4, -5); g.lineTo(-4, 5); g.closePath(); g.fill();
        g.restore();
      }
    }

    // HUD
    g.fillStyle = "rgba(10,12,18,0.78)";
    g.fillRect(8, 8, 944, 34);
    g.font = "bold 16px system-ui, sans-serif";
    g.textBaseline = "middle";
    g.textAlign = "left";
    const timeLeft = Math.max(0, ROUND_SECONDS - this.elapsed);
    g.fillStyle = "#e7e9ee";
    g.fillText(`SCORE ${this.score}`, 20, 25);
    g.fillText(`TIME ${Math.ceil(timeLeft)}`, 150, 25);
    g.fillText(`DELIVERIES ${this.deliveries}/${MAX_DELIVERIES}`, 255, 25);
    g.fillText("LIVES", 450, 25);
    for (let i = 0; i < START_LIVES; i++) {
      g.fillStyle = i < this.lives ? "#d6453b" : "#3a3f4c";
      g.beginPath(); g.arc(510 + i * 18, 25, 6, 0, Math.PI * 2); g.fill();
    }
    const kmh = Math.round(Math.abs(this.speed) / 3);
    const over = Math.abs(this.speed) > SPEED_LIMIT;
    g.fillStyle = over ? "#ff6b6b" : "#e7e9ee";
    g.fillText(`SPEED ${kmh}`, 590, 25);
    // speed limit sign
    g.fillStyle = "#fff"; g.beginPath(); g.arc(700, 25, 13, 0, Math.PI * 2); g.fill();
    g.strokeStyle = "#d33"; g.lineWidth = 3; g.stroke();
    g.fillStyle = "#111"; g.font = "bold 12px system-ui, sans-serif"; g.textAlign = "center";
    g.fillText(String(Math.round(SPEED_LIMIT / 3)), 700, 26);
    g.textAlign = "left"; g.font = "bold 16px system-ui, sans-serif";
    if (this.chasing && !this.over && Math.floor(wall * 4) % 2 === 0) {
      g.fillStyle = "#ff6b6b";
      g.fillText("POLICE PURSUIT", 725, 25);
    } else {
      g.fillStyle = "#9aa3b5";
      g.fillText(this.pickup ? "Go to the package" : this.target ? "Deliver to the green ring" : "", 725, 25);
    }

    // messages
    if (!this.started) {
      this.banner(g, "GRIDLOCK COURIER", "Press Enter or click Start round. Arrow keys drive.");
    } else if (this.over) {
      this.banner(g, this.flash?.text || "ROUND OVER", `Final score ${this.score}  ·  ${this.deliveries} deliveries  ·  Enter to play again`);
    } else if (this.flash && t < this.flash.until) {
      g.font = "bold 28px system-ui, sans-serif";
      g.textAlign = "center";
      g.fillStyle = "rgba(0,0,0,0.6)";
      g.fillText(this.flash.text, W / 2 + 2, 82);
      g.fillStyle = this.flash.color;
      g.fillText(this.flash.text, W / 2, 80);
      g.textAlign = "left";
    }
  }

  private banner(g: CanvasRenderingContext2D, title: string, sub: string) {
    g.fillStyle = "rgba(8,10,16,0.72)";
    g.fillRect(0, H / 2 - 70, W, 140);
    g.textAlign = "center";
    g.fillStyle = "#f5b942";
    g.font = "bold 44px system-ui, sans-serif";
    g.fillText(title, W / 2, H / 2 - 18);
    g.fillStyle = "#e7e9ee";
    g.font = "18px system-ui, sans-serif";
    g.fillText(sub, W / 2, H / 2 + 30);
    g.textAlign = "left";
  }
}
