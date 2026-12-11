// Gridlock Courier game engine: simulation and drawing (3D WebGL, with a 2D fallback).
import { Renderer3D } from "./render3d";
import { Sound } from "./sound";
import { TILE, COLS, ROWS, WORLD_W, WORLD_H, VIEW_W, VIEW_H, CELL_BLOCK, CELL_ROAD, CELL_WATER, CELL_BRIDGE, CELL_BANK, isDrivableCell } from "./world";
import { Minimap } from "./minimap";
import { Car, Node, CAR_COLORS, DIRS, PARK_OFFSET, buildGraph, roadSeg, turnSeg, segAt } from "./cars";
// Everything is drawn with plain shapes and all sound is synthesised; no images, audio files or fonts are loaded.

export const W = VIEW_W; // the canvas
export const H = VIEW_H;
export { TILE, COLS, ROWS, WORLD_W, WORLD_H };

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
const STEER_RAMP = 7; // how fast the steering reaches full lock (per second)
const MAX_TURN_PER_FRAME = 0.12; // rad: even a very slow frame never swings the car round
const CAR_RADIUS = 9;
const POINT_RADIUS = 20;
const POLICE_CHASE_SPEED = 185;
const POLICE_RETURN_SPEED = 110;
const CATCH_DIST = 20;
const STEP = 1 / 120; // largest simulation sub-step
const POLICE_ACCEL = 420; // px/s^2
const POLICE_TURN = 9; // rad/s
const GRACE_SECONDS = 2.5;
const NUM_POLICE = 5;
// follow camera, in scene units (scene X = map x, scene Z = map y, scene Y = height)
const CAM_BACK = 105;
const CAM_HEIGHT = 92;
const CAM_AHEAD = 50;
const CAM_TURN = 4.0;
const CAM_MIN_DIST = 12;
// on foot
const WALK_SPEED = 55;
const RUN_SPEED = 105;
const WALK_ACCEL = 420;
const WALK_TURN = 3.4;
const PERSON_RADIUS = 3;
const ENTER_REACH = 36; // how close to a car the player must be to get in
const FOOT_CAM_BACK = 46, FOOT_CAM_HEIGHT = 32, FOOT_CAM_AHEAD = 22;
const FP_EYE_CAR = 10.5, FP_EYE_FOOT = 8.6;
// other cars
const NUM_PARKED = 16;
const NUM_TRAFFIC = 12;
const TRAFFIC_TURN_SPEED = 42;
const TRAFFIC_ACCEL = 110;
const TRAFFIC_BRAKE = 320;
// people, the wanted level, helicopters and stores
const NUM_PEOPLE = 18;
const MAX_WANTED = 5;
const ARREST_SPEED = 30; // "nearly stopped": slower than this (map units per second)
const ARREST_REACH_FOOT = 24;
const WANTED_DECAY_SECONDS = 40;
const HELI_SPEED = 260;
const HELI_ALT = 60;
const STORE_REACH = 34;
const WEAPONS = ["pistol", "smg", "shotgun"];

export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight" | "Shift" | "e" | "c";
const KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Shift", "e", "c"];
/** Maps a key name (as given to press() or from a KeyboardEvent) to a game key, or null. */
export function toKey(k: unknown): Key | null {
  if (typeof k !== "string") return null;
  if (k === "e" || k === "E") return "e";
  if (k === "c" || k === "C") return "c";
  return (KEYS as string[]).includes(k) ? (k as Key) : null;
}

export interface Pt { x: number; y: number }

export interface GameState {
  x: number; y: number; speed: number; score: number; timeLeft: number; lives: number;
  deliveries: number; over: boolean; collisions: number;
  pickup: Pt | null; target: Pt | null; police: Pt[];
  camera: { x: number; y: number; z: number };
  chasing: boolean;
  heading: number;
  sound: { engine: boolean; siren: boolean };
  world: { width: number; height: number };
  onFoot: boolean;
  carId: number | null;
  cars: { id: number; x: number; y: number; occupied: boolean }[];
  carrying: boolean;
  cameraMode: "chase" | "first";
  cameraDistance: number;
  people: Pt[];
  wanted: number;
  arrests: number;
  helicopters: Pt[];
  stores: { kind: string; x: number; y: number }[];
  weapon: string | null;
}

/** Someone walking round the sidewalk of a city block. */
export interface Person { block: number; t: number; dir: number; spd: number; x: number; y: number; angle: number; phase: number; shirt: number; pause: number }
/** A police helicopter. */
export interface Heli { x: number; y: number; alt: number; vx: number; vy: number; angle: number; rotor: number; orbit: number }
export interface Store { kind: string; x: number; y: number; angle: number }

/** A carjacked driver running away from their car. */
export interface Runner { x: number; y: number; angle: number; until: number; phase: number }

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

interface Police { x: number; y: number; homeX: number; homeY: number; angle: number; spd: number; field: Int16Array | null }

const BUILDING_COLORS = [
  ["#5b6378", "#6c758c"], ["#7a5c4f", "#8d6d5f"], ["#4f6a73", "#5f7d87"], ["#6b5b7a", "#7d6c8e"],
  ["#5c6e52", "#6d8162"], ["#806a45", "#947c55"], ["#4a5568", "#5a667c"], ["#735050", "#866060"],
];

export class Game {
  readonly seed: number;
  // grid: CELL_* kinds from world.ts (road, bridge, water, bank, block)
  grid: Uint8Array = new Uint8Array(COLS * ROWS);
  roadCols: number[] = [];
  roadRows: number[] = [];
  buildings: Building[] = [];
  parks: { x: number; y: number; w: number; h: number; trees: Pt[] }[] = [];
  riverTrees: Pt[] = [];
  startPos: Pt = { x: 0, y: 0 };
  policeHomes: Pt[] = [];
  blocks: { x: number; y: number; w: number; h: number }[] = [];
  stores: Store[] = [];
  stations: Pt[] = [];
  people: Person[] = [];
  helis: Heli[] = [];
  wanted = 0;
  arrests = 0;
  weapon: string | null = null;
  private crimeAt = 0; // when the wanted level last went up
  private lifeRng: () => number = Math.random;

  // round state
  x = 0; y = 0; angle = 0; speed = 0;
  score = 0; lives = START_LIVES; deliveries = 0; collisions = 0;
  elapsed = 0; over = false; started = false;
  pickup: Pt | null = null; target: Pt | null = null; pickupTime = 0;
  police: Police[] = [];
  chasing = false;
  graceUntil = 0; // after a catch, police hold off for a moment
  private touchingWall = false;
  private carRad = CAR_RADIUS; // collision radius; smaller only right after a teleport into a tight spot
  private steer = 0; // -1..1, eases toward the held arrow keys
  private turnBudget = MAX_TURN_PER_FRAME;
  private spawnRng: () => number = Math.random;
  private keyCount: Record<Key, number> = { ArrowUp: 0, ArrowDown: 0, ArrowLeft: 0, ArrowRight: 0, Shift: 0, e: 0, c: 0 };
  // on foot and other cars
  onFoot = false;
  carId: number | null = 0;
  cars: Car[] = [];
  runners: Runner[] = [];
  walkPhase = 0; // animates the walker's legs
  cameraMode: "chase" | "first" = "chase";
  fpBlend = 0; // 0 = chase view, 1 = first-person view (eases between)
  footBlend = 0; // 0 = chase camera set up for a car, 1 = for a walker
  camLook: [number, number, number] = [0, 0, 0];
  roadNodes: Node[] = [];
  private parkedSpots: { x: number; y: number; angle: number }[] = [];
  private tileBld: number[][] = [];
  private trafficRng: () => number = Math.random;
  private fieldTimer = 0;
  private playerField: Int16Array | null = null;
  private flash: { text: string; until: number; color: string } | null = null;
  private lastTick = 0;
  private timer: ReturnType<typeof setInterval> | null = null;
  private raf = 0;
  private ctx: CanvasRenderingContext2D | null = null;
  private cityLayer: HTMLCanvasElement | null = null;
  private renderer: Renderer3D | null = null;
  private mini: Minimap | null = null;
  /** Shows the live minimap on this 2D canvas (redrawn with every frame). */
  attachMinimap(cv: HTMLCanvasElement | null) {
    this.mini = cv ? new Minimap(cv) : null;
    this.drawMinimap();
  }
  private drawMinimap() { if (this.mini) this.mini.draw(this, performance.now() / 1000); }
  camYaw = 0;
  camDist = CAM_BACK;
  // 3D height of each building (same order as `buildings`), and the tallest building over each tile
  buildingHeights: number[] = [];
  private tileTop: Float32Array = new Float32Array(COLS * ROWS);
  camera = { x: 0, y: 0, z: 0 };
  onRoundEnd: ((score: number) => void) | null = null;
  readonly sound = new Sound();
  /** Starts the audio (browsers only allow it after a key press, a click, or start()). */
  unlockSound() { this.sound.unlock(); this.updateSound(); }
  private updateSound() {
    const live = this.started && !this.over;
    this.sound.update(live && !this.onFoot ? this.speed : 0, live && this.chasing);
  }

  constructor(seed: number) {
    this.seed = seed >>> 0;
    this.buildCity();
    this.buildHeights();
    this.buildCarLayout();
    this.buildStores();
    this.resetRound();
    this.started = false;
    this.updateCamera(0, true);
  }

  // ---------- city generation ----------
  private buildCity() {
    const rng = mulberry32(hashSeed(this.seed, 1));
    const ri = (a: number, b: number) => a + Math.floor(rng() * (b - a + 1));
    // Road lines are 2 tiles wide with blocks of 3..6 tiles between them; one wider gap in the middle
    // of the city holds a river.
    const pickLines = (count: number) => {
      for (;;) {
        const lines: number[] = [];
        let gap: [number, number] | null = null;
        let p = ri(1, 3);
        while (p + 2 <= count - 1) {
          lines.push(p);
          let g = ri(3, 6);
          if (!gap && p + 2 > count * 0.3 && p + 2 < count * 0.62) { g = ri(7, 8); gap = [p + 2, g]; }
          p += 2 + g;
        }
        if (gap && lines.length >= 4 && count - (lines[lines.length - 1] + 2) <= 5 && gap[0] + gap[1] <= lines[lines.length - 1]) {
          return { lines, gap };
        }
      }
    };
    const cols = pickLines(COLS);
    const rows = pickLines(ROWS);
    this.roadCols = cols.lines;
    this.roadRows = rows.lines;
    const isRoadRow = (r: number) => this.roadRows.some((rr) => r === rr || r === rr + 1);
    const isRoadCol = (c: number) => this.roadCols.some((cc) => c === cc || c === cc + 1);

    // Rivers: 3 tiles wide, meandering inside their gap, held straight where a road crosses on a bridge
    // (and one tile either side of it).
    const water = new Uint8Array(COLS * ROWS);
    const RW = 3;
    const meander = (len: number, gapLen: number, isCross: (i: number) => boolean) => {
      const maxO = gapLen - RW - 1;
      const offs: number[] = [];
      let o = ri(1, maxO);
      for (let i = 0; i < len; i++) {
        const locked = isCross(i) || isCross(i - 1) || isCross(i + 1);
        if (!locked && rng() < 0.3) o = Math.max(1, Math.min(maxO, o + (rng() < 0.5 ? -1 : 1)));
        offs.push(o);
      }
      return offs;
    };
    const vOff = meander(ROWS, cols.gap[1], isRoadRow);
    for (let r = 0; r < ROWS; r++) {
      for (let k = 0; k < RW; k++) water[r * COLS + cols.gap[0] + vOff[r] + k] = 1;
      // keep the bends joined up (a step of one tile leaves a diagonal gap otherwise)
      if (r > 0 && vOff[r] !== vOff[r - 1]) {
        const lo = Math.min(vOff[r], vOff[r - 1]), hi = Math.max(vOff[r], vOff[r - 1]);
        for (let c = lo; c < hi + RW; c++) water[r * COLS + cols.gap[0] + c] = 1;
      }
    }
    const hOff = meander(COLS, rows.gap[1], isRoadCol);
    for (let c = 0; c < COLS; c++) {
      for (let k = 0; k < RW; k++) water[(rows.gap[0] + hOff[c] + k) * COLS + c] = 1;
      if (c > 0 && hOff[c] !== hOff[c - 1]) {
        const lo = Math.min(hOff[c], hOff[c - 1]), hi = Math.max(hOff[c], hOff[c - 1]);
        for (let r = lo; r < hi + RW; r++) water[(rows.gap[0] + r) * COLS + c] = 1;
      }
    }

    this.grid.fill(CELL_BLOCK);
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
      const i = r * COLS + c;
      const road = isRoadRow(r) || isRoadCol(c);
      this.grid[i] = road ? (water[i] ? CELL_BRIDGE : CELL_ROAD) : water[i] ? CELL_WATER : CELL_BLOCK;
    }

    // Close a few road segments with buildings for variety, keeping the network connected (never a bridge).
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
    const closeCount = ri(6, 10);
    for (let k = 0, tries = 0; k < closeCount && tries < 120; tries++) {
      const s = segs[Math.floor(rng() * segs.length)];
      if (s.cells.length === 0 || s.cells.some((i) => this.grid[i] !== CELL_ROAD)) continue;
      for (const i of s.cells) this.grid[i] = CELL_BLOCK;
      if (this.connected()) k++;
      else for (const i of s.cells) this.grid[i] = CELL_ROAD;
    }

    // Riverside promenades: block tiles next to the water.
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
      if (this.grid[r * COLS + c] !== CELL_BLOCK) continue;
      let wet = false;
      for (let dr = -1; dr <= 1 && !wet; dr++) for (let dc = -1; dc <= 1; dc++) {
        const rr = r + dr, cc = c + dc;
        if (rr >= 0 && cc >= 0 && rr < ROWS && cc < COLS && this.grid[rr * COLS + cc] === CELL_WATER) { wet = true; break; }
      }
      if (wet) this.grid[r * COLS + c] = CELL_BANK;
    }
    this.riverTrees = [];
    for (let i = 0; i < this.grid.length; i++) {
      if (this.grid[i] === CELL_BANK && rng() < 0.35) {
        this.riverTrees.push({ x: (i % COLS) * TILE + 8 + rng() * 16, y: ((i / COLS) | 0) * TILE + 8 + rng() * 16 });
      }
    }

    // Buildings: fill each maximal blocked rectangle area tile region with lots.
    const used = new Uint8Array(COLS * ROWS);
    const free = (i: number) => this.grid[i] === CELL_BLOCK && !used[i];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const i = r * COLS + c;
        if (!free(i)) continue;
        let w = 0;
        while (c + w < COLS && free(r * COLS + c + w)) w++;
        let h = 0;
        outer: while (r + h < ROWS) {
          for (let k = 0; k < w; k++) if (!free((r + h) * COLS + c + k)) break outer;
          h++;
        }
        for (let rr = r; rr < r + h; rr++) for (let cc = c; cc < c + w; cc++) used[rr * COLS + cc] = 1;
        this.fillBlock(c * TILE, r * TILE, w * TILE, h * TILE, rng);
      }
    }

    // Start: an intersection near the west side, facing right along a road that runs on for a while.
    const inter: Pt[] = [];
    for (const r of this.roadRows) for (const c of this.roadCols) inter.push({ x: (c + 1) * TILE, y: (r + 1) * TILE });
    const openRight = (c: number, r: number) => {
      for (let k = 0; k < 12; k++) if (!isDrivableCell(this.grid[r * COLS + c + k]) || !isDrivableCell(this.grid[(r + 1) * COLS + c + k])) return false;
      return true;
    };
    const midRows = this.roadRows.slice(1, -1);
    const cands: Pt[] = [];
    for (const r of midRows) for (const c of this.roadCols.slice(0, 2)) if (openRight(c, r)) cands.push({ x: (c + 1) * TILE, y: (r + 1) * TILE });
    if (!cands.length) for (const r of this.roadRows) for (const c of this.roadCols) if (c + 12 < COLS && openRight(c, r)) cands.push({ x: (c + 1) * TILE, y: (r + 1) * TILE });
    if (!cands.length) cands.push(inter[Math.floor(inter.length / 2)]);
    this.startPos = cands[Math.floor(rng() * cands.length)];

    // Police homes: intersections spread over the city, far from the start and never on its roads.
    const offRow = inter.filter((p) => p.y !== this.startPos.y && p.x !== this.startPos.x);
    const far = offRow.filter((p) => Math.hypot(p.x - this.startPos.x, p.y - this.startPos.y) > 380);
    const pool = far.length >= NUM_POLICE ? far : offRow;
    for (let i = pool.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [pool[i], pool[j]] = [pool[j], pool[i]]; }
    const homes: Pt[] = [];
    for (const minGap of [520, 360, 0]) {
      for (const p of pool) {
        if (homes.length >= NUM_POLICE) break;
        if (homes.includes(p)) continue;
        if (homes.every((h) => Math.hypot(h.x - p.x, h.y - p.y) >= minGap)) homes.push(p);
      }
    }
    this.policeHomes = homes;
  }

  // Heights come from their own seeded generator, so the map itself is the same as before.
  private buildHeights() {
    const rnd = mulberry32(hashSeed(this.seed, 3));
    this.tileTop.fill(0);
    this.buildingHeights = this.buildings.map((b) => {
      const size = Math.min(b.w, b.h);
      const h = Math.round(22 + rnd() * 50 + Math.min(40, size * 0.4) + (rnd() < 0.15 ? 45 : 0));
      const top = h + (b.kind === 1 ? 14 : 16);
      const c0 = Math.floor(b.x / TILE), c1 = Math.floor((b.x + b.w - 0.01) / TILE);
      const r0 = Math.floor(b.y / TILE), r1 = Math.floor((b.y + b.h - 0.01) / TILE);
      for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) {
        if (c >= 0 && r >= 0 && c < COLS && r < ROWS) this.tileTop[r * COLS + c] = Math.max(this.tileTop[r * COLS + c], top);
      }
      return h;
    });
  }

  // Road graph for traffic, places for parked cars, and which buildings stand on each tile (for walking).
  // Uses its own seeded generator, so the city itself is unchanged.
  private buildCarLayout() {
    this.tileBld = Array.from({ length: COLS * ROWS }, () => [] as number[]);
    this.buildings.forEach((b, i) => {
      const c0 = Math.floor(b.x / TILE), c1 = Math.floor((b.x + b.w) / TILE);
      const r0 = Math.floor(b.y / TILE), r1 = Math.floor((b.y + b.h) / TILE);
      for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) if (c >= 0 && r >= 0 && c < COLS && r < ROWS) this.tileBld[r * COLS + c].push(i);
    });
    const cellAt = (c: number, r: number) => (c >= 0 && r >= 0 && c < COLS && r < ROWS ? this.grid[r * COLS + c] : -1);
    this.roadNodes = buildGraph(this.roadCols, this.roadRows, (c, r) => isDrivableCell(cellAt(c, r)));
    const rng = mulberry32(hashSeed(this.seed, 5));
    // parked cars: next to the curb on plain road (never a bridge), away from the start and the police
    const cands: { x: number; y: number; angle: number }[] = [];
    for (const n of this.roadNodes) {
      for (const di of [0, 1]) {
        const j = n.nb[di];
        if (j < 0) continue;
        const m = this.roadNodes[j];
        const d = DIRS[di];
        const a = di === 0 ? n.x : n.y, b = di === 0 ? m.x : m.y;
        for (let t = a + TILE + 26; t <= b - TILE - 26; t += 30) {
          for (const side of [1, -1]) {
            // right-hand side of the road for the direction the car faces
            const x = di === 0 ? t : n.x - side * PARK_OFFSET;
            const y = di === 0 ? n.y + side * PARK_OFFSET : t;
            const angle = di === 0 ? (side === 1 ? 0 : Math.PI) : side === 1 ? Math.PI / 2 : -Math.PI / 2;
            let ok = true;
            for (let k = -14; k <= 14 && ok; k += 7) {
              const px = x + d[0] * k, py = y + d[1] * k;
              ok = this.grid[((py / TILE) | 0) * COLS + ((px / TILE) | 0)] === CELL_ROAD;
            }
            if (ok) cands.push({ x, y, angle });
          }
        }
      }
    }
    for (let i = cands.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [cands[i], cands[j]] = [cands[j], cands[i]]; }
    const spots: { x: number; y: number; angle: number }[] = [];
    for (const p of cands) {
      if (spots.length >= NUM_PARKED) break;
      if (Math.hypot(p.x - this.startPos.x, p.y - this.startPos.y) < 160) continue;
      if (this.policeHomes.some((h) => Math.hypot(h.x - p.x, h.y - p.y) < 60)) continue;
      if (spots.some((q) => Math.hypot(q.x - p.x, q.y - p.y) < 150)) continue;
      spots.push(p);
    }
    this.parkedSpots = spots;
  }

  private newCar(id: number, x: number, y: number, angle: number, color: number, driver: boolean): Car {
    return { id, x, y, angle, speed: 0, color, driver, stolen: false, seg: null, s: 0, node: -1, dir: 0, next: 0, cruise: 0, wait: 0, ignoreUntil: 0 };
  }

  private resetCars() {
    const rng = mulberry32(hashSeed(this.seed, 6));
    this.trafficRng = mulberry32(hashSeed(this.seed, 7));
    this.cars = [this.newCar(0, this.startPos.x, this.startPos.y, 0, 0, false)];
    for (const p of this.parkedSpots) this.cars.push(this.newCar(this.cars.length, p.x, p.y, p.angle, 1 + Math.floor(rng() * (CAR_COLORS.length - 1)), false));
    // traffic: start on road segments away from the start, spread out
    const edges: [number, number][] = [];
    this.roadNodes.forEach((n, i) => n.nb.forEach((j, di) => { if (j >= 0) edges.push([i, di]); }));
    for (let i = edges.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [edges[i], edges[j]] = [edges[j], edges[i]]; }
    let made = 0;
    for (const [i, di] of edges) {
      if (made >= NUM_TRAFFIC) break;
      const seg = roadSeg(this.roadNodes[i], this.roadNodes[this.roadNodes[i].nb[di]], di);
      const s = seg.len * (0.2 + rng() * 0.5);
      const at = segAt(seg, s);
      if (Math.hypot(at.x - this.startPos.x, at.y - this.startPos.y) < 220) continue;
      if (this.cars.some((k) => Math.hypot(k.x - at.x, k.y - at.y) < 90)) continue;
      const car = this.newCar(this.cars.length, at.x, at.y, at.angle, 1 + Math.floor(rng() * (CAR_COLORS.length - 1)), true);
      car.seg = seg; car.s = s; car.node = this.roadNodes[i].nb[di]; car.dir = di;
      car.next = this.chooseDir(this.roadNodes[car.node], di);
      car.cruise = 78 + rng() * 30;
      car.speed = car.cruise;
      this.cars.push(car);
      made++;
    }
  }

  private chooseDir(n: Node, di: number): number {
    const back = (di + 2) % 4;
    const opts: number[] = [];
    for (let d = 0; d < 4; d++) if (d !== back && n.nb[d] >= 0) opts.push(d, ...(d === di ? [d] : []));
    if (!opts.length) return back;
    return opts[Math.floor(this.trafficRng() * opts.length)];
  }

  // How far back the camera can sit before a building would come between it and the car.
  private clearCamDistance(yaw: number, back = CAM_BACK, height = CAM_HEIGHT): number {
    const cx = -Math.cos(yaw), cz = -Math.sin(yaw);
    const n = 28;
    let ok = back;
    for (let i = 1; i <= n; i++) {
      const d = (back * i) / n;
      const px = this.x + cx * d, pz = this.y + cz * d;
      const c = Math.floor(px / TILE), r = Math.floor(pz / TILE);
      if (c < 0 || r < 0 || c >= COLS || r >= ROWS) continue;
      // a camera at distance D sees the sight line pass point d at height 10 + (height - 10) * d / D
      const need = this.tileTop[r * COLS + c] + 4 - 10;
      if (need > 0) {
        const D = need >= height - 10 ? d - TILE / 2 : ((height - 10) * d) / need;
        ok = Math.min(ok, D);
      }
    }
    return Math.max(Math.min(CAM_MIN_DIST, back), ok);
  }

  private fillBlock(x: number, y: number, w: number, h: number, rng: () => number) {
    this.blocks.push({ x, y, w, h });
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
    let start = -1;
    for (let i = 0; i < this.grid.length; i++) if (isDrivableCell(this.grid[i])) { start = i; break; }
    if (start < 0) return false;
    const seen = new Uint8Array(COLS * ROWS);
    const q = [start];
    seen[start] = 1;
    let n = 1;
    while (q.length) {
      const i = q.pop()!;
      const c = i % COLS, r = (i / COLS) | 0;
      const nb = [c > 0 ? i - 1 : -1, c < COLS - 1 ? i + 1 : -1, r > 0 ? i - COLS : -1, r < ROWS - 1 ? i + COLS : -1];
      for (const j of nb) if (j >= 0 && isDrivableCell(this.grid[j]) && !seen[j]) { seen[j] = 1; n++; q.push(j); }
    }
    let total = 0;
    for (let i = 0; i < this.grid.length; i++) if (isDrivableCell(this.grid[i])) total++;
    return n === total;
  }

  /** Can a car be at this map point (a road or a bridge)? */
  isRoad(px: number, py: number) {
    if (!(px >= 0 && py >= 0 && px < WORLD_W && py < WORLD_H)) return false;
    return isDrivableCell(this.grid[((py / TILE) | 0) * COLS + ((px / TILE) | 0)]);
  }

  /** What is at this map point: "road", "bridge", "water" or "block" (anything else). */
  terrain(px: number, py: number): "road" | "bridge" | "water" | "block" {
    px = Number(px); py = Number(py);
    if (!(px >= 0 && py >= 0 && px < WORLD_W && py < WORLD_H)) return "block";
    const v = this.grid[((py / TILE) | 0) * COLS + ((px / TILE) | 0)];
    return v === CELL_ROAD ? "road" : v === CELL_BRIDGE ? "bridge" : v === CELL_WATER ? "water" : "block";
  }

  // Distance from a point to the nearest thing the car cannot be on (buildings, water, the city's edge).
  private clearance(px: number, py: number, reach: number): number {
    let best = Math.min(px, py, WORLD_W - px, WORLD_H - py, reach);
    const c0 = Math.floor((px - reach) / TILE), c1 = Math.floor((px + reach) / TILE);
    const r0 = Math.floor((py - reach) / TILE), r1 = Math.floor((py + reach) / TILE);
    for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) {
      if (c < 0 || r < 0 || c >= COLS || r >= ROWS || isDrivableCell(this.grid[r * COLS + c])) continue;
      const nx = Math.max(c * TILE, Math.min(px, (c + 1) * TILE));
      const ny = Math.max(r * TILE, Math.min(py, (r + 1) * TILE));
      best = Math.min(best, Math.hypot(px - nx, py - ny));
    }
    return Math.max(0, best);
  }

  // circle vs blocked tiles and city edge
  private blocked(px: number, py: number, rad: number) {
    if (px - rad < 0 || py - rad < 0 || px + rad > WORLD_W || py + rad > WORLD_H) return true;
    const c0 = Math.floor((px - rad) / TILE), c1 = Math.floor((px + rad) / TILE);
    const r0 = Math.floor((py - rad) / TILE), r1 = Math.floor((py + rad) / TILE);
    for (let r = r0; r <= r1; r++) {
      for (let c = c0; c <= c1; c++) {
        if (c < 0 || r < 0 || c >= COLS || r >= ROWS) continue;
        if (isDrivableCell(this.grid[r * COLS + c])) continue;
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
    this.touchingWall = false; this.carRad = CAR_RADIUS; this.steer = 0; this.flash = null; this.fieldTimer = 0; this.playerField = null;
    this.spawnRng = mulberry32(hashSeed(this.seed, 2));
    this.police = this.policeHomes.map((p) => ({ x: p.x, y: p.y, homeX: p.x, homeY: p.y, angle: 0, spd: 0, field: null }));
    for (const p of this.police) p.field = this.distanceField(p.homeX, p.homeY);
    this.target = null;
    this.pickup = this.spawnPoint();
    this.pickupTime = 0;
    this.onFoot = false;
    this.carId = 0;
    this.runners = [];
    this.walkPhase = 0;
    this.resetCars();
    this.wanted = 0; this.arrests = 0; this.weapon = null; this.crimeAt = 0;
    this.helis = [];
    this.resetPeople();
  }

  private spawnPoint(): Pt {
    const cells: number[] = [];
    for (let i = 0; i < this.grid.length; i++) if (this.grid[i] === CELL_ROAD) cells.push(i);
    // far enough to be a trip, near enough to reach in a big city
    for (let tries = 0; tries < 300; tries++) {
      const i = cells[Math.floor(this.spawnRng() * cells.length)];
      const p = { x: (i % COLS) * TILE + TILE / 2, y: ((i / COLS) | 0) * TILE + TILE / 2 };
      const d = Math.hypot(p.x - this.x, p.y - this.y);
      if (d >= 260 && d <= 950) return p;
    }
    const i = cells[Math.floor(this.spawnRng() * cells.length)];
    return { x: (i % COLS) * TILE + TILE / 2, y: ((i / COLS) | 0) * TILE + TILE / 2 };
  }

  start() {
    this.resetRound();
    this.sound.unlock();
    for (const k of KEYS) this.keyCount[k] = 0;
    this.lastTick = performance.now();
    this.updateCamera(0, true);
    this.say("GO!", "#9fe0a8", 1);
    this.updateSound();
  }

  finish() {
    if (!this.started || this.over) return;
    this.endRound("TIME UP");
  }

  catchPlayer() {
    if (!this.started || this.over) return;
    this.lives = Math.max(0, this.lives - 1);
    for (const p of this.police) { p.x = p.homeX; p.y = p.homeY; p.spd = 0; }
    this.chasing = false;
    this.graceUntil = this.elapsed + GRACE_SECONDS;
    if (this.lives <= 0) this.endRound("BUSTED");
    else this.say("CAUGHT! -1 life", "#ff7b7b", 1.5);
    this.updateSound();
  }

  private endRound(reason: string) {
    this.over = true;
    this.speed = 0;
    this.chasing = false;
    this.updateSound();
    for (const k of KEYS) this.keyCount[k] = 0;
    this.say(reason, "#f5b942", 9999);
    this.draw();
    if (this.onRoundEnd) this.onRoundEnd(this.score);
  }

  private say(text: string, color: string, secs: number) {
    this.flash = { text, color, until: this.elapsed + secs };
  }

  keyDown(k: Key) {
    this.keyCount[k]++;
    if (this.keyCount[k] !== 1) return;
    // E and C act once, when the key goes down
    if (k === "e") this.useCar();
    else if (k === "c") this.toggleCamera();
  }
  keyUp(k: Key) { this.keyCount[k] = Math.max(0, this.keyCount[k] - 1); }
  setKey(k: Key, down: boolean) {
    // used by the real keyboard: one virtual "hold" slot per key
    if (down && !this.kbd[k]) { this.kbd[k] = true; this.keyDown(k); }
    else if (!down && this.kbd[k]) { this.kbd[k] = false; this.keyUp(k); }
  }
  releaseKeyboard() { for (const k of KEYS) this.setKey(k, false); }
  private kbd: Record<Key, boolean> = { ArrowUp: false, ArrowDown: false, ArrowLeft: false, ArrowRight: false, Shift: false, e: false, c: false };
  private held(k: Key) { return this.keyCount[k] > 0; }

  /** Holds one key, or several together (an array), for `ms` milliseconds. */
  press(key: string | string[], ms: number): Promise<void> {
    const list = Array.isArray(key) ? key : [key];
    const keys: Key[] = [];
    for (const k of list) {
      const g = toKey(k);
      if (!g) return Promise.reject(new Error(`unknown key ${String(k)}`));
      if (!keys.includes(g)) keys.push(g);
    }
    const dur = Math.max(0, Number(ms) || 0);
    for (const k of keys) this.keyDown(k);
    return new Promise((resolve) => {
      setTimeout(() => {
        for (const k of keys) this.keyUp(k);
        resolve();
      }, dur);
    });
  }

  /** Switches between the chase camera and the first-person view. */
  toggleCamera() {
    this.cameraMode = this.cameraMode === "chase" ? "first" : "chase";
  }

  get playerCar(): Car | null {
    return this.carId === null ? null : this.cars.find((k) => k.id === this.carId) || null;
  }

  /** E: get out of the car, or into the nearest car within reach. */
  useCar() {
    if (!this.started || this.over) return;
    if (this.onFoot) {
      if (this.storeInReach()) this.robStore();
      else this.enterCar();
    } else this.exitCar();
  }

  private exitCar() {
    const car = this.playerCar;
    if (!car) return;
    car.x = this.x; car.y = this.y; car.angle = this.angle; car.speed = 0;
    const fx = Math.cos(this.angle), fy = Math.sin(this.angle);
    const rx = -fy, ry = fx; // the car's right-hand side (map y points down)
    // the driver's door is on the left; try there first, then the other side, then behind and in front
    const tries: [number, number][] = [[-rx * 16, -ry * 16], [rx * 16, ry * 16], [-fx * 22, -fy * 22], [fx * 22, fy * 22],
      [-rx * 24, -ry * 24], [rx * 24, ry * 24], [-rx * 12 - fx * 14, -ry * 12 - fy * 14], [-rx * 10, -ry * 10], [rx * 10, ry * 10]];
    let px = this.x, py = this.y;
    for (const [dx, dy] of tries) {
      if (!this.walkBlocked(this.x + dx, this.y + dy)) { px = this.x + dx; py = this.y + dy; break; }
    }
    this.onFoot = true;
    this.carId = null;
    this.x = px; this.y = py;
    this.speed = 0; this.steer = 0;
    this.touchingWall = false;
    this.chasing = false;
    this.updateSound();
  }

  /** The nearest car the player could get into from where they stand, or null. */
  carInReach(): Car | null {
    let best: Car | null = null, bestD = ENTER_REACH;
    for (const k of this.cars) {
      const d = Math.hypot(k.x - this.x, k.y - this.y);
      if (d < bestD) { best = k; bestD = d; }
    }
    return best;
  }

  private enterCar() {
    const car = this.carInReach();
    if (!car) return;
    if (car.driver) {
      // carjacking: the driver jumps out and runs off
      const away = Math.atan2(car.y - this.y, car.x - this.x);
      const rx = -Math.sin(car.angle), ry = Math.cos(car.angle);
      const side = (car.x - this.x) * rx + (car.y - this.y) * ry > 0 ? 1 : -1;
      this.runners.push({ x: car.x + rx * 12 * side, y: car.y + ry * 12 * side, angle: away, until: this.elapsed + 5, phase: 0 });
      car.driver = false;
      car.seg = null;
    }
    car.speed = 0;
    if (car.id !== 0 && !car.stolen) {
      car.stolen = true;
      this.raiseWanted(1);
      this.say("Car stolen!", "#ff9f6b", 1.2);
    }
    this.carId = car.id;
    this.onFoot = false;
    this.x = car.x; this.y = car.y; this.angle = car.angle;
    this.speed = 0; this.steer = 0;
    this.touchingWall = false;
    this.carRad = Math.min(CAR_RADIUS, Math.max(0, this.clearance(this.x, this.y, CAR_RADIUS) - 0.01));
    this.updateSound();
  }

  /** Can a walker not stand here (a building, water, or outside the city)? */
  walkBlocked(px: number, py: number, rad = PERSON_RADIUS): boolean {
    if (px - rad < 0 || py - rad < 0 || px + rad > WORLD_W || py + rad > WORLD_H) return true;
    const c0 = Math.floor((px - rad) / TILE), c1 = Math.floor((px + rad) / TILE);
    const r0 = Math.floor((py - rad) / TILE), r1 = Math.floor((py + rad) / TILE);
    for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) {
      if (c < 0 || r < 0 || c >= COLS || r >= ROWS) continue;
      const i = r * COLS + c;
      if (this.grid[i] === CELL_WATER) {
        const nx = Math.max(c * TILE, Math.min(px, (c + 1) * TILE)), ny = Math.max(r * TILE, Math.min(py, (r + 1) * TILE));
        if ((px - nx) ** 2 + (py - ny) ** 2 < rad * rad) return true;
      }
      for (const bi of this.tileBld[i]) {
        const b = this.buildings[bi];
        const nx = Math.max(b.x, Math.min(px, b.x + b.w)), ny = Math.max(b.y, Math.min(py, b.y + b.h));
        if ((px - nx) ** 2 + (py - ny) ** 2 < rad * rad) return true;
      }
    }
    return false;
  }

  /** Picks up the current package, exactly as reaching the pickup point does. */
  debugPickup() {
    if (!this.started || this.over || !this.pickup) return;
    this.pickUp();
  }

  private pickUp() {
    this.pickup = null;
    this.pickupTime = this.elapsed;
    this.target = this.spawnPoint();
    this.say("Package picked up", "#ffd36b", 1);
  }

  /** Moves the player to a map point, facing `heading`, at a standstill. */
  debugTeleport(x: number, y: number, heading: number) {
    x = Number(x); y = Number(y); heading = Number(heading) || 0;
    if (!Number.isFinite(x) || !Number.isFinite(y)) return;
    this.x = Math.max(0, Math.min(WORLD_W, x));
    this.y = Math.max(0, Math.min(WORLD_H, y));
    this.angle = Math.atan2(Math.sin(heading), Math.cos(heading));
    this.speed = 0;
    this.steer = 0;
    this.touchingWall = false;
    this.carRad = Math.min(CAR_RADIUS, Math.max(0, this.clearance(this.x, this.y, CAR_RADIUS) - 0.01));
    this.syncPlayerCar();
    this.updateCamera(0, true);
    this.updateSound();
    this.draw();
  }

  /** One marker per thing shown on the minimap, in map units. */
  minimap(): { kind: string; x: number; y: number }[] {
    const out: { kind: string; x: number; y: number }[] = [];
    if (this.pickup) out.push({ kind: "pickup", x: this.pickup.x, y: this.pickup.y });
    if (this.target) out.push({ kind: "target", x: this.target.x, y: this.target.y });
    for (const p of this.police) out.push({ kind: "police", x: p.x, y: p.y });
    for (const k of this.cars) if (k.id !== this.carId) out.push({ kind: "car", x: k.x, y: k.y });
    for (const s of this.stores) out.push({ kind: "store", x: s.x, y: s.y });
    for (const s of this.stations) out.push({ kind: "station", x: s.x, y: s.y });
    for (const p of this.people) out.push({ kind: "person", x: p.x, y: p.y });
    for (const h of this.helis) out.push({ kind: "helicopter", x: h.x, y: h.y });
    out.push({ kind: "player", x: this.x, y: this.y });
    return out;
  }

  state(): GameState {
    return {
      world: { width: WORLD_W, height: WORLD_H },
      x: this.x, y: this.y, speed: this.speed, score: this.score,
      timeLeft: Math.max(0, ROUND_SECONDS - this.elapsed), lives: this.lives,
      deliveries: this.deliveries, over: this.over, collisions: this.collisions,
      pickup: this.pickup ? { ...this.pickup } : null,
      target: this.target ? { ...this.target } : null,
      police: this.police.map((p) => ({ x: p.x, y: p.y })),
      camera: { x: this.camera.x, y: this.camera.y, z: this.camera.z },
      chasing: this.chasing && this.started && !this.over,
      heading: Math.atan2(Math.sin(this.angle), Math.cos(this.angle)),
      sound: { engine: this.sound.engine, siren: this.sound.siren },
      onFoot: this.onFoot,
      carId: this.carId,
      cars: this.cars.map((k) => ({ id: k.id, x: k.x, y: k.y, occupied: k.id === this.carId || k.driver })),
      carrying: this.target !== null,
      cameraMode: this.cameraMode,
      cameraDistance: Math.hypot(this.camera.x - this.x, this.camera.z - this.y),
      people: this.people.map((p) => ({ x: p.x, y: p.y })),
      wanted: this.wanted,
      arrests: this.arrests,
      helicopters: this.helis.map((h) => ({ x: h.x, y: h.y })),
      stores: this.stores.map((s) => ({ kind: s.kind, x: s.x, y: s.y })),
      weapon: this.weapon,
    };
  }

  // Chase view: the camera sits behind and above the car (closer and lower for a walker), turning smoothly
  // to follow its heading. First-person view: from the driver's seat (or the walker's eyes). Switching
  // between the two, or between car and foot, eases over a fraction of a second.
  updateCamera(dt: number, snap = false) {
    const k = (rate: number) => (snap ? 1 : Math.min(1, dt * rate));
    this.fpBlend += ((this.cameraMode === "first" ? 1 : 0) - this.fpBlend) * k(9);
    this.footBlend += ((this.onFoot ? 1 : 0) - this.footBlend) * k(5);
    if (Math.abs(this.fpBlend - Math.round(this.fpBlend)) < 1e-4) this.fpBlend = Math.round(this.fpBlend);
    if (Math.abs(this.footBlend - Math.round(this.footBlend)) < 1e-4) this.footBlend = Math.round(this.footBlend);
    if (snap) this.camYaw = this.angle;
    else {
      let d = this.angle - this.camYaw;
      d = Math.atan2(Math.sin(d), Math.cos(d));
      this.camYaw += d * Math.min(1, dt * (this.onFoot ? CAM_TURN * 1.5 : CAM_TURN));
      this.camYaw = Math.atan2(Math.sin(this.camYaw), Math.cos(this.camYaw));
    }
    const fb = this.footBlend;
    const back = CAM_BACK + (FOOT_CAM_BACK - CAM_BACK) * fb;
    const height = CAM_HEIGHT + (FOOT_CAM_HEIGHT - CAM_HEIGHT) * fb;
    const ahead = CAM_AHEAD + (FOOT_CAM_AHEAD - CAM_AHEAD) * fb;
    const want = this.clearCamDistance(this.camYaw, back, height);
    if (snap) this.camDist = want;
    else {
      // pull in quickly when a building is in the way, ease back out slowly
      const rate = want < this.camDist ? 7 : 1.5;
      this.camDist += (want - this.camDist) * Math.min(1, dt * rate);
    }
    const cx = Math.cos(this.camYaw), cz = Math.sin(this.camYaw);
    const chase: [number, number, number] = [this.x - cx * this.camDist, height, this.y - cz * this.camDist];
    const chaseLook: [number, number, number] = [this.x + cx * ahead, 0, this.y + cz * ahead];
    let cam = chase, look = chaseLook;
    if (this.fpBlend > 0) {
      const fx = Math.cos(this.angle), fy = Math.sin(this.angle);
      // driver's seat: a little left of the car's centre line; a walker looks from their eyes
      const side = this.onFoot ? 0 : -2.4, fwd = this.onFoot ? 1.5 : -2;
      const eyeH = this.onFoot ? FP_EYE_FOOT : FP_EYE_CAR;
      // right-hand side of the heading is (-fy, fx) (map y points down)
      const ex = this.x + fx * fwd - fy * side, ey = this.y + fy * fwd + fx * side;
      const fp: [number, number, number] = [ex, eyeH, ey];
      const fpLook: [number, number, number] = [ex + fx * 120, eyeH - 6, ey + fy * 120];
      const t = this.fpBlend, e = t * t * (3 - 2 * t);
      const mix = (a: number[], b: number[]) => a.map((v, i) => v + (b[i] - v) * e) as [number, number, number];
      cam = mix(chase, fp);
      look = mix(chaseLook, fpLook);
    }
    this.camera = { x: cam[0], y: cam[1], z: cam[2] };
    this.camLook = look;
  }

  private cameraLook(): [number, number, number] {
    return this.camLook;
  }

  // ---------- simulation ----------
  private distanceField(px: number, py: number): Int16Array {
    const f = new Int16Array(COLS * ROWS).fill(-1);
    let c = Math.floor(px / TILE), r = Math.floor(py / TILE);
    c = Math.max(0, Math.min(COLS - 1, c)); r = Math.max(0, Math.min(ROWS - 1, r));
    const s = r * COLS + c;
    const q = [s];
    f[s] = 0;
    if (!isDrivableCell(this.grid[s])) {
      // someone standing off the road (a sidewalk): the route ends at the nearest road tiles
      for (let rad = 1; rad <= 4 && q.length === 1; rad++) {
        for (let rr = r - rad; rr <= r + rad; rr++) for (let cc = c - rad; cc <= c + rad; cc++) {
          if (cc < 0 || rr < 0 || cc >= COLS || rr >= ROWS || Math.max(Math.abs(cc - c), Math.abs(rr - r)) !== rad) continue;
          const j = rr * COLS + cc;
          if (isDrivableCell(this.grid[j]) && f[j] < 0) { f[j] = 1; q.push(j); }
        }
      }
    }
    for (let h = 0; h < q.length; h++) {
      const i = q[h];
      const cc = i % COLS, rr = (i / COLS) | 0;
      const nb = [cc > 0 ? i - 1 : -1, cc < COLS - 1 ? i + 1 : -1, rr > 0 ? i - COLS : -1, rr < ROWS - 1 ? i + COLS : -1];
      for (const j of nb) if (j >= 0 && isDrivableCell(this.grid[j]) && f[j] < 0) { f[j] = f[i] + 1; q.push(j); }
    }
    return f;
  }

  // Police cars steer toward the next tile on their route, turning and changing speed gradually.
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
    const goalD = Math.hypot(goalX - p.x, goalY - p.y);
    if (d < 0.01) { p.spd = Math.max(0, p.spd - POLICE_ACCEL * dt); return; }
    const want = Math.atan2(dy, dx);
    let diff = Math.atan2(Math.sin(want - p.angle), Math.cos(want - p.angle));
    const turn = POLICE_TURN * dt;
    p.angle += Math.max(-turn, Math.min(turn, diff));
    p.angle = Math.atan2(Math.sin(p.angle), Math.cos(p.angle));
    diff = Math.atan2(Math.sin(want - p.angle), Math.cos(want - p.angle));
    // slow down for sharp turns, and when arriving at the goal
    let target = speed * Math.max(0.3, Math.cos(Math.min(Math.abs(diff), Math.PI / 2)));
    target = Math.min(target, Math.sqrt(2 * POLICE_ACCEL * goalD) + 20);
    const a = POLICE_ACCEL * dt;
    p.spd += Math.max(-a * 2, Math.min(a, target - p.spd));
    const mv = Math.min(p.spd * dt, goalD);
    if (mv <= 0) return;
    const ux = Math.cos(p.angle), uy = Math.sin(p.angle);
    const cands: [number, number][] = [
      [p.x + ux * mv, p.y + uy * mv],
      [p.x + (dx / d) * mv, p.y + (dy / d) * mv],
      [p.x + Math.sign(dx) * mv, p.y],
      [p.x, p.y + Math.sign(dy) * mv],
    ];
    for (const [nx, ny] of cands) {
      if (this.isRoad(nx, ny)) { p.x = nx; p.y = ny; break; }
    }
    if (goalD - mv < 0.01 && goalX === p.homeX && goalY === p.homeY && Math.hypot(p.homeX - p.x, p.homeY - p.y) < 0.5) {
      p.x = p.homeX; p.y = p.homeY; p.spd = 0;
    }
  }

  private update(dt: number) {
    if (!this.started || this.over) return;
    this.elapsed += dt;
    if (this.elapsed >= ROUND_SECONDS) {
      this.elapsed = ROUND_SECONDS;
      this.endRound("TIME UP");
      return;
    }

    if (this.onFoot) this.walkStep(dt);
    else this.driveStep(dt);
    this.syncPlayerCar();
    this.nudgeCars();
    this.trafficStep(dt);
    this.runnerStep(dt);
    this.peopleStep(dt);
    this.heliStep(dt);

    // --- packages (carried by the player, in any car or on foot) ---
    if (this.pickup && Math.hypot(this.x - this.pickup.x, this.y - this.pickup.y) < POINT_RADIUS) {
      this.pickUp();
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
    // wanted level slowly cools off once the police have lost the player for a while
    if (this.wanted > 0 && this.elapsed - this.crimeAt > WANTED_DECAY_SECONDS &&
      this.police.every((p) => Math.hypot(p.x - this.x, p.y - this.y) > 350)) {
      this.setWanted(this.wanted - 1);
      this.crimeAt = this.elapsed;
    }
    const hunting = this.wanted > 0 && this.elapsed >= this.graceUntil;
    const speeding = !this.onFoot && Math.abs(this.speed) > SPEED_LIMIT && this.elapsed >= this.graceUntil;
    this.chasing = hunting || speeding;
    const chaseSpeed = POLICE_CHASE_SPEED + 10 * this.wanted;
    if (this.chasing) {
      this.fieldTimer -= dt;
      if (this.fieldTimer <= 0 || !this.playerField) {
        this.playerField = this.distanceField(this.x, this.y);
        this.fieldTimer = 0.2;
      }
    }
    for (const p of this.police) {
      if (this.chasing) this.stepToward(p, this.playerField!, this.x, this.y, chaseSpeed, dt);
      else if (p.x !== p.homeX || p.y !== p.homeY) this.stepToward(p, p.field!, p.homeX, p.homeY, POLICE_RETURN_SPEED, dt);
    }
    for (const p of this.police) {
      if (this.elapsed < this.graceUntil) break; // brief grace period right after a catch
      const d = Math.hypot(p.x - this.x, p.y - this.y);
      const slow = this.onFoot || Math.abs(this.speed) < ARREST_SPEED;
      if (this.wanted > 0 && slow && d < (this.onFoot ? ARREST_REACH_FOOT : CATCH_DIST)) {
        this.arrest();
        break;
      }
      if (d < CATCH_DIST) {
        this.catchPlayer();
        break;
      }
    }
  }

  // The player's car: arrow keys accelerate, brake/reverse and steer.
  private driveStep(dt: number) {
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
    const wantSteer = (right ? 1 : 0) - (left ? 1 : 0);
    const ds = STEER_RAMP * dt;
    this.steer += Math.max(-ds, Math.min(ds, wantSteer - this.steer));
    if (this.steer !== 0 && this.speed !== 0) {
      const grip = Math.min(1, Math.abs(this.speed) / 50);
      let turn = this.steer * TURN_RATE * grip * Math.sign(this.speed) * dt;
      turn = Math.max(-this.turnBudget, Math.min(this.turnBudget, turn));
      this.turnBudget -= Math.abs(turn);
      this.angle += turn;
    }
    if (this.speed !== 0) {
      const nx = this.x + Math.cos(this.angle) * this.speed * dt;
      const ny = this.y + Math.sin(this.angle) * this.speed * dt;
      if (this.blocked(nx, ny, this.carRad)) {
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
          this.blocked(nx + Math.cos(this.angle) * dir, ny + Math.sin(this.angle) * dir, this.carRad);
        // after a teleport into a tight spot the car's footprint grows back as it gets clear
        if (this.carRad < CAR_RADIUS) this.carRad = Math.min(CAR_RADIUS, Math.max(this.carRad, this.clearance(nx, ny, CAR_RADIUS) - 0.01));
      }
    }

  }

  // On foot: Up walks forward, Down steps back, Left/Right turn; Shift runs.
  private walkStep(dt: number) {
    const up = this.held("ArrowUp"), down = this.held("ArrowDown");
    const left = this.held("ArrowLeft"), right = this.held("ArrowRight");
    const run = this.held("Shift");
    const want = up && !down ? (run ? RUN_SPEED : WALK_SPEED) : down && !up ? -WALK_SPEED * 0.6 : 0;
    const a = WALK_ACCEL * dt;
    this.speed += Math.max(-a, Math.min(a, want - this.speed));
    const wantSteer = (right ? 1 : 0) - (left ? 1 : 0);
    const ds = STEER_RAMP * 1.5 * dt;
    this.steer += Math.max(-ds, Math.min(ds, wantSteer - this.steer));
    if (this.steer !== 0) {
      let turn = this.steer * WALK_TURN * dt;
      turn = Math.max(-this.turnBudget, Math.min(this.turnBudget, turn));
      this.turnBudget -= Math.abs(turn);
      this.angle += turn;
      this.angle = Math.atan2(Math.sin(this.angle), Math.cos(this.angle));
    }
    if (this.speed !== 0) {
      const mx = Math.cos(this.angle) * this.speed * dt, my = Math.sin(this.angle) * this.speed * dt;
      // slide along walls instead of stopping dead
      if (!this.walkBlocked(this.x + mx, this.y + my)) { this.x += mx; this.y += my; }
      else if (!this.walkBlocked(this.x + mx, this.y)) this.x += mx;
      else if (!this.walkBlocked(this.x, this.y + my)) this.y += my;
      else if (this.walkBlocked(this.x, this.y)) { this.x += mx; this.y += my; } // stuck inside something: let them walk out
      this.walkPhase += Math.abs(this.speed) * dt * 0.16;
    }
  }

  private syncPlayerCar() {
    const car = this.onFoot ? null : this.playerCar;
    if (car) { car.x = this.x; car.y = this.y; car.angle = this.angle; car.speed = this.speed; }
  }

  // The player's car nudges parked cars it drives into out of the way (it is never stopped by them).
  private nudgeCars() {
    const me = this.onFoot ? null : this.playerCar;
    if (!me) return;
    for (const k of this.cars) {
      if (k === me || k.driver) continue;
      const dx = k.x - me.x, dy = k.y - me.y, d = Math.hypot(dx, dy);
      const overlap = 18 - d;
      if (overlap <= 0) continue;
      const nx = d > 0.01 ? dx / d : Math.cos(me.angle + Math.PI / 2), ny = d > 0.01 ? dy / d : Math.sin(me.angle + Math.PI / 2);
      const px = k.x + nx * overlap * 0.6, py = k.y + ny * overlap * 0.6;
      if (!this.blocked(px, py, 7)) { k.x = px; k.y = py; }
      // swing round a little as it is shoved
      const side = Math.cos(k.angle) * ny - Math.sin(k.angle) * nx;
      k.angle += Math.max(-0.02, Math.min(0.02, side * overlap * 0.004));
    }
  }

  // Traffic drives its lane, turns at intersections, and slows or stops for whatever is in front of it.
  private trafficStep(dt: number) {
    for (const car of this.cars) {
      if (!car.driver || !car.seg) continue;
      const seg = car.seg;
      let want = car.cruise;
      const left = seg.len - car.s;
      if (seg.turn) want = TRAFFIC_TURN_SPEED;
      else {
        const n = this.roadNodes[car.node];
        if (n && car.next !== car.dir) want = Math.min(want, Math.sqrt(TRAFFIC_TURN_SPEED ** 2 + 2 * 150 * Math.max(0, left)));
      }
      // something ahead? (the player, police, other cars)
      const fx = Math.cos(car.angle), fy = Math.sin(car.angle);
      let gap = Infinity;
      const look = (x: number, y: number, isCar: boolean) => {
        const dx = x - car.x, dy = y - car.y;
        const f = dx * fx + dy * fy;
        if (f <= 0 || f > 46) return;
        const l = Math.abs(-dx * fy + dy * fx);
        if (l < (isCar ? 10 : 8)) gap = Math.min(gap, f);
      };
      look(this.x, this.y, !this.onFoot);
      if (this.elapsed >= car.ignoreUntil) {
        // police waiting at their posts are driven round; moving police are given way to
        for (const p of this.police) if (p.spd > 5) look(p.x, p.y, true);
        for (const k of this.cars) if (k !== car && k.id !== this.carId) look(k.x, k.y, true);
      }
      if (gap < Infinity) want = Math.min(want, Math.max(0, (gap - 22) * 4));
      const a = (want > car.speed ? TRAFFIC_ACCEL : TRAFFIC_BRAKE) * dt;
      car.speed += Math.max(-a, Math.min(a, want - car.speed));
      if (car.speed < 1 && want < 1) {
        car.wait += dt;
        // two cars waiting on each other at a junction: after a while, one creeps through
        if (car.wait > 2.5 && Math.hypot(this.x - car.x, this.y - car.y) > 30) { car.ignoreUntil = this.elapsed + 1.2 + car.id * 0.05; car.wait = 0; }
      } else car.wait = 0;
      car.s += car.speed * dt;
      while (car.seg && car.s >= car.seg.len) {
        car.s -= car.seg.len;
        const node = this.roadNodes[car.node];
        if (!car.seg.junction) {
          car.seg = turnSeg(node, car.dir, car.next);
          car.dir = car.next;
        } else {
          const to = node.nb[car.dir];
          if (to < 0) { car.seg = turnSeg(node, car.dir, (car.dir + 2) % 4); car.dir = (car.dir + 2) % 4; continue; }
          car.seg = roadSeg(node, this.roadNodes[to], car.dir);
          car.node = to;
          car.next = this.chooseDir(this.roadNodes[to], car.dir);
        }
      }
      if (car.seg) {
        const at = segAt(car.seg, car.s);
        car.x = at.x; car.y = at.y; car.angle = at.angle;
      }
    }
  }

  private runnerStep(dt: number) {
    this.runners = this.runners.filter((r) => r.until > this.elapsed);
    for (const r of this.runners) {
      const mx = Math.cos(r.angle) * 80 * dt, my = Math.sin(r.angle) * 80 * dt;
      if (this.walkBlocked(r.x + mx, r.y + my)) r.angle += 2.2 * dt * 4;
      else { r.x += mx; r.y += my; }
      r.phase += 80 * dt * 0.16;
    }
  }

  // ---------- people, the wanted level, helicopters and stores ----------
  // Weapons stores stand on the sidewalk next to a road; police stations are at the police posts.
  // Uses its own seeded generator, so the city itself is unchanged.
  private buildStores() {
    const rng = mulberry32(hashSeed(this.seed, 9));
    const cands: Store[] = [];
    const D: [number, number][] = [[1, 0], [-1, 0], [0, 1], [0, -1]];
    for (let r = 1; r < ROWS - 1; r++) for (let c = 1; c < COLS - 1; c++) {
      if (this.grid[r * COLS + c] !== CELL_BLOCK) continue;
      for (const [dc, dr] of D) {
        if (this.grid[(r + dr) * COLS + c + dc] !== CELL_ROAD) continue;
        // a point on the sidewalk, 4 units in from the curb, in the middle of the tile's road side
        const x = c * TILE + TILE / 2 + dc * (TILE / 2 - 4), y = r * TILE + TILE / 2 + dr * (TILE / 2 - 4);
        if (this.walkBlocked(x, y)) continue;
        cands.push({ kind: "weapons", x, y, angle: Math.atan2(dr, dc) });
      }
    }
    for (let i = cands.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [cands[i], cands[j]] = [cands[j], cands[i]]; }
    const out: Store[] = [];
    for (const [lo, hi] of [[220, 650], [500, 1600]]) {
      const s = cands.find((p) => {
        const d = Math.hypot(p.x - this.startPos.x, p.y - this.startPos.y);
        return d >= lo && d <= hi && out.every((q) => Math.hypot(q.x - p.x, q.y - p.y) > 500);
      });
      if (s) out.push(s);
    }
    if (!out.length && cands.length) out.push(cands[0]);
    if (!out.length) out.push({ kind: "weapons", x: this.startPos.x, y: this.startPos.y - 24, angle: 0 });
    this.stores = out;
    // police stations: on a sidewalk corner by the first police posts (off the road, clear of the cars)
    this.stations = [];
    for (const h of this.policeHomes.slice(0, 2)) {
      for (const [sx, sy] of [[1, 1], [-1, 1], [1, -1], [-1, -1]]) {
        const x = h.x + sx * (TILE + 4.5), y = h.y + sy * (TILE + 4.5);
        if (!this.isRoad(x, y) && !this.walkBlocked(x, y) && this.terrain(x, y) === "block") { this.stations.push({ x, y }); break; }
      }
    }
    if (!this.stations.length) this.stations = [{ ...this.startPos }];
  }

  private walkBlocks() { return this.blocks.filter((b) => b.w >= 24 && b.h >= 24); }

  private placePerson(p: Person) {
    const b = this.blocks[p.block];
    const x0 = b.x + 3.5, y0 = b.y + 3.5, w = b.w - 7, h = b.h - 7;
    const per = 2 * (w + h);
    p.t = ((p.t % per) + per) % per;
    let t = p.t, a: number;
    let x: number, y: number;
    if (t < w) { x = x0 + t; y = y0; a = 0; }
    else if ((t -= w) < h) { x = x0 + w; y = y0 + t; a = Math.PI / 2; }
    else if ((t -= h) < w) { x = x0 + w - t; y = y0 + h; a = Math.PI; }
    else { t -= w; x = x0; y = y0 + h - t; a = -Math.PI / 2; }
    p.x = x; p.y = y;
    p.angle = p.dir > 0 ? a : a + Math.PI;
  }

  /** Puts a person on a random block, preferring blocks between `lo` and `hi` from a point. */
  private spawnPerson(p: Person, cx: number, cy: number, lo: number, hi: number) {
    const all = this.walkBlocks();
    if (!all.length) return;
    const near = all.filter((b) => { const d = Math.hypot(b.x + b.w / 2 - cx, b.y + b.h / 2 - cy); return d >= lo && d <= hi; });
    const pool = near.length ? near : all;
    const b = pool[Math.floor(this.lifeRng() * pool.length)];
    p.block = this.blocks.indexOf(b);
    p.t = this.lifeRng() * 2 * (b.w + b.h);
    p.dir = this.lifeRng() < 0.5 ? 1 : -1;
    this.placePerson(p);
  }

  private resetPeople() {
    this.lifeRng = mulberry32(hashSeed(this.seed, 8));
    this.people = [];
    for (let i = 0; i < NUM_PEOPLE; i++) {
      const p: Person = { block: 0, t: 0, dir: 1, spd: 16 + this.lifeRng() * 14, x: 0, y: 0, angle: 0, phase: this.lifeRng() * 6, shirt: i % 6, pause: 0 };
      // most of them around the start, the rest anywhere in the city
      if (i < 12) this.spawnPerson(p, this.startPos.x, this.startPos.y, 0, 520);
      else this.spawnPerson(p, this.startPos.x, this.startPos.y, 0, 99999);
      this.people.push(p);
    }
  }

  private peopleStep(dt: number) {
    for (const p of this.people) {
      if (!this.blocks[p.block]) continue;
      // people far from the player wander off; others turn up nearer (out of sight)
      if (Math.hypot(p.x - this.x, p.y - this.y) > 1000) { this.spawnPerson(p, this.x, this.y, 450, 750); continue; }
      if (p.pause > 0) { p.pause -= dt; continue; }
      if (this.lifeRng() < dt * 0.04) p.pause = 0.8 + this.lifeRng() * 2;
      if (this.lifeRng() < dt * 0.03) p.dir = -p.dir;
      // a walker the player bumps into steps back the other way
      if (this.onFoot && Math.hypot(p.x - this.x, p.y - this.y) < 7) {
        const ahead = (this.x - p.x) * Math.cos(p.angle) + (this.y - p.y) * Math.sin(p.angle);
        if (ahead > 0) p.dir = -p.dir;
      }
      p.t += p.dir * p.spd * dt;
      p.phase += p.spd * dt * 0.16;
      this.placePerson(p);
    }
  }

  private heliStep(dt: number) {
    const want = this.wanted >= 3 ? this.wanted - 2 : 0;
    while (this.helis.length > want) this.helis.pop();
    while (this.helis.length < want) {
      // flies in from far off, high up
      const a = this.lifeRng() * Math.PI * 2, d = 480;
      const x = this.x + Math.cos(a) * d, y = this.y + Math.sin(a) * d;
      this.helis.push({ x, y, alt: HELI_ALT + 90, vx: 0, vy: 0, angle: a + Math.PI, rotor: 0, orbit: this.helis.length * 2.1 + this.lifeRng() });
    }
    for (const h of this.helis) {
      h.orbit += dt * 0.7;
      const tx = this.x + Math.cos(h.orbit) * 52, ty = this.y + Math.sin(h.orbit) * 52;
      const dx = tx - h.x, dy = ty - h.y, d = Math.hypot(dx, dy);
      const sp = Math.min(HELI_SPEED, d * 2.2 + 20);
      const wx = d > 0.01 ? (dx / d) * sp : 0, wy = d > 0.01 ? (dy / d) * sp : 0;
      const k = Math.min(1, dt * 2.5);
      h.vx += (wx - h.vx) * k; h.vy += (wy - h.vy) * k;
      h.x += h.vx * dt; h.y += h.vy * dt;
      h.alt += (HELI_ALT - h.alt) * Math.min(1, dt * 0.8);
      if (Math.hypot(h.vx, h.vy) > 25) {
        const want = Math.atan2(h.vy, h.vx);
        const diff = Math.atan2(Math.sin(want - h.angle), Math.cos(want - h.angle));
        h.angle += diff * Math.min(1, dt * 3);
      }
      h.rotor += dt * 28;
    }
  }

  private setWanted(n: number) {
    this.wanted = Math.max(0, Math.min(MAX_WANTED, Math.round(n)));
    if (this.wanted < 3) this.heliStep(0);
  }

  /** A crime: the wanted level goes up to at least `n`. */
  private raiseWanted(n: number) {
    if (this.wanted < n) this.setWanted(n);
    this.crimeAt = this.elapsed;
  }

  /** Sets the wanted level (0 to 5). */
  debugWanted(n: number) {
    const v = Number(n);
    if (!Number.isFinite(v)) return;
    this.setWanted(v);
    this.crimeAt = this.elapsed;
    if (this.wanted > 0) this.graceUntil = Math.min(this.graceUntil, this.elapsed);
    this.updateSound();
  }

  storeInReach(): Store | null {
    let best: Store | null = null, bestD = STORE_REACH;
    for (const s of this.stores) {
      const d = Math.hypot(s.x - this.x, s.y - this.y);
      if (d < bestD) { best = s; bestD = d; }
    }
    return best;
  }

  private robStore() {
    const i = this.weapon ? WEAPONS.indexOf(this.weapon) : -1;
    this.weapon = WEAPONS[Math.min(WEAPONS.length - 1, i + 1)];
    this.raiseWanted(2);
    this.say(`Stole a ${this.weapon}!`, "#ff6b6b", 1.4);
  }

  /** The police arrest the player: a life lost, the wanted level cleared, back on foot at a police station. */
  private arrest() {
    if (!this.started || this.over) return;
    this.lives = Math.max(0, this.lives - 1);
    this.arrests++;
    this.setWanted(0);
    for (const p of this.police) { p.x = p.homeX; p.y = p.homeY; p.spd = 0; }
    this.chasing = false;
    this.graceUntil = this.elapsed + GRACE_SECONDS;
    if (this.lives <= 0) { this.endRound("BUSTED"); return; }
    // released at the nearest station, on foot (any car is left where it was)
    const car = this.onFoot ? null : this.playerCar;
    if (car) { car.x = this.x; car.y = this.y; car.angle = this.angle; car.speed = 0; }
    let st = this.stations[0];
    for (const s of this.stations) if (Math.hypot(s.x - this.x, s.y - this.y) < Math.hypot(st.x - this.x, st.y - this.y)) st = s;
    this.onFoot = true;
    this.carId = null;
    this.x = st.x; this.y = st.y;
    this.speed = 0; this.steer = 0; this.touchingWall = false;
    this.updateCamera(0, true);
    this.say("BUSTED! -1 life", "#ff7b7b", 1.8);
    this.updateSound();
  }

  // ---------- loop ----------
  attach(canvas: HTMLCanvasElement) {
    this.renderer = Renderer3D.create(canvas, this);
    this.ctx = this.renderer ? null : canvas.getContext("2d");
    this.cityLayer = null;
    this.lastTick = performance.now();
    // The game advances and is drawn on every animation frame, by the time since the last frame.
    const frame = () => {
      this.raf = requestAnimationFrame(frame);
      this.advance();
      this.frameDraw();
    };
    if (this.raf) cancelAnimationFrame(this.raf);
    this.raf = requestAnimationFrame(frame);
    // If animation frames stop arriving (e.g. a background tab), keep the game clock running.
    if (this.timer) clearInterval(this.timer);
    this.timer = setInterval(() => {
      if (performance.now() - this.lastTick > 100) { this.advance(); this.frameDraw(); }
    }, 50);
    this.draw();
  }

  // While no round is running the scene barely changes, so it is redrawn only a few times a second
  // (this keeps the page light while the visitor uses the forms).
  private lastDraw = 0;
  private frameDraw() {
    const now = performance.now();
    if ((!this.started || this.over) && now - this.lastDraw < 250) return;
    this.lastDraw = now;
    this.draw();
  }

  detach() {
    this.sound.silence();
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    if (this.raf) cancelAnimationFrame(this.raf);
    this.raf = 0;
    this.ctx = null;
    this.renderer = null;
  }

  private advance() {
    const now = performance.now();
    let dt = (now - this.lastTick) / 1000;
    this.lastTick = now;
    if (!(dt > 0)) return;
    if (dt > 3) dt = 3; // after a very long stall (e.g. a hidden tab), don't jump too far
    // split the frame's time into equal sub-steps so collisions and turning stay accurate
    const n = Math.max(1, Math.ceil(dt / STEP - 1e-9));
    const h = dt / n;
    this.turnBudget = MAX_TURN_PER_FRAME;
    for (let k = 0; k < n; k++) this.update(h);
    this.updateSound();
    this.updateCamera(dt);
  }

  // ---------- drawing ----------
  private renderCity(): HTMLCanvasElement {
    const cv = document.createElement("canvas");
    cv.width = WORLD_W; cv.height = WORLD_H;
    const g = cv.getContext("2d")!;
    // sidewalks/ground under blocks
    g.fillStyle = "#3b3f47";
    g.fillRect(0, 0, WORLD_W, WORLD_H);
    // roads, bridges, water and riverside promenades
    const fills: Record<number, string> = { [CELL_ROAD]: "#2a2d33", [CELL_BRIDGE]: "#5a5650", [CELL_WATER]: "#2a6a9e", [CELL_BANK]: "#3f6b46" };
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
      const f = fills[this.grid[r * COLS + c]];
      if (f) { g.fillStyle = f; g.fillRect(c * TILE, r * TILE, TILE, TILE); }
    }
    for (const t of this.riverTrees) { g.fillStyle = "#4c8a52"; g.beginPath(); g.arc(t.x, t.y, 6, 0, Math.PI * 2); g.fill(); }
    // lane markings
    g.strokeStyle = "#c9b458";
    g.lineWidth = 2;
    g.setLineDash([10, 10]);
    for (const r of this.roadRows) {
      const y = (r + 1) * TILE;
      let c = 0;
      while (c < COLS) {
        if (!isDrivableCell(this.grid[r * COLS + c]) || this.roadCols.some((rc) => c === rc || c === rc + 1)) { c++; continue; }
        const c0 = c;
        while (c < COLS && isDrivableCell(this.grid[r * COLS + c]) && !this.roadCols.some((rc) => c === rc || c === rc + 1)) c++;
        g.beginPath(); g.moveTo(c0 * TILE + 4, y); g.lineTo(c * TILE - 4, y); g.stroke();
      }
    }
    for (const cc of this.roadCols) {
      const x = (cc + 1) * TILE;
      let r = 0;
      while (r < ROWS) {
        if (!isDrivableCell(this.grid[r * COLS + cc]) || this.roadRows.some((rr) => r === rr || r === rr + 1)) { r++; continue; }
        const r0 = r;
        while (r < ROWS && isDrivableCell(this.grid[r * COLS + cc]) && !this.roadRows.some((rr) => r === rr || r === rr + 1)) r++;
        g.beginPath(); g.moveTo(x, r0 * TILE + 4); g.lineTo(x, r * TILE - 4); g.stroke();
      }
    }
    g.setLineDash([]);
    // crosswalk stripes at intersections
    g.fillStyle = "rgba(230,230,230,0.25)";
    for (const r of this.roadRows) for (const c of this.roadCols) {
      if (!isDrivableCell(this.grid[r * COLS + c])) continue;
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
    g.strokeRect(2, 2, WORLD_W - 4, WORLD_H - 4);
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

  private hudKey(wall: number): string {
    const timeLeft = Math.ceil(Math.max(0, ROUND_SECONDS - this.elapsed));
    const flash = this.flash && this.elapsed < this.flash.until ? this.flash.text : "";
    const blink = this.chasing && !this.over && Math.floor(wall * 4) % 2 === 0;
    return [this.score, timeLeft, this.deliveries, this.lives, Math.round(Math.abs(this.speed) / 3), blink, this.chasing,
      !!this.pickup, !!this.target, this.started, this.over, flash, this.hint(), this.wanted, this.weapon,
      this.wanted > 0 && Math.floor(wall * 3) % 2 === 0].join("|");
  }

  draw() {
    this.drawMinimap();
    if (this.renderer) {
      const wall = performance.now() / 1000;
      this.renderer.render(this, this.camera, this.cameraLook(), wall, this.hudKey(wall), (hg) => this.drawHud(hg, wall));
      return;
    }
    const g = this.ctx;
    if (!g) return;
    if (!this.cityLayer) this.cityLayer = this.renderCity();
    const wall = performance.now() / 1000;
    // the canvas shows the part of the city around the car
    const ox = Math.max(0, Math.min(WORLD_W - W, this.x - W / 2));
    const oy = Math.max(0, Math.min(WORLD_H - H, this.y - H / 2));
    g.fillStyle = "#262a31";
    g.fillRect(0, 0, W, H);
    g.save();
    g.translate(-Math.round(ox), -Math.round(oy));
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
    // all other cars, and the player's
    for (const k of this.cars) this.drawCar(g, k.x, k.y, k.angle, CAR_COLORS[k.color], false, wall);
    for (const s of this.stores) { g.fillStyle = "#c0392b"; g.fillRect(s.x - 6, s.y - 6, 12, 12); }
    for (const s of this.stations) { g.strokeStyle = "#4d7dff"; g.lineWidth = 2; g.strokeRect(s.x - 7, s.y - 7, 14, 14); }
    for (const p of this.people) { g.fillStyle = "#c9a0dc"; g.beginPath(); g.arc(p.x, p.y, 3, 0, Math.PI * 2); g.fill(); }
    for (const h of this.helis) { g.fillStyle = "#1c2a6b"; g.beginPath(); g.arc(h.x, h.y, 8, 0, Math.PI * 2); g.fill(); }
    for (const r of this.runners) { g.fillStyle = "#6a8fd0"; g.beginPath(); g.arc(r.x, r.y, 4, 0, Math.PI * 2); g.fill(); }
    if (this.onFoot) {
      g.fillStyle = "#f0c040"; g.strokeStyle = "#1a1a1a"; g.lineWidth = 1.5;
      g.beginPath(); g.arc(this.x, this.y, 5, 0, Math.PI * 2); g.fill(); g.stroke();
    }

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
    g.restore();
    this.drawHud(g, wall);
  }

  /** The controls hint shown at the bottom of the view. */
  hint(): string {
    if (!this.started || this.over) return "";
    const pkg = this.target ? "Carrying a package  ·  " : "";
    if (this.onFoot) {
      if (this.storeInReach()) return pkg + "E: steal a weapon from the store  ·  C: camera";
      const near = this.carInReach();
      return pkg + (near ? (near.driver ? "E: pull the driver out and take the car" : "E: get in the car") : "On foot  ·  Shift: run") + "  ·  C: camera";
    }
    return pkg + "E: get out  ·  C: " + (this.cameraMode === "chase" ? "driver's view" : "chase view");
  }

  private drawHud(g: CanvasRenderingContext2D, wall: number) {
    const hint = this.hint();
    if (hint) {
      g.font = "bold 14px system-ui, sans-serif";
      const w = g.measureText(hint).width + 28;
      g.fillStyle = "rgba(10,12,18,0.7)";
      g.fillRect(W / 2 - w / 2, H - 32, w, 24);
      g.fillStyle = this.target ? "#ffd36b" : "#e7e9ee";
      g.textAlign = "center"; g.textBaseline = "middle";
      g.fillText(hint, W / 2, H - 20);
      g.textAlign = "left";
    }
    const t = this.elapsed;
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

    // wanted level and weapon, under the bar on the right
    if (this.started) {
      const x0 = W - 8 - 250;
      g.fillStyle = "rgba(10,12,18,0.72)";
      g.fillRect(x0, 46, 250, 28);
      g.font = "bold 13px system-ui, sans-serif";
      g.fillStyle = this.wanted > 0 ? "#ff8a6b" : "#9aa3b5";
      g.fillText("WANTED", x0 + 10, 60);
      const flashOn = this.wanted > 0 && Math.floor(wall * 3) % 2 === 0;
      for (let i = 0; i < MAX_WANTED; i++) this.star(g, x0 + 82 + i * 19, 60, 7, i < this.wanted ? (flashOn ? "#ffffff" : "#f5c542") : "#3a3f4c");
      g.font = "bold 12px system-ui, sans-serif";
      g.fillStyle = this.weapon ? "#ffd36b" : "#6f7686";
      g.textAlign = "right";
      g.fillText(this.weapon ? this.weapon.toUpperCase() : "UNARMED", x0 + 242, 60);
      g.textAlign = "left";
      g.font = "bold 16px system-ui, sans-serif";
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

  private star(g: CanvasRenderingContext2D, cx: number, cy: number, r: number, color: string) {
    g.beginPath();
    for (let i = 0; i < 10; i++) {
      const a = -Math.PI / 2 + (i * Math.PI) / 5, rr = i % 2 ? r * 0.45 : r;
      if (i) g.lineTo(cx + Math.cos(a) * rr, cy + Math.sin(a) * rr); else g.moveTo(cx + Math.cos(a) * rr, cy + Math.sin(a) * rr);
    }
    g.closePath();
    g.fillStyle = color; g.fill();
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
