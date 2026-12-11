// Gridlock Courier game engine. Pure canvas drawing, no external assets.

export const W = 960;
export const H = 640;
export const TILE = 40;
export const COLS = W / TILE; // 24
export const ROWS = H / TILE; // 16

export const ROUND_SECONDS = 120;
export const START_LIVES = 3;
export const MAX_DELIVERIES = 30;
export const SPEED_LIMIT = 170; // px/s
const MAX_SPEED = 260;
const MAX_REVERSE = 110;
const ACCEL = 220;
const BRAKE = 420;
const REVERSE_ACCEL = 160;
const FRICTION = 120;
const TURN_RATE = 3.2; // rad/s at full steering
const CAR_LEN = 22;
const CAR_WID = 12;
const POLICE_COUNT = 3;
const POLICE_CHASE_SPEED = 205;
const POLICE_RETURN_SPEED = 90;
const CATCH_DIST = 18;
const REACH_DIST = 20;
const GRACE_SECONDS = 1.5;

export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight";
const KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"];

type Pt = { x: number; y: number };
type Tile = { c: number; r: number };
type Police = { x: number; y: number; home: Tile; next: Tile | null };

export type GameState = {
  x: number;
  y: number;
  speed: number;
  score: number;
  timeLeft: number;
  lives: number;
  deliveries: number;
  over: boolean;
  collisions: number;
  pickup: Pt | null;
  target: Pt | null;
  police: Pt[];
};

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
  let h = (Math.floor(n) ^ (salt * 0x9e3779b1)) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) >>> 0;
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0;
  return (h ^ (h >>> 16)) >>> 0;
}

function roadLines(count: number, rnd: () => number): number[] {
  const lines = [0];
  let p = 0;
  for (;;) {
    const g = 3 + Math.floor(rnd() * 3); // 3..5
    if (p + g >= count - 3) break;
    p += g;
    lines.push(p);
  }
  lines.push(count - 1);
  return lines;
}

const center = (t: Tile): Pt => ({ x: t.c * TILE + TILE / 2, y: t.r * TILE + TILE / 2 });

export class Game {
  readonly seed: number;
  private road: boolean[][] = [];
  private roadTiles: Tile[] = [];
  private blockColors: string[][] = [];
  private colLines: number[] = [];
  private rowLines: number[] = [];
  private rnd: () => number = Math.random;
  private ctx: CanvasRenderingContext2D | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private last = 0;
  private held: Record<Key, number> = { ArrowUp: 0, ArrowDown: 0, ArrowLeft: 0, ArrowRight: 0 };
  private kbd: Record<Key, boolean> = { ArrowUp: false, ArrowDown: false, ArrowLeft: false, ArrowRight: false };

  // round state
  private started = false;
  private running = false;
  private over = false;
  private x = 0;
  private y = 0;
  private angle = 0;
  private speed = 0;
  private score = 0;
  private timeLeft = ROUND_SECONDS;
  private lives = START_LIVES;
  private deliveries = 0;
  private collisions = 0;
  private touching = false;
  private pickup: Pt | null = null;
  private target: Pt | null = null;
  private pickedAt = 0; // elapsed round seconds when the package was picked up
  private elapsed = 0;
  private police: Police[] = [];
  private grace = 0;
  private flash = 0;
  private lastBonus: { text: string; t: number } | null = null;
  private policePos: Tile[] = [];
  private startTile: Tile = { c: 0, r: 0 };

  onRoundEnd: ((score: number) => void) | null = null;

  constructor(seed: number) {
    this.seed = seed;
    this.buildCity();
    this.resetRound();
  }

  // ---------- city ----------
  private buildCity() {
    const r = mulberry32(hashSeed(this.seed, 1));
    this.colLines = roadLines(COLS, r);
    this.rowLines = roadLines(ROWS, r);
    const palette = ["#8a6f5a", "#6f7d8c", "#9b8b6e", "#7c6a8a", "#5f7f6c", "#8c5f5f", "#7a8592"];
    this.road = [];
    this.blockColors = [];
    for (let row = 0; row < ROWS; row++) {
      this.road.push([]);
      this.blockColors.push([]);
      for (let c = 0; c < COLS; c++) {
        const isRoad = this.colLines.includes(c) || this.rowLines.includes(row);
        this.road[row].push(isRoad);
        this.blockColors[row].push(palette[Math.floor(r() * palette.length)]);
      }
    }
    // Close a few road segments between intersections to make the city less regular,
    // while keeping every road tile connected.
    const segs: Tile[][] = [];
    for (let i = 0; i < this.rowLines.length; i++) {
      for (let j = 0; j + 1 < this.colLines.length; j++) {
        const row = this.rowLines[i];
        if (row === 0 || row === ROWS - 1) continue;
        const seg: Tile[] = [];
        for (let c = this.colLines[j] + 1; c < this.colLines[j + 1]; c++) seg.push({ c, r: row });
        segs.push(seg);
      }
    }
    for (let j = 0; j < this.colLines.length; j++) {
      for (let i = 0; i + 1 < this.rowLines.length; i++) {
        const c = this.colLines[j];
        if (c === 0 || c === COLS - 1) continue;
        const seg: Tile[] = [];
        for (let row = this.rowLines[i] + 1; row < this.rowLines[i + 1]; row++) seg.push({ c, r: row });
        segs.push(seg);
      }
    }
    const toClose = Math.floor(segs.length * 0.12);
    for (let k = 0; k < toClose; k++) {
      const seg = segs[Math.floor(r() * segs.length)];
      if (!seg.length || !this.road[seg[0].r][seg[0].c]) continue;
      for (const t of seg) this.road[t.r][t.c] = false;
      if (!this.connected()) for (const t of seg) this.road[t.r][t.c] = true;
    }
    this.roadTiles = [];
    for (let row = 0; row < ROWS; row++)
      for (let c = 0; c < COLS; c++) if (this.road[row][c]) this.roadTiles.push({ c, r: row });
    this.startTile = { c: 0, r: 0 };
    // Police start places: road intersections far from the start
    const inter: Tile[] = [];
    for (const row of this.rowLines) for (const c of this.colLines) if (this.road[row][c]) inter.push({ c, r: row });
    const far = inter.filter((t) => t.c + t.r >= 10);
    this.policePos = [];
    const pool = far.length >= POLICE_COUNT ? far.slice() : inter.slice();
    for (let k = 0; k < POLICE_COUNT && pool.length; k++) {
      const i = Math.floor(r() * pool.length);
      this.policePos.push(pool.splice(i, 1)[0]);
    }
  }

  private connected(): boolean {
    let total = 0;
    let first: Tile | null = null;
    for (let row = 0; row < ROWS; row++)
      for (let c = 0; c < COLS; c++)
        if (this.road[row][c]) {
          total++;
          if (!first) first = { c, r: row };
        }
    if (!first) return false;
    const seen = new Set<number>([first.r * COLS + first.c]);
    const q = [first];
    while (q.length) {
      const t = q.pop()!;
      for (const n of this.neighbors(t)) {
        const k = n.r * COLS + n.c;
        if (!seen.has(k)) {
          seen.add(k);
          q.push(n);
        }
      }
    }
    return seen.size === total;
  }

  private neighbors(t: Tile): Tile[] {
    const out: Tile[] = [];
    for (const [dc, dr] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const c = t.c + dc, r = t.r + dr;
      if (c >= 0 && c < COLS && r >= 0 && r < ROWS && this.road[r][c]) out.push({ c, r });
    }
    return out;
  }

  private isRoadAt(px: number, py: number): boolean {
    if (px < 0 || py < 0 || px >= W || py >= H) return false;
    return this.road[Math.floor(py / TILE)][Math.floor(px / TILE)];
  }

  private carHits(x: number, y: number, a: number): boolean {
    const ca = Math.cos(a), sa = Math.sin(a);
    const hl = CAR_LEN / 2, hw = CAR_WID / 2;
    for (const [lx, ly] of [[hl, hw], [hl, -hw], [-hl, hw], [-hl, -hw], [hl, 0], [-hl, 0], [0, hw], [0, -hw]]) {
      const px = x + lx * ca - ly * sa;
      const py = y + lx * sa + ly * ca;
      if (!this.isRoadAt(px, py)) return true;
    }
    return false;
  }

  // ---------- round ----------
  private resetRound() {
    this.rnd = mulberry32(hashSeed(this.seed, 2));
    const s = center(this.startTile);
    this.x = s.x;
    this.y = s.y;
    this.angle = 0;
    this.speed = 0;
    this.score = 0;
    this.timeLeft = ROUND_SECONDS;
    this.lives = START_LIVES;
    this.deliveries = 0;
    this.collisions = 0;
    this.touching = false;
    this.elapsed = 0;
    this.grace = 0;
    this.flash = 0;
    this.lastBonus = null;
    this.target = null;
    this.pickup = this.randomPoint();
    this.resetPolice();
  }

  private resetPolice() {
    this.police = this.policePos.map((t) => ({ ...center(t), home: t, next: null }));
  }

  private randomPoint(): Pt {
    for (let i = 0; i < 200; i++) {
      const t = this.roadTiles[Math.floor(this.rnd() * this.roadTiles.length)];
      const p = center(t);
      if (Math.hypot(p.x - this.x, p.y - this.y) >= 240) return p;
    }
    return center(this.roadTiles[Math.floor(this.rnd() * this.roadTiles.length)]);
  }

  start() {
    this.resetRound();
    this.started = true;
    this.running = true;
    this.over = false;
    for (const k of KEYS) this.held[k] = 0;
    this.last = performance.now();
    this.draw();
  }

  finish() {
    if (!this.running) return;
    this.endRound();
  }

  private endRound() {
    this.running = false;
    this.over = true;
    this.speed = 0;
    this.draw();
    const cb = this.onRoundEnd;
    if (cb) cb(this.score);
  }

  catchPlayer() {
    if (!this.running) return;
    this.lives = Math.max(0, this.lives - 1);
    this.resetPolice();
    this.grace = GRACE_SECONDS;
    this.flash = 0.6;
    if (this.lives <= 0) this.endRound();
    else this.draw();
  }

  press(key: string, ms: number): Promise<void> {
    if (!KEYS.includes(key as Key)) return Promise.resolve();
    const k = key as Key;
    this.held[k]++;
    return new Promise((resolve) => {
      setTimeout(() => {
        this.held[k] = Math.max(0, this.held[k] - 1);
        resolve();
      }, Math.max(0, Number(ms) || 0));
    });
  }

  setKey(key: string, down: boolean) {
    if (KEYS.includes(key as Key)) this.kbd[key as Key] = down;
  }

  releaseAll() {
    for (const k of KEYS) this.kbd[k] = false;
  }

  private isDown(k: Key) {
    return this.held[k] > 0 || this.kbd[k];
  }

  state(): GameState {
    return {
      x: this.x,
      y: this.y,
      speed: this.speed,
      score: this.score,
      timeLeft: Math.max(0, this.timeLeft),
      lives: this.lives,
      deliveries: this.deliveries,
      over: this.over,
      collisions: this.collisions,
      pickup: this.pickup ? { ...this.pickup } : null,
      target: this.target ? { ...this.target } : null,
      police: this.police.map((p) => ({ x: p.x, y: p.y })),
    };
  }

  speedLimit() {
    return SPEED_LIMIT;
  }

  isRunning() {
    return this.running;
  }

  // ---------- loop ----------
  attach(canvas: HTMLCanvasElement) {
    this.ctx = canvas.getContext("2d");
    this.last = performance.now();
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
    let dt = (now - this.last) / 1000;
    this.last = now;
    if (dt > 0.25) dt = 0.25;
    if (this.running) {
      while (dt > 0 && this.running) {
        const step = Math.min(dt, 1 / 120);
        this.update(step);
        dt -= step;
      }
    }
    this.draw();
  }

  private update(dt: number) {
    this.elapsed += dt;
    this.timeLeft -= dt;
    if (this.grace > 0) this.grace -= dt;
    if (this.flash > 0) this.flash -= dt;
    if (this.timeLeft <= 0) {
      this.timeLeft = 0;
      this.endRound();
      return;
    }

    // --- car physics ---
    const up = this.isDown("ArrowUp"), down = this.isDown("ArrowDown");
    if (up && !down) {
      if (this.speed < 0) this.speed = Math.min(0, this.speed + BRAKE * dt);
      else this.speed = Math.min(MAX_SPEED, this.speed + ACCEL * dt);
    } else if (down && !up) {
      if (this.speed > 0) this.speed = Math.max(0, this.speed - BRAKE * dt);
      else this.speed = Math.max(-MAX_REVERSE, this.speed - REVERSE_ACCEL * dt);
    } else {
      if (this.speed > 0) this.speed = Math.max(0, this.speed - FRICTION * dt);
      else if (this.speed < 0) this.speed = Math.min(0, this.speed + FRICTION * dt);
    }
    const steer = (this.isDown("ArrowRight") ? 1 : 0) - (this.isDown("ArrowLeft") ? 1 : 0);
    if (steer !== 0 && this.speed !== 0) {
      const factor = Math.min(1, Math.abs(this.speed) / 50) * Math.sign(this.speed);
      const na = this.angle + steer * TURN_RATE * factor * dt;
      if (!this.carHits(this.x, this.y, na)) this.angle = na;
    }
    if (this.speed !== 0) {
      const nx = this.x + Math.cos(this.angle) * this.speed * dt;
      const ny = this.y + Math.sin(this.angle) * this.speed * dt;
      if (this.carHits(nx, ny, this.angle)) {
        this.speed = 0;
        if (!this.touching) this.collisions++;
        this.touching = true;
      } else {
        this.x = nx;
        this.y = ny;
        this.touching = false;
      }
    }

    // --- packages ---
    if (this.pickup && Math.hypot(this.pickup.x - this.x, this.pickup.y - this.y) < REACH_DIST) {
      this.pickup = null;
      this.pickedAt = this.elapsed;
      this.target = this.randomPoint();
    } else if (this.target && Math.hypot(this.target.x - this.x, this.target.y - this.y) < REACH_DIST) {
      this.target = null;
      if (this.deliveries < MAX_DELIVERIES) {
        const s = Math.floor(this.elapsed - this.pickedAt);
        const bonus = Math.max(0, 50 - 5 * s);
        this.score += 100 + bonus;
        this.lastBonus = { text: `+100  +${bonus} speed bonus`, t: 2 };
      } else {
        this.lastBonus = { text: "Delivery limit reached", t: 2 };
      }
      this.deliveries++;
      this.pickup = this.randomPoint();
    }
    if (this.lastBonus) {
      this.lastBonus.t -= dt;
      if (this.lastBonus.t <= 0) this.lastBonus = null;
    }

    // --- police ---
    const chasing = Math.abs(this.speed) > SPEED_LIMIT && this.grace <= 0;
    const carTile: Tile = { c: Math.floor(this.x / TILE), r: Math.floor(this.y / TILE) };
    const chaseField = chasing ? this.distanceField(carTile) : null;
    for (const p of this.police) {
      if (chasing) this.movePolice(p, chaseField!, carTile, POLICE_CHASE_SPEED * dt, true);
      else this.movePolice(p, this.distanceField(p.home), p.home, POLICE_RETURN_SPEED * dt, false);
    }
    if (this.grace <= 0) {
      for (const p of this.police) {
        if (Math.hypot(p.x - this.x, p.y - this.y) < CATCH_DIST) {
          this.catchPlayer();
          break;
        }
      }
    }
  }

  private fieldCache = new Map<number, Int16Array>();

  private distanceField(goal: Tile): Int16Array {
    const key = goal.r * COLS + goal.c;
    const cached = this.fieldCache.get(key);
    if (cached) return cached;
    const d = new Int16Array(COLS * ROWS).fill(-1);
    if (goal.c >= 0 && goal.c < COLS && goal.r >= 0 && goal.r < ROWS && this.road[goal.r][goal.c]) {
      d[key] = 0;
      const q: Tile[] = [goal];
      for (let i = 0; i < q.length; i++) {
        const t = q[i];
        for (const n of this.neighbors(t)) {
          const k = n.r * COLS + n.c;
          if (d[k] < 0) {
            d[k] = d[t.r * COLS + t.c] + 1;
            q.push(n);
          }
        }
      }
    }
    this.fieldCache.set(key, d);
    return d;
  }

  private movePolice(p: Police, field: Int16Array, goal: Tile, dist: number, chasing: boolean) {
    let remaining = dist;
    for (let guard = 0; guard < 4 && remaining > 0; guard++) {
      if (!p.next) {
        const cur: Tile = { c: Math.floor(p.x / TILE), r: Math.floor(p.y / TILE) };
        const curD = field[cur.r * COLS + cur.c];
        if (curD === 0) {
          // Same tile as the goal: head straight for the car (or the home centre).
          const g = chasing ? { x: this.x, y: this.y } : center(goal);
          const dx = g.x - p.x, dy = g.y - p.y;
          const len = Math.hypot(dx, dy);
          if (len <= remaining) {
            p.x = g.x;
            p.y = g.y;
          } else {
            p.x += (dx / len) * remaining;
            p.y += (dy / len) * remaining;
          }
          return;
        }
        let best: Tile | null = null;
        let bestD = curD < 0 ? 9999 : curD;
        for (const n of this.neighbors(cur)) {
          const nd = field[n.r * COLS + n.c];
          if (nd >= 0 && nd < bestD) {
            bestD = nd;
            best = n;
          }
        }
        if (!best) return;
        // first snap to the current tile centre if off it
        const cc = center(cur);
        const off = Math.hypot(cc.x - p.x, cc.y - p.y);
        if (off > 0.5) {
          p.next = cur;
        } else {
          p.next = best;
        }
      }
      const tc = center(p.next);
      const dx = tc.x - p.x, dy = tc.y - p.y;
      const len = Math.hypot(dx, dy);
      if (len <= remaining) {
        p.x = tc.x;
        p.y = tc.y;
        remaining -= len;
        p.next = null;
      } else {
        p.x += (dx / len) * remaining;
        p.y += (dy / len) * remaining;
        remaining = 0;
      }
    }
  }

  // ---------- drawing ----------
  draw() {
    const g = this.ctx;
    if (!g) return;
    // ground / roads
    g.fillStyle = "#3b3f45";
    g.fillRect(0, 0, W, H);
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        if (this.road[r][c]) continue;
        const x = c * TILE, y = r * TILE;
        g.fillStyle = "#c9c2b0"; // sidewalk
        g.fillRect(x, y, TILE, TILE);
        g.fillStyle = this.blockColors[r][c];
        g.fillRect(x + 4, y + 4, TILE - 8, TILE - 8);
        g.fillStyle = "rgba(255,255,255,0.12)";
        g.fillRect(x + 8, y + 8, TILE - 20, 6);
        g.fillStyle = "rgba(0,0,0,0.18)";
        g.fillRect(x + 4, y + TILE - 8, TILE - 8, 4);
      }
    }
    // lane markings
    g.strokeStyle = "rgba(240,220,120,0.55)";
    g.lineWidth = 2;
    g.setLineDash([8, 10]);
    g.beginPath();
    for (let r = 0; r < ROWS; r++)
      for (let c = 0; c < COLS; c++) {
        if (!this.road[r][c]) continue;
        const x = c * TILE, y = r * TILE;
        const left = c > 0 && this.road[r][c - 1], right = c < COLS - 1 && this.road[r][c + 1];
        const upR = r > 0 && this.road[r - 1][c], downR = r < ROWS - 1 && this.road[r + 1][c];
        if ((left || right) && !(upR || downR)) {
          g.moveTo(x, y + TILE / 2);
          g.lineTo(x + TILE, y + TILE / 2);
        } else if ((upR || downR) && !(left || right)) {
          g.moveTo(x + TILE / 2, y);
          g.lineTo(x + TILE / 2, y + TILE);
        }
      }
    g.stroke();
    g.setLineDash([]);

    // pickup & target
    const pulse = 0.5 + 0.5 * Math.sin(performance.now() / 200);
    if (this.pickup) {
      const { x, y } = this.pickup;
      g.fillStyle = `rgba(255,190,40,${0.25 + 0.25 * pulse})`;
      g.beginPath();
      g.arc(x, y, 16, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#c27a1a";
      g.fillRect(x - 8, y - 8, 16, 16);
      g.strokeStyle = "#fff3c4";
      g.lineWidth = 2;
      g.strokeRect(x - 8, y - 8, 16, 16);
      g.beginPath();
      g.moveTo(x, y - 8);
      g.lineTo(x, y + 8);
      g.stroke();
    }
    if (this.target) {
      const { x, y } = this.target;
      g.strokeStyle = `rgba(60,230,120,${0.6 + 0.4 * pulse})`;
      g.lineWidth = 3;
      g.beginPath();
      g.arc(x, y, 14, 0, Math.PI * 2);
      g.stroke();
      g.beginPath();
      g.arc(x, y, 7, 0, Math.PI * 2);
      g.stroke();
      g.fillStyle = "#3be678";
      g.beginPath();
      g.arc(x, y, 3, 0, Math.PI * 2);
      g.fill();
    }

    // police
    const blink = Math.floor(performance.now() / 150) % 2 === 0;
    for (const p of this.police) {
      g.save();
      g.translate(p.x, p.y);
      g.fillStyle = "#1d2a5c";
      g.fillRect(-11, -7, 22, 14);
      g.fillStyle = "#f2f2f2";
      g.fillRect(-4, -7, 8, 14);
      g.fillStyle = blink ? "#ff3030" : "#3060ff";
      g.fillRect(-3, -6, 3, 4);
      g.fillStyle = blink ? "#3060ff" : "#ff3030";
      g.fillRect(0, 2, 3, 4);
      g.restore();
    }

    // player car
    if (!(this.grace > 0 && Math.floor(this.grace * 10) % 2 === 0)) {
      g.save();
      g.translate(this.x, this.y);
      g.rotate(this.angle);
      g.fillStyle = "#e0402a";
      g.fillRect(-CAR_LEN / 2, -CAR_WID / 2, CAR_LEN, CAR_WID);
      g.fillStyle = "#9fd4ff";
      g.fillRect(2, -CAR_WID / 2 + 2, 5, CAR_WID - 4);
      g.fillStyle = "#ffef9a";
      g.fillRect(CAR_LEN / 2 - 2, -CAR_WID / 2 + 1, 2, 3);
      g.fillRect(CAR_LEN / 2 - 2, CAR_WID / 2 - 4, 2, 3);
      if (!this.pickup && this.target) {
        g.fillStyle = "#c27a1a";
        g.fillRect(-9, -4, 8, 8);
      }
      g.restore();
    }

    if (this.flash > 0) {
      g.fillStyle = `rgba(255,40,40,${this.flash * 0.5})`;
      g.fillRect(0, 0, W, H);
    }

    if (this.lastBonus) {
      g.textAlign = "center";
      g.fillStyle = "#ffe066";
      g.font = "bold 20px monospace";
      g.fillText(this.lastBonus.text, W / 2, 56);
    }
    if (!this.running) {
      g.fillStyle = "rgba(0,0,0,0.55)";
      g.fillRect(0, H / 2 - 70, W, 140);
      g.textAlign = "center";
      g.fillStyle = "#ffffff";
      g.font = "bold 34px monospace";
      g.fillText(this.over ? `ROUND OVER: ${this.score} POINTS` : "GRIDLOCK COURIER", W / 2, H / 2 - 22);
      g.font = "18px monospace";
      g.fillText("Press Enter or click Start to drive", W / 2, H / 2 + 22);
    }
    void this.started;
  }
}
