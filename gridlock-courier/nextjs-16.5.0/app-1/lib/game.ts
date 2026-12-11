// Gridlock Courier game engine. Drawn in 3D with WebGL (2D canvas fallback), no external assets.
import { Renderer3D, type Vec3 } from "./render3d";
import { WHEEL_R, type CarKind } from "./models";
import { SoundEngine } from "./sound";

export const W = 960; // canvas size in pixels
export const H = 640;
export const TILE = 40;
export const COLS = 60; // the city is 60 x 40 tiles: 2400 x 1600 map units (6.25 times the canvas)
export const ROWS = 40;
export const WORLD_W = COLS * TILE;
export const WORLD_H = ROWS * TILE;

// tile kinds
export const K_BLOCK = 0;
export const K_ROAD = 1;
export const K_BRIDGE = 2;
export const K_WATER = 3;
export const K_PARK = 4;
export type Terrain = "road" | "bridge" | "water" | "block";

export const ROUND_SECONDS = 120;
export const START_LIVES = 3;
export const MAX_DELIVERIES = 30;
export const SPEED_LIMIT = 170; // px/s
const MAX_SPEED = 260; // top speed: where the engine's pull and the drag balance
const MAX_REVERSE = 110;
const ACCEL_TIME = 1.4; // s: the engine's pull falls off with speed, so speed nears the top as 1 - exp(-t / ACCEL_TIME)
const REVERSE_TIME = 0.8;
const BRAKE = 360; // px/s^2
const ROLL_DRAG = 22; // px/s^2: rolling resistance when coasting
const AIR_DRAG = 0.3; // 1/s: drag that grows with speed when coasting
const TURN_RATE = 2.4; // rad/s at full steering and low speed
const TURN_FAST = 0.42; // share of the turn rate left at top speed (a wider circle)
const BOUNCE_SPEED = 30; // hitting something faster than this bounces the car back and damages it
const RESTITUTION = 0.32; // share of the speed the car bounces back with
const STUN_SECONDS = 0.3; // the engine cuts out for a moment after a crash
const DAMAGE_PER_SPEED = 0.14; // damage per px/s of impact speed above BOUNCE_SPEED
export const MAX_DAMAGE = 100;
const STEER_RAMP = 6; // how fast the steering input reaches full lock (per second)
const MAX_FRAME_DT = 1 / 15; // the most simulated movement one animation frame may carry (s)
const SUB_STEP = 1 / 240;
const POLICE_ACCEL = 260; // px/s^2
const CAM_FOLLOW = 10; // camera position follow rate (per second)
const CAM_TURN = 4; // camera yaw follow rate (per second)
const COLS_VIEW = W / TILE + 1;
const ROWS_VIEW = H / TILE + 1;
const CAR_LEN = 22;
const CAR_WID = 12;
const POLICE_COUNT = 4;
const POLICE_CHASE_SPEED = 205;
const POLICE_RETURN_SPEED = 90;
const CATCH_DIST = 18;
const REACH_DIST = 20;
const GRACE_SECONDS = 1.5;

export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight" | "Shift";
const KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Shift"];
type Action = "e" | "c" | "f";

// on foot
const WALK_SPEED = 60;
const RUN_SPEED = 135;
const BACK_WALK_SPEED = 40;
const FOOT_ACCEL = 700;
const FOOT_TURN = 3.2;
const FOOT_R = 3;
const ENTER_DIST = 40; // how close to a car the player must be to get in
// other cars
const PARKED_COUNT = 14;
const TRAFFIC_COUNT = 10;
const TRAFFIC_SPEED = 75;
// people, wanted level, helicopters, stores
const PEOPLE_COUNT = 16;
const PERSON_SPEED_MIN = 22;
const PERSON_SPEED_MAX = 34;
const PERSON_COLORS = ["#e04f5f", "#4f8fe0", "#5fbf6a", "#f0a030", "#b070d0", "#30b0b0", "#e0e0e0", "#d07040", "#f06aa0", "#8090a0"];
export const MAX_WANTED = 5;
const ARREST_DIST = 20;
const ARREST_SPEED = 25; // "nearly stopped"
const WANTED_DECAY_SECONDS = 30; // no police car near for this long: the wanted level drops by one
const WANTED_SEEN_DIST = 450;
const WANTED_HEAT_SECONDS = 15; // fleeing a police car this long raises the wanted level by one
const ARREST_GRACE = 3;
const HELI_SPEED = 300;
const HELI_ACCEL = 240; // px/s^2: helicopters have momentum too
const HELI_ORBIT = 34; // radius of the circle they fly around the player
const HELI_ORBIT_RATE = 1.5; // rad/s around that circle (about 50 px/s: never hovering in place)
const HELI_SPAWN_DIST = 650;
const STORE_DIST = 30;
const STORE_COOLDOWN = 20;
const WEAPONS = ["pistol", "shotgun", "smg"];
const AMMO: Record<string, number> = { pistol: 8, shotgun: 6, smg: 24 }; // rounds a weapon from the store comes with
const SHOT_RANGE = 200;
const SHOT_CONE = (15 * Math.PI) / 180; // a shot hits what is within this angle of the player's heading
const SHOT_GAP = 0.1; // seconds between shots
const POLICE_HITS = 3; // shots that put a police car out of action
const SHOT_STALL = 1.2; // a police car that is hit brakes for this long
const FLEE_SECONDS = 6;
const TRACER_SECONDS = 0.12;
// pursuits
const PURSUIT_SECONDS = 60; // a pursuit lasts this long after the last offence
const DEPLOY_DIST = 90; // a police car this close to a wrecked car stops and its officers get out
const OFFICER_SPEED = 26; // walking up to the wreck
const OFFICER_RUN = 110; // after a suspect on foot
const OFFICER_REACH = 8;
const OFFICER_MIN_SECONDS = 2; // officers are out of their car at least this long before the arrest
const WRECK_WAIT = 25; // if no police car got near a wreck in this time, the nearest officers come on foot
const CAR_COLORS = ["#3a7bd5", "#e2c044", "#4caf6a", "#d9d9d9", "#8e44ad", "#2b2b2b", "#e67e22", "#16a0a0", "#b03a5b", "#7f8c8d"];
export type CameraMode = "chase" | "first" | "view";
export type ViewKind = "person" | "car" | "police" | "helicopter" | "player" | "city";
const VIEW_KINDS: ViewKind[] = ["person", "car", "police", "helicopter", "player", "city"];
// camera angles (from the subject's heading) tried in turn for a close-up, until one has a clear line of sight
const VIEW_ANGLES = [0.7, -0.7, 2.45, -2.45, 1.57, -1.57, 0.15, Math.PI];

export type SceneStats = {
  people: { count: number; minParts: number; animatedNow: number };
  cars: { count: number; minWheels: number; playerWheelsSpinning: boolean; minHeadlights: number; minTaillights: number };
  police: { count: number; lightbars: number };
  helicopters: { count: number; rotorsSpinning: number };
  lights: number;
  shadows: boolean;
  textures: number;
  sky: boolean;
  triangles: number;
};

/** A car's paint, scorched darker the more damaged it is. */
function wreckColor(c: { color: string; damage: number }): string {
  if (c.damage <= 0) return c.color;
  const k = 0.7 * Math.min(1, c.damage / MAX_DAMAGE);
  const n = parseInt(c.color.slice(1), 16);
  const mix = (v: number, to: number) => Math.round(v + (to - v) * k);
  const rgb = (mix((n >> 16) & 255, 38) << 16) | (mix((n >> 8) & 255, 36) << 8) | mix(n & 255, 34);
  return "#" + rgb.toString(16).padStart(6, "0");
}

function carKind(id: number): CarKind {
  return id % 3 === 2 ? "wagon" : "sedan";
}

type Pt = { x: number; y: number };
type Tile = { c: number; r: number };
type Officer = { x: number; y: number; angle: number; phase: number; t: number; v: number; car: Police };
type Person = { flee?: number; stun?: number; x: number; y: number; bx: number; by: number; ox: number; oy: number; next: Tile | null; prev: Tile | null; v: number; angle: number; phase: number; color: string };
type Heli = { x: number; y: number; z: number; vx: number; vy: number; angle: number; rotor: number; orbit: number; bob: number; leaving: boolean };
type Store = { kind: "weapons"; x: number; y: number; face: number; tile: Tile; cooldown: number; weapon: string };
type Police = { x: number; y: number; home: Tile; next: Tile | null; v: number; a: number; hits: number; disabled: boolean; stall: number };
type Car = {
  id: number;
  x: number;
  y: number;
  angle: number;
  mode: "player" | "parked" | "driving";
  color: string;
  v: number;
  next: Tile | null;
  prev: Tile | null;
  bodyAngle: number;
  damage: number; // 0..100; at 100 the car is wrecked
  kx?: number; // velocity from being knocked by the player's car
  ky?: number;
};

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
  police: (Pt & { disabled: boolean })[];
  world: { width: number; height: number };
  camera: Vec3;
  heading: number;
  chasing: boolean;
  sound: { engine: boolean; siren: boolean };
  onFoot: boolean;
  carId: number | null;
  cars: { id: number; x: number; y: number; occupied: boolean }[];
  carrying: boolean;
  cameraMode: CameraMode;
  viewTarget: ViewKind | null;
  cameraDistance: number;
  people: Pt[];
  wanted: number;
  arrests: number;
  helicopters: Pt[];
  stores: { kind: string; x: number; y: number }[];
  weapon: string | null;
  damage: number;
  pursuit: { active: boolean; reason: string | null; secondsLeft: number | null };
  officers: Pt[];
  shots: number;
  ammo: number;
  hits: number;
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

// Road lines (columns or rows) every 3..5 tiles, kept clear of a river band that starts at b0 and is bw
// tiles wide (plus one tile of meander and one tile of bank on each side), so every road meets the
// river at a right angle and crosses it on a straight bridge.
function roadLines(count: number, rnd: () => number, b0: number, bw: number): number[] {
  const lines = [0];
  let p = 0;
  for (;;) {
    const g = 3 + Math.floor(rnd() * 3); // 3..5
    let np = p + g;
    if (np >= b0 - 1 && np <= b0 + bw + 1) np = b0 + bw + 2;
    if (np >= count - 3) break;
    p = np;
    lines.push(p);
  }
  lines.push(count - 1);
  return lines;
}

// The river's sideways offset (0 or 1) along its length. It stays the same one tile either side of
// every crossing road, so the water lies on both sides of each bridge.
function riverOffsets(len: number, lines: number[], rnd: () => number, wide = -1): number[] {
  const val = lines.map(() => (rnd() < 0.5 ? 0 : 1));
  // a line that is two tiles wide (the avenue) keeps the river straight one tile further
  const sw = lines.map((a, i) => {
    const w = a === wide ? 3 : 2;
    return i + 1 < lines.length ? a + w + Math.floor(rnd() * Math.max(1, lines[i + 1] - a - w)) : len;
  });
  const o: number[] = [];
  let i = 0;
  for (let q = 0; q < len; q++) {
    while (i + 1 < lines.length && q >= lines[i + 1]) i++;
    o.push(i + 1 < lines.length && q >= sw[i] ? val[i + 1] : val[i]);
  }
  return o;
}

const center = (t: Tile): Pt => ({ x: t.c * TILE + TILE / 2, y: t.r * TILE + TILE / 2 });

export class Game {
  readonly seed: number;
  private road: boolean[][] = []; // drivable: road or bridge
  private kind: number[][] = [];
  private roadTiles: Tile[] = [];
  private blockColors: string[][] = [];
  private colLines: number[] = [];
  private rowLines: number[] = [];
  private avenue = -1; // the avenue is two tiles wide: rows avenue and avenue + 1
  private rnd: () => number = Math.random;
  private ctx: CanvasRenderingContext2D | null = null;
  private renderer: Renderer3D | null = null;
  private heights: number[][] = [];
  private camYaw = 0;
  private cam: Vec3 = { x: 0, y: 0, z: 0 };
  private look: Vec3 = { x: 0, y: 0, z: 0 };
  private policeAngles: number[] = [];
  private timer: ReturnType<typeof setInterval> | null = null;
  private raf = 0;
  private lastRaf = 0;
  private last = 0;
  private steerVal = 0;
  private stun = 0; // seconds the engine stays cut after a crash
  private camReady = false;
  private held: Record<Key, number> = { ArrowUp: 0, ArrowDown: 0, ArrowLeft: 0, ArrowRight: 0, Shift: 0 };
  private kbd: Record<Key, boolean> = { ArrowUp: false, ArrowDown: false, ArrowLeft: false, ArrowRight: false, Shift: false };
  private cameraMode: CameraMode = "chase";
  private viewTarget: ViewKind | null = null;
  private viewRef: object | null = null; // the thing a close-up view is locked on
  private viewAngle = VIEW_ANGLES[0];
  // animation: how far every wheel has rolled, and what moved in the last frame
  private wheelSpin = new Map<string, { spin: number; x: number; y: number }>();
  private lastSwing: number[] = [];
  private lastRotor = new WeakMap<object, number>();
  private animNow = { people: 0, playerWheels: false, rotors: 0 };
  private cars: Car[] = [];
  private carId: number | null = 0;
  private onFoot = false;
  private walkPhase = 0;
  private parkedSpots: { x: number; y: number; angle: number }[] = [];
  private trafficStarts: Tile[] = [];
  private trafficRnd: () => number = Math.random;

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
  private chasing = false;
  private people: Person[] = [];
  private peopleRnd: () => number = Math.random;
  private wanted = 0;
  private arrests = 0;
  private wantedLost = 0;
  private wantedHeat = 0;
  private pursuitLeft = 0; // seconds until the pursuit ends; 0: no pursuit
  private pursuitReason: string | null = null;
  private officers: Officer[] = [];
  private wreckT = 0; // how long the player has sat in a wrecked car with the police on their way
  private lastCarId = 0;
  private hitCars = new Set<number>();
  private hitPeople = new Set<number>();
  private helis: Heli[] = [];
  private heliRnd: () => number = Math.random;
  private stores: Store[] = [];
  private weapon: string | null = null;
  private ammo = 0;
  private shots = 0;
  private hits = 0;
  private lastShot = -1e9; // performance.now() of the last shot
  private tracer: { x1: number; y1: number; x2: number; y2: number; hit: boolean; at: number } | null = null;
  private station: { x: number; y: number; face: number; spawn: Pt } = { x: 0, y: 0, face: 0, spawn: { x: 0, y: 0 } };
  readonly sound = new SoundEngine();

  onRoundEnd: ((score: number) => void) | null = null;

  constructor(seed: number) {
    this.seed = seed;
    this.buildCity();
    this.resetRound();
  }

  // ---------- city ----------
  private buildCity() {
    const r = mulberry32(hashSeed(this.seed, 1));
    const rr = mulberry32(hashSeed(this.seed, 5));
    // Two rivers: one runs north-south, the other east-west.
    const vw = 3, hw = 2;
    const vc0 = 18 + Math.floor(rr() * 18);
    const hr0 = 11 + Math.floor(rr() * 15);
    this.colLines = roadLines(COLS, r, vc0, vw);
    this.rowLines = roadLines(ROWS, r, hr0, hw);
    // One east-west road is an avenue, two tiles wide: the row line nearest the middle of the city that
    // has room for a second row beside it, clear of the east-west river.
    this.avenue = -1;
    for (let i = 1; i + 1 < this.rowLines.length; i++) {
      const a = this.rowLines[i];
      if (this.rowLines[i + 1] - a < 4 || (a + 1 >= hr0 - 1 && a <= hr0 + hw + 1)) continue;
      if (this.avenue < 0 || Math.abs(a + 1 - ROWS / 2) < Math.abs(this.avenue + 1 - ROWS / 2)) this.avenue = a;
    }
    const av2 = this.avenue >= 0 ? this.avenue + 1 : -1;
    const ov = riverOffsets(ROWS, this.rowLines, rr, this.avenue);
    const oh = riverOffsets(COLS, this.colLines, rr);
    const palette = ["#8a6f5a", "#6f7d8c", "#9b8b6e", "#7c6a8a", "#5f7f6c", "#8c5f5f", "#7a8592"];
    this.road = [];
    this.kind = [];
    this.blockColors = [];
    for (let row = 0; row < ROWS; row++) {
      this.road.push([]);
      this.kind.push([]);
      this.blockColors.push([]);
      for (let c = 0; c < COLS; c++) {
        const isRoad = this.colLines.includes(c) || this.rowLines.includes(row) || row === av2;
        const water = (c >= vc0 + ov[row] && c < vc0 + ov[row] + vw) || (row >= hr0 + oh[c] && row < hr0 + oh[c] + hw);
        const k = isRoad ? (water ? K_BRIDGE : K_ROAD) : water ? K_WATER : K_BLOCK;
        this.kind[row].push(k);
        this.road[row].push(isRoad);
        this.blockColors[row].push(palette[Math.floor(r() * palette.length)]);
      }
    }
    // Parks: a few whole blocks without buildings.
    for (let i = 0; i + 1 < this.rowLines.length; i++)
      for (let j = 0; j + 1 < this.colLines.length; j++) {
        if (rr() >= 0.09) continue;
        for (let row = this.rowLines[i] + 1; row < this.rowLines[i + 1]; row++)
          for (let c = this.colLines[j] + 1; c < this.colLines[j + 1]; c++) if (this.kind[row][c] === K_BLOCK) this.kind[row][c] = K_PARK;
      }
    // Close a few road segments between intersections to make the city less regular,
    // while keeping every road tile connected. Bridges always stay open.
    const segs: Tile[][] = [];
    for (let i = 0; i < this.rowLines.length; i++) {
      for (let j = 0; j + 1 < this.colLines.length; j++) {
        const row = this.rowLines[i];
        if (row === 0 || row === ROWS - 1 || row === this.avenue) continue;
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
        for (let row = this.rowLines[i] + 1; row < this.rowLines[i + 1]; row++) if (row !== av2) seg.push({ c, r: row });
        segs.push(seg);
      }
    }
    const open = segs.filter((seg) => seg.length && seg.every((t) => this.kind[t.r][t.c] === K_ROAD));
    const toClose = Math.floor(open.length * 0.1);
    for (let k = 0; k < toClose; k++) {
      const seg = open[Math.floor(r() * open.length)];
      if (!this.road[seg[0].r][seg[0].c]) continue;
      for (const t of seg) this.road[t.r][t.c] = false;
      if (!this.connected()) for (const t of seg) this.road[t.r][t.c] = true;
      else for (const t of seg) this.kind[t.r][t.c] = K_BLOCK;
    }
    this.roadTiles = [];
    for (let row = 0; row < ROWS; row++)
      for (let c = 0; c < COLS; c++) if (this.kind[row][c] === K_ROAD) this.roadTiles.push({ c, r: row });
    this.startTile = { c: 0, r: 0 };
    // Building heights (separate random stream)
    const hr = mulberry32(hashSeed(this.seed, 3));
    this.heights = [];
    for (let row = 0; row < ROWS; row++) {
      this.heights.push([]);
      for (let c = 0; c < COLS; c++) {
        const tall = hr() < 0.18;
        this.heights[row].push(tall ? 70 + hr() * 60 : 18 + hr() * 40);
      }
    }
    // Police start places: road intersections spread over the city, away from the start
    const inter: Tile[] = [];
    for (const row of this.rowLines) for (const c of this.colLines) if (this.road[row][c]) inter.push({ c, r: row });
    const s0 = center(this.startTile);
    const far = inter.filter((t) => Math.hypot(center(t).x - s0.x, center(t).y - s0.y) >= 400);
    this.policePos = [];
    const pool = far.length >= POLICE_COUNT ? far.slice() : inter.slice();
    for (let k = 0; k < POLICE_COUNT && pool.length; k++) {
      let pick = Math.floor(r() * pool.length);
      for (let tries = 0; tries < 30; tries++) {
        const cand = center(pool[pick]);
        if (this.policePos.every((q) => Math.hypot(center(q).x - cand.x, center(q).y - cand.y) >= 500)) break;
        pick = Math.floor(r() * pool.length);
      }
      this.policePos.push(pool.splice(pick, 1)[0]);
    }
    this.placeBuildings();
  }

  // A weapons store or the police station: a building tile with a road on one side; the marker sits on
  // the sidewalk in front of the building, facing the road.
  private placeBuildings() {
    const r = mulberry32(hashSeed(this.seed, 11));
    const s0 = center(this.startTile);
    const fronts: { tile: Tile; dir: number; x: number; y: number; road: Tile }[] = [];
    const dirs: [number, number][] = [[1, 0], [0, 1], [-1, 0], [0, -1]];
    for (let row = 1; row < ROWS - 1; row++)
      for (let c = 1; c < COLS - 1; c++) {
        if (this.kind[row][c] !== K_BLOCK || this.road[row][c]) continue;
        for (let d = 0; d < 4; d++) {
          const [dc, dr] = dirs[d];
          if (this.kind[row + dr][c + dc] !== K_ROAD) continue;
          const cc = center({ c, r: row });
          fronts.push({ tile: { c, r: row }, dir: d, x: cc.x + dc * (TILE / 2 - 3), y: cc.y + dr * (TILE / 2 - 3), road: { c: c + dc, r: row + dr } });
          break;
        }
      }
    // prefer fronts facing east, so a point just east of the marker is on the road
    const east = fronts.filter((f) => f.dir === 0);
    const pool = east.length >= 4 ? east : fronts;
    const taken: Pt[] = [];
    const ok = (f: { x: number; y: number }, minStart: number) =>
      Math.hypot(f.x - s0.x, f.y - s0.y) >= minStart &&
      taken.every((t) => Math.hypot(t.x - f.x, t.y - f.y) >= 500) &&
      this.parkedSpots.every((p) => Math.hypot(p.x - f.x, p.y - f.y) >= 60) &&
      (minStart >= 350 || this.policePos.every((t) => Math.hypot(center(t).x - f.x, center(t).y - f.y) >= 300));
    const pick = (minStart: number) => {
      for (let i = 0; i < 400; i++) {
        const f = pool[Math.floor(r() * pool.length)];
        if (ok(f, minStart)) return f;
      }
      return pool[Math.floor(r() * pool.length)];
    };
    if (!this.parkedSpots.length && !this.trafficStarts.length) this.chooseSpots();
    const st = pick(350);
    taken.push(st);
    const spawn = center(st.road);
    this.station = { x: st.x, y: st.y, face: st.dir * (Math.PI / 2), spawn };
    this.stores = [];
    for (let i = 0; i < 2; i++) {
      const f = pick(300);
      taken.push(f);
      this.stores.push({ kind: "weapons", x: f.x, y: f.y, face: f.dir * (Math.PI / 2), tile: f.tile, cooldown: 0, weapon: WEAPONS[Math.floor(r() * WEAPONS.length)] });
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

  /** Neighbouring road tiles for traffic and walkers: they change sides of the avenue only at crossings. */
  private laneNeighbors(t: Tile): Tile[] {
    const n = this.neighbors(t);
    if (this.avenue < 0 || (t.r !== this.avenue && t.r !== this.avenue + 1) || this.colLines.includes(t.c)) return n;
    const other = t.r === this.avenue ? this.avenue + 1 : this.avenue;
    const keep = n.filter((q) => q.r !== other);
    return keep.length ? keep : n;
  }

  private isRoadAt(px: number, py: number): boolean {
    if (!(px >= 0 && py >= 0 && px < WORLD_W && py < WORLD_H)) return false;
    return this.road[Math.floor(py / TILE)][Math.floor(px / TILE)];
  }

  /** What is at a map point: "road", "bridge", "water" or "block" (buildings, parks, outside the city). */
  terrain(px: number, py: number): Terrain {
    px = Number(px);
    py = Number(py);
    if (!(px >= 0 && py >= 0 && px < WORLD_W && py < WORLD_H)) return "block";
    const k = this.kind[Math.floor(py / TILE)][Math.floor(px / TILE)];
    return k === K_ROAD ? "road" : k === K_BRIDGE ? "bridge" : k === K_WATER ? "water" : "block";
  }

  /** Markers shown on the minimap, in map units. */
  minimap(): { kind: "player" | "police" | "car" | "person" | "helicopter" | "store" | "station"; x: number; y: number }[] {
    this.catchUp();
    return [
      ...this.people.map((p) => ({ kind: "person" as const, x: p.x, y: p.y })),
      ...this.helis.map((h) => ({ kind: "helicopter" as const, x: h.x, y: h.y })),
      ...this.stores.map((s) => ({ kind: "store" as const, x: s.x, y: s.y })),
      { kind: "station" as const, x: this.station.x, y: this.station.y },
      { kind: "player" as const, x: this.x, y: this.y },
      ...this.police.map((p) => ({ kind: "police" as const, x: p.x, y: p.y })),
      ...this.cars.filter((c) => c.id !== this.carId).map((c) => ({ kind: "car" as const, x: c.x, y: c.y })),
    ];
  }

  /** Moves the player to a map point, facing heading (radians), at a standstill. */
  debugTeleport(x: number, y: number, heading: number) {
    this.catchUp();
    const nx = Number(x), ny = Number(y), nh = Number(heading);
    if (!Number.isFinite(nx) || !Number.isFinite(ny)) return;
    this.x = nx;
    this.y = ny;
    this.angle = Number.isFinite(nh) ? nh : this.angle;
    this.speed = 0;
    this.steerVal = 0;
    this.stun = 0;
    this.touching = false;
    this.syncPlayerCar();
    this.camReady = false;
    this.updateCamera(0);
    this.syncSound();
    this.draw();
  }

  /** Picks up the current package, as if the player had driven onto it. */
  debugPickup() {
    this.catchUp();
    if (this.pickup) this.pickUp();
    this.draw();
  }

  private pickUp() {
    this.pickup = null;
    this.pickedAt = this.elapsed;
    this.target = this.randomPoint();
  }

  // ---------- on foot and other cars ----------
  private walkable(px: number, py: number): boolean {
    if (!(px >= 0 && py >= 0 && px < WORLD_W && py < WORLD_H)) return false;
    const c = Math.floor(px / TILE), r = Math.floor(py / TILE);
    const k = this.kind[r][c];
    if (k === K_WATER) return false;
    if (k === K_BLOCK && !this.road[r][c]) {
      // the sidewalk ring around each building is walkable, the building is not
      const lx = px - c * TILE, ly = py - r * TILE;
      if (lx > 4 && lx < TILE - 4 && ly > 4 && ly < TILE - 4) return false;
    }
    return true;
  }

  private footHits(x: number, y: number): boolean {
    for (const [dx, dy] of [[FOOT_R, 0], [-FOOT_R, 0], [0, FOOT_R], [0, -FOOT_R]]) if (!this.walkable(x + dx, y + dy)) return true;
    return false;
  }

  /** Keeps the car the player sits in at the player's position. */
  private syncPlayerCar() {
    if (this.onFoot || this.carId === null) return;
    const car = this.cars[this.carId];
    if (!car) return;
    car.x = this.x;
    car.y = this.y;
    car.angle = this.angle;
    car.bodyAngle = this.angle;
  }

  private toggleCar() {
    if (!this.running) return;
    if (this.onFoot) {
      // at a weapons store: steal a weapon
      const store = this.stores.find((s) => Math.hypot(s.x - this.x, s.y - this.y) <= STORE_DIST);
      if (store && (store.cooldown <= 0 || !this.carInReach())) {
        this.stealWeapon(store);
        return;
      }
    }
    if (!this.onFoot && this.carId !== null) {
      // get out next to the car: the driver's side first, then the other side, then behind or ahead
      const car = this.cars[this.carId];
      car.mode = "parked";
      car.v = 0;
      car.next = car.prev = null;
      const ca = Math.cos(this.angle), sa = Math.sin(this.angle);
      let spot = { x: this.x, y: this.y };
      for (const [f, l] of [[0, -14], [0, 14], [0, -20], [0, 20], [-20, 0], [20, 0], [0, -28], [0, 28]]) {
        const px = this.x + f * ca - l * sa, py = this.y + f * sa + l * ca;
        if (!this.footHits(px, py)) {
          spot = { x: px, y: py };
          break;
        }
      }
      this.x = spot.x;
      this.y = spot.y;
      this.onFoot = true;
      this.carId = null;
      this.speed = 0;
      this.steerVal = 0;
      this.touching = false;
      return;
    }
    // get into the nearest free car in reach (taking one that is not yours steals it)
    const best = this.carInReach();
    if (!best) return;
    if (best.id !== 0) this.raiseWanted(1); // any car but the player's own is stolen
    best.mode = "player";
    best.v = 0;
    best.next = best.prev = null;
    this.onFoot = false;
    this.carId = best.id;
    this.lastCarId = best.id;
    this.x = best.x;
    this.y = best.y;
    this.angle = best.bodyAngle;
    this.speed = 0;
    this.steerVal = 0;
    this.touching = false;
    this.syncPlayerCar();
  }

  /** The nearest free car the player on foot can get into, if any. */
  private carInReach(): Car | null {
    let best: Car | null = null;
    let bd = ENTER_DIST;
    for (const c of this.cars) {
      if (c.mode === "player") continue;
      const d = Math.hypot(c.x - this.x, c.y - this.y);
      if (d <= bd) {
        bd = d;
        best = c;
      }
    }
    return best;
  }

  /** What the player can do right now, as on-screen prompts. */
  private prompts(): string[] {
    if (!this.running) return [];
    const out: string[] = [];
    if (!this.onFoot) out.push("Press E to get out");
    else {
      const store = this.stores.find((s) => Math.hypot(s.x - this.x, s.y - this.y) <= STORE_DIST);
      if (store && store.cooldown <= 0) out.push(`Press E to take the ${store.weapon}`);
      else if (this.carInReach()) out.push("Press E to get in");
    }
    if (this.weapon && this.ammo > 0) out.push("Press F to fire");
    return out;
  }

  /**
   * Fires the held weapon straight ahead: one round, a higher wanted level, and a hit on the first car,
   * police car or person within range and within a narrow cone around the player's heading.
   */
  private fire() {
    if (!this.running || !this.weapon || this.ammo <= 0) return;
    const now = performance.now();
    if (now - this.lastShot < SHOT_GAP * 1000) return;
    this.lastShot = now;
    this.ammo--;
    this.shots++;
    const mine = !this.onFoot && this.carId !== null ? this.cars[this.carId] : null;
    let bd = SHOT_RANGE;
    let hit: { kind: "car"; car: Car } | { kind: "police"; p: Police } | { kind: "person"; p: Person } | null = null;
    const aimed = (x: number, y: number): number => {
      const dx = x - this.x, dy = y - this.y;
      const d = Math.hypot(dx, dy);
      if (d > SHOT_RANGE || d < 1e-6) return Infinity;
      const da = Math.atan2(dy, dx) - this.angle;
      return Math.abs(Math.atan2(Math.sin(da), Math.cos(da))) <= SHOT_CONE ? d : Infinity;
    };
    for (const c of this.cars) {
      if (c === mine) continue;
      const d = aimed(c.x, c.y);
      if (d < bd) { bd = d; hit = { kind: "car", car: c }; }
    }
    for (const p of this.police) {
      const d = aimed(p.x, p.y);
      if (d < bd) { bd = d; hit = { kind: "police", p }; }
    }
    for (const p of this.people) {
      const d = aimed(p.x, p.y);
      if (d < bd) { bd = d; hit = { kind: "person", p }; }
    }
    const ca = Math.cos(this.angle), sa = Math.sin(this.angle);
    const muzzle = this.onFoot ? 4 : CAR_LEN / 2 + 1;
    let ex = this.x + ca * SHOT_RANGE, ey = this.y + sa * SHOT_RANGE;
    let text = `Shot fired: ${this.ammo} left`;
    if (hit) {
      this.hits++;
      if (hit.kind === "car") {
        const c = hit.car;
        ex = c.x; ey = c.y;
        c.damage = Math.min(MAX_DAMAGE, c.damage + 20);
        // the driver pulls over and stops
        if (c.mode === "driving") {
          c.mode = "parked";
          c.v = 0;
          c.next = c.prev = null;
        }
        text = "Hit a car";
      } else if (hit.kind === "police") {
        const q = hit.p;
        ex = q.x; ey = q.y;
        q.v = 0;
        if (!q.disabled) {
          q.hits++;
          q.stall = SHOT_STALL;
          if (q.hits >= POLICE_HITS) {
            q.disabled = true;
            q.next = null;
            this.officers = this.officers.filter((o) => o.car !== q);
          }
        }
        text = q.disabled ? "Police car disabled" : `Police car hit (${q.hits}/${POLICE_HITS})`;
      } else {
        const q = hit.p;
        ex = q.x; ey = q.y;
        this.scare(q);
        text = "They run for it";
      }
    }
    // everyone nearby runs from the noise
    for (const q of this.people) if (Math.hypot(q.x - this.x, q.y - this.y) < 130) this.scare(q);
    this.tracer = { x1: this.x + ca * muzzle, y1: this.y + sa * muzzle, x2: ex, y2: ey, hit: !!hit, at: now };
    this.lastBonus = { text, t: 1.2 };
    this.sound.shot();
    // shooting is an offence: the wanted level goes up by one, and a pursuit starts
    const w = this.wanted;
    this.offence("shots fired");
    this.raiseWanted(w + 1);
  }

  /** A person runs away (turning round if they were walking towards the player). */
  private scare(p: Person) {
    p.stun = 0;
    p.flee = Math.max(p.flee || 0, FLEE_SECONDS);
    if (!p.next || !p.prev) return;
    const tc = center(p.next);
    const towards = (tc.x - p.bx) * (this.x - p.x) + (tc.y - p.by) * (this.y - p.y) > 0;
    if (towards) {
      const n = p.next;
      p.next = p.prev;
      p.prev = n;
    }
  }

  private stealWeapon(store: Store) {
    if (store.cooldown > 0) {
      this.lastBonus = { text: "The store is empty for now", t: 1.5 };
      return;
    }
    this.weapon = store.weapon;
    this.ammo = AMMO[store.weapon] ?? 6;
    store.cooldown = STORE_COOLDOWN;
    store.weapon = WEAPONS[Math.floor(this.peopleRnd() * WEAPONS.length)];
    this.raiseWanted(2);
    this.lastBonus = { text: `Stole a ${this.weapon}!`, t: 2 };
  }

  /** Raises the wanted level to at least n. */
  private raiseWanted(n: number) {
    if (n > this.wanted) {
      this.wanted = Math.min(MAX_WANTED, n);
      this.wantedLost = 0;
      this.wantedHeat = 0;
    }
  }

  /** A traffic offence: starts a pursuit, or starts the clock of the running one again. */
  private offence(reason: string) {
    if (!this.running || this.grace > 0) return;
    this.pursuitLeft = PURSUIT_SECONDS;
    this.pursuitReason = reason;
    this.raiseWanted(1);
  }

  private endPursuit() {
    this.pursuitLeft = 0;
    this.pursuitReason = null;
    this.officers = [];
    this.wreckT = 0;
  }

  /** Wrecks the player's car (the one they sit in, or the one they last drove) where it stands. */
  debugCrash() {
    this.catchUp();
    const car = this.cars[!this.onFoot && this.carId !== null ? this.carId : this.lastCarId];
    if (!car) return;
    car.damage = MAX_DAMAGE;
    if (!this.onFoot) {
      this.speed = 0;
      this.lastBonus = { text: "Car wrecked! The police are coming", t: 4 };
    }
    this.syncSound();
    this.draw();
  }

  /** Sets the wanted level (0 to 5). */
  debugWanted(n: number) {
    this.catchUp();
    const v = Math.round(Number(n));
    if (!Number.isFinite(v)) return;
    this.wanted = Math.max(0, Math.min(MAX_WANTED, v));
    this.wantedLost = 0;
    this.wantedHeat = 0;
    if (this.wanted === 0) this.endPursuit();
    this.syncSound();
    this.draw();
  }

  // ---------- people ----------
  private placePeople() {
    const r = mulberry32(hashSeed(this.seed, 12));
    this.peopleRnd = mulberry32(hashSeed(this.seed, 13));
    const s0 = center(this.startTile);
    const pool = this.roadTiles.filter((t) => Math.hypot(center(t).x - s0.x, center(t).y - s0.y) > 80);
    this.people = [];
    for (let i = 0; i < PEOPLE_COUNT; i++) {
      const t = pool[Math.floor(r() * pool.length)];
      const c = center(t);
      const ox = (r() < 0.5 ? -1 : 1) * 15, oy = (r() < 0.5 ? -1 : 1) * 15;
      this.people.push({
        x: c.x + ox, y: c.y + oy, bx: c.x, by: c.y, ox, oy, next: null, prev: null,
        v: PERSON_SPEED_MIN + r() * (PERSON_SPEED_MAX - PERSON_SPEED_MIN), angle: 0, phase: r() * 6, color: PERSON_COLORS[i % PERSON_COLORS.length],
      });
    }
  }

  // People walk along the edges of the streets (a fixed offset from the road's middle), turning at corners.
  private movePeople(dt: number) {
    for (const p of this.people) {
      if (p.stun && p.stun > 0) {
        // knocked by a car: stands dazed for a moment
        p.stun -= dt;
        continue;
      }
      const fleeing = !!p.flee && p.flee > 0;
      if (fleeing) p.flee! -= dt;
      const pv = fleeing ? p.v * 3.4 : p.v;
      let remaining = pv * dt;
      const ox = p.x, oy = p.y;
      for (let guard = 0; guard < 3 && remaining > 0; guard++) {
        if (!p.next) {
          const cur: Tile = { c: Math.floor(p.bx / TILE), r: Math.floor(p.by / TILE) };
          const opts = this.laneNeighbors(cur).filter((n) => this.kind[n.r][n.c] === K_ROAD || this.kind[n.r][n.c] === K_BRIDGE);
          const fwd = opts.filter((n) => !p.prev || n.c !== p.prev.c || n.r !== p.prev.r);
          const pool = fwd.length ? fwd : opts;
          if (!pool.length) break;
          p.prev = cur;
          p.next = pool[Math.floor(this.peopleRnd() * pool.length)];
        }
        const tc = center(p.next);
        const dx = tc.x - p.bx, dy = tc.y - p.by;
        const len = Math.hypot(dx, dy);
        if (len <= remaining) {
          p.bx = tc.x;
          p.by = tc.y;
          remaining -= len;
          p.next = null;
        } else {
          p.bx += (dx / len) * remaining;
          p.by += (dy / len) * remaining;
          remaining = 0;
        }
      }
      // along the avenue people keep to its outer kerb, drifting across to it instead of walking down the middle
      if (this.avenue >= 0 && p.next && p.prev && p.next.r === p.prev.r && (p.next.r === this.avenue || p.next.r === this.avenue + 1)) {
        const wantOy = p.next.r === this.avenue ? -15 : 15;
        const d = wantOy - p.oy, m = 20 * dt;
        p.oy += Math.abs(d) <= m ? d : Math.sign(d) * m;
      }
      p.x = p.bx + p.ox;
      p.y = p.by + p.oy;
      if (Math.hypot(p.x - ox, p.y - oy) > 1e-4) {
        const a = Math.atan2(p.y - oy, p.x - ox);
        let d = a - p.angle;
        d = Math.atan2(Math.sin(d), Math.cos(d));
        p.angle += d * (1 - Math.exp(-dt * 10));
        p.phase += (fleeing ? pv * 0.6 : pv) * dt * 0.3;
      }
    }
  }

  // ---------- helicopters ----------
  private heliCount() {
    return this.wanted >= 3 ? this.wanted - 2 : 0;
  }

  private updateHelis(dt: number) {
    const want = this.heliCount();
    const active = this.helis.filter((h) => !h.leaving);
    for (let i = active.length; i < want; i++) {
      // fly in from outside the view, from a random direction
      const a = this.heliRnd() * Math.PI * 2;
      const h: Heli = {
        x: this.x + Math.cos(a) * HELI_SPAWN_DIST, y: this.y + Math.sin(a) * HELI_SPAWN_DIST, z: 150,
        vx: -Math.cos(a) * HELI_SPEED * 0.8, vy: -Math.sin(a) * HELI_SPEED * 0.8,
        angle: a + Math.PI, rotor: 0, orbit: this.heliRnd() * Math.PI * 2, bob: this.heliRnd() * 6, leaving: false,
      };
      this.helis.push(h);
      active.push(h);
    }
    for (let i = want; i < active.length; i++) active[i].leaving = true;
    // the player's velocity: a helicopter circling a moving car has to keep up with it
    const pvx = Math.cos(this.angle) * this.speed, pvy = Math.sin(this.angle) * this.speed;
    let k = 0;
    for (const h of this.helis) {
      h.rotor += dt * 28;
      h.bob += dt * 1.7;
      // the velocity the helicopter wants; it reaches it with limited acceleration, so it banks into
      // turns, overshoots a little and never stops dead or changes direction in an instant
      let wx: number, wy: number, tz: number;
      if (h.leaving) {
        const dx = h.x - this.x, dy = h.y - this.y;
        const l = Math.hypot(dx, dy) || 1;
        wx = (dx / l) * HELI_SPEED;
        wy = (dy / l) * HELI_SPEED;
        tz = 180;
      } else {
        // fly a circle around the player
        h.orbit += dt * HELI_ORBIT_RATE;
        const oa = h.orbit + (k++ * Math.PI * 2) / Math.max(1, want);
        const tx = this.x + Math.cos(oa) * HELI_ORBIT, ty = this.y + Math.sin(oa) * HELI_ORBIT;
        wx = pvx - Math.sin(oa) * HELI_ORBIT * HELI_ORBIT_RATE + (tx - h.x) * 1.5;
        wy = pvy + Math.cos(oa) * HELI_ORBIT * HELI_ORBIT_RATE + (ty - h.y) * 1.5;
        const wl = Math.hypot(wx, wy);
        if (wl > HELI_SPEED) { wx *= HELI_SPEED / wl; wy *= HELI_SPEED / wl; }
        tz = 70;
      }
      const ax = wx - h.vx, ay = wy - h.vy;
      const al = Math.hypot(ax, ay), am = HELI_ACCEL * dt;
      if (al <= am) { h.vx = wx; h.vy = wy; } else { h.vx += (ax / al) * am; h.vy += (ay / al) * am; }
      h.x += h.vx * dt;
      h.y += h.vy * dt;
      const sp = Math.hypot(h.vx, h.vy);
      if (sp > 5) {
        // the nose swings round to the direction of flight, faster the faster it flies
        let d = Math.atan2(h.vy, h.vx) - h.angle;
        d = Math.atan2(Math.sin(d), Math.cos(d));
        h.angle += d * (1 - Math.exp(-dt * Math.min(4, 1 + sp / 40)));
      }
      h.z += (tz + Math.sin(h.bob) * 1.6 - h.z) * (1 - Math.exp(-dt * 1.2));
    }
    this.helis = this.helis.filter((h) => !h.leaving || Math.hypot(h.x - this.x, h.y - this.y) < 1100);
  }

  private updateWanted(dt: number) {
    for (const s of this.stores) if (s.cooldown > 0) s.cooldown -= dt;
    if (this.wanted <= 0) return;
    const near = this.police.reduce((m, p) => (p.disabled ? m : Math.min(m, Math.hypot(p.x - this.x, p.y - this.y))), Infinity);
    if (near > WANTED_SEEN_DIST) {
      this.wantedHeat = 0;
      this.wantedLost += dt;
      if (this.wantedLost >= WANTED_DECAY_SECONDS) {
        if (this.wanted > 1 || this.pursuitLeft <= 0) this.wanted--; // a pursuit keeps it at 1 or more
        this.wantedLost = 0;
      }
    } else {
      this.wantedLost = 0;
      // fleeing from a police car close behind makes things worse
      if (near < 250 && Math.abs(this.speed) > 60 && this.wanted < MAX_WANTED) {
        this.wantedHeat += dt;
        if (this.wantedHeat >= WANTED_HEAT_SECONDS) {
          this.wanted++;
          this.wantedHeat = 0;
        }
      }
    }
  }

  /** The police reach the player while they are wanted and on foot or nearly stopped. */
  private arrest() {
    if (!this.running) return;
    this.lives = Math.max(0, this.lives - 1);
    this.arrests++;
    this.wanted = 0;
    this.wantedLost = 0;
    this.wantedHeat = 0;
    this.weapon = null;
    this.ammo = 0;
    this.helis = [];
    this.endPursuit();
    // start again at the police station, in the car the player drove (repaired)
    const car = this.cars[!this.onFoot && this.carId !== null ? this.carId : this.lastCarId] || this.cars[0];
    this.x = this.station.spawn.x;
    this.y = this.station.spawn.y;
    const f = this.station.face;
    // along the street in front of the station
    this.angle = [f + Math.PI / 2, f - Math.PI / 2, f].find((a) => !this.carHits(this.x + Math.cos(a) * 30, this.y + Math.sin(a) * 30, a)) ?? f;
    if (car) {
      car.mode = "player";
      car.v = 0;
      car.next = car.prev = null;
      car.kx = car.ky = 0;
      car.damage = 0;
      this.onFoot = false;
      this.carId = car.id;
      this.lastCarId = car.id;
    } else {
      this.onFoot = true;
      this.carId = null;
    }
    this.syncPlayerCar();
    this.stun = 0;
    this.speed = 0;
    this.steerVal = 0;
    this.touching = false;
    this.resetPolice();
    this.chasing = false;
    this.grace = ARREST_GRACE;
    this.flash = 0.8;
    this.lastBonus = { text: "ARRESTED! -1 life", t: 2.5 };
    this.camReady = false;
    this.updateCamera(0);
    if (this.lives <= 0) this.endRound();
    else this.draw();
  }

  private toggleCamera() {
    // C leaves a close-up view for the chase view; otherwise it switches chase <-> first person
    this.cameraMode = this.cameraMode === "chase" ? "first" : "chase";
    this.viewTarget = null;
    this.viewRef = null;
    // a camera cut: the new view starts in place
    this.camReady = false;
    this.updateCamera(0);
  }

  private action(a: Action) {
    this.catchUp();
    if (a === "e") this.toggleCar();
    else if (a === "f") this.fire();
    else this.toggleCamera();
    this.syncSound();
    this.draw();
  }

  private placeCars() {
    const s = center(this.startTile);
    this.cars = [{ id: 0, x: s.x, y: s.y, angle: 0, bodyAngle: 0, mode: "player", color: "#dc3824", v: 0, next: null, prev: null, damage: 0 }];
    let id = 1;
    for (const p of this.parkedSpots)
      this.cars.push({ id, x: p.x, y: p.y, angle: p.angle, bodyAngle: p.angle, mode: "parked", color: CAR_COLORS[id % CAR_COLORS.length], v: 0, next: null, prev: null, damage: 0 }), id++;
    for (const t of this.trafficStarts) {
      const c = center(t);
      this.cars.push({ id, x: c.x, y: c.y, angle: 0, bodyAngle: 0, mode: "driving", color: CAR_COLORS[(id * 3) % CAR_COLORS.length], v: 0, next: null, prev: null, damage: 0 });
      id++;
    }
    this.trafficRnd = mulberry32(hashSeed(this.seed, 8));
    this.carId = 0;
    this.onFoot = false;
  }

  private chooseSpots() {
    // parked cars stand at the kerb of straight road tiles; traffic starts at other road tiles
    const r = mulberry32(hashSeed(this.seed, 7));
    const s0 = center(this.startTile);
    const straight = this.roadTiles.filter((t) => {
      const n = this.neighbors(t);
      const p = center(t);
      return n.length === 2 && (n[0].c === n[1].c || n[0].r === n[1].r) && Math.hypot(p.x - s0.x, p.y - s0.y) > 140;
    });
    this.parkedSpots = [];
    this.trafficStarts = [];
    const used = new Set<number>();
    const pick = (pool: Tile[]) => {
      for (let i = 0; i < 50 && pool.length; i++) {
        const t = pool[Math.floor(r() * pool.length)];
        const k = t.r * COLS + t.c;
        if (used.has(k)) continue;
        used.add(k);
        return t;
      }
      return null;
    };
    for (let i = 0; i < PARKED_COUNT; i++) {
      const t = pick(straight);
      if (!t) break;
      const n = this.neighbors(t);
      const horiz = n[0].r === t.r;
      const side = r() < 0.5 ? -1 : 1;
      const c = center(t);
      this.parkedSpots.push(horiz ? { x: c.x, y: c.y + side * 12, angle: r() < 0.5 ? 0 : Math.PI } : { x: c.x + side * 12, y: c.y, angle: r() < 0.5 ? Math.PI / 2 : -Math.PI / 2 });
    }
    const far = this.roadTiles.filter((t) => Math.hypot(center(t).x - s0.x, center(t).y - s0.y) > 200 && !this.policePos.some((q) => Math.abs(q.c - t.c) + Math.abs(q.r - t.r) <= 1));
    for (let i = 0; i < TRAFFIC_COUNT; i++) {
      const t = pick(far);
      if (t) this.trafficStarts.push(t);
    }
  }

  private moveTraffic(dt: number) {
    for (const c of this.cars) {
      if (c.kx || c.ky) {
        // shoved by the player's car: slides on and comes to rest
        const nx = c.x + (c.kx || 0) * dt, ny = c.y + (c.ky || 0) * dt;
        const k = Math.exp(-dt * 4);
        if (c.mode !== "player" && [[6, 0], [-6, 0], [0, 6], [0, -6]].every(([ox, oy]) => this.isRoadAt(nx + ox, ny + oy))) {
          c.x = nx;
          c.y = ny;
          c.kx = (c.kx || 0) * k;
          c.ky = (c.ky || 0) * k;
          if (Math.hypot(c.kx, c.ky) < 6) c.kx = c.ky = 0;
        } else c.kx = c.ky = 0;
        c.next = null;
        c.v = 0;
        continue;
      }
      if (c.mode !== "driving") continue;
      const dv = TRAFFIC_SPEED - c.v;
      c.v += Math.abs(dv) <= 120 * dt ? dv : Math.sign(dv) * 120 * dt;
      let remaining = c.v * dt;
      const ox = c.x, oy = c.y;
      for (let guard = 0; guard < 4 && remaining > 0; guard++) {
        if (!c.next) {
          const cur: Tile = { c: Math.floor(c.x / TILE), r: Math.floor(c.y / TILE) };
          const cc = center(cur);
          if (Math.hypot(cc.x - c.x, cc.y - c.y) > 0.5) c.next = cur;
          else {
            const opts = this.laneNeighbors(cur);
            // not through a crossing where a police car stands
            const free = opts.filter((n) => !this.police.some((q) => q.v < 1 && Math.hypot(q.x - (n.c + 0.5) * TILE, q.y - (n.r + 0.5) * TILE) < TILE * 0.8));
            const fwd = free.filter((n) => !c.prev || n.c !== c.prev.c || n.r !== c.prev.r);
            const pool = fwd.length ? fwd : free.length ? free : opts;
            if (!pool.length) break;
            c.prev = cur;
            c.next = pool[Math.floor(this.trafficRnd() * pool.length)];
          }
        }
        const tc = center(c.next);
        const dx = tc.x - c.x, dy = tc.y - c.y;
        const len = Math.hypot(dx, dy);
        if (len <= remaining) {
          c.x = tc.x;
          c.y = tc.y;
          remaining -= len;
          c.next = null;
        } else {
          c.x += (dx / len) * remaining;
          c.y += (dy / len) * remaining;
          remaining = 0;
        }
      }
      if (Math.hypot(c.x - ox, c.y - oy) > 1e-3) {
        c.angle = Math.atan2(c.y - oy, c.x - ox);
        let d = c.angle - c.bodyAngle;
        d = Math.atan2(Math.sin(d), Math.cos(d));
        c.bodyAngle += d * (1 - Math.exp(-dt * 12));
      }
    }
  }

  private updateFoot(dt: number) {
    const up = this.isDown("ArrowUp"), down = this.isDown("ArrowDown");
    const run = this.isDown("Shift");
    const want = up && !down ? (run ? RUN_SPEED : WALK_SPEED) : down && !up ? -BACK_WALK_SPEED * (run ? 1.5 : 1) : 0;
    const dv = want - this.speed;
    this.speed += Math.abs(dv) <= FOOT_ACCEL * dt ? dv : Math.sign(dv) * FOOT_ACCEL * dt;
    const steerIn = (this.isDown("ArrowRight") ? 1 : 0) - (this.isDown("ArrowLeft") ? 1 : 0);
    const ds = steerIn - this.steerVal;
    const maxDs = STEER_RAMP * 1.5 * dt;
    this.steerVal += Math.abs(ds) <= maxDs ? ds : Math.sign(ds) * maxDs;
    this.angle += this.steerVal * FOOT_TURN * dt;
    if (this.speed !== 0) {
      const mx = Math.cos(this.angle) * this.speed * dt, my = Math.sin(this.angle) * this.speed * dt;
      // slide along walls instead of sticking to them
      if (!this.footHits(this.x + mx, this.y + my)) {
        this.x += mx;
        this.y += my;
      } else if (!this.footHits(this.x + mx, this.y)) this.x += mx;
      else if (!this.footHits(this.x, this.y + my)) this.y += my;
      this.walkPhase += (5 + Math.abs(this.speed) * 0.075) * dt;
    }
  }

  world() {
    return { width: WORLD_W, height: WORLD_H };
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
    if (!this.parkedSpots.length && !this.trafficStarts.length) this.chooseSpots();
    this.placeCars();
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
    this.chasing = false;
    this.flash = 0;
    this.lastBonus = null;
    this.wanted = 0;
    this.arrests = 0;
    this.wantedLost = 0;
    this.wantedHeat = 0;
    this.endPursuit();
    this.lastCarId = 0;
    this.hitCars.clear();
    this.hitPeople.clear();
    this.helis = [];
    this.heliRnd = mulberry32(hashSeed(this.seed, 14));
    this.weapon = null;
    this.ammo = 0;
    this.shots = 0;
    this.hits = 0;
    this.tracer = null;
    for (const st of this.stores) st.cooldown = 0;
    this.placePeople();
    this.target = null;
    this.pickup = this.randomPoint();
    this.resetPolice();
    this.steerVal = 0;
    this.stun = 0;
    this.camYaw = this.angle;
    this.camReady = false;
    this.updateCamera(0);
  }

  // Camera follows behind and above the car, turning smoothly with it.
  // Exponential smoothing that does not depend on the frame rate.
  private updateCamera(dt: number) {
    let d = this.angle - this.camYaw;
    d = Math.atan2(Math.sin(d), Math.cos(d));
    const instant = !this.camReady || dt <= 0;
    this.camYaw += instant ? d : d * (1 - Math.exp(-dt * CAM_TURN));
    if (this.cameraMode === "view" && this.viewTarget) {
      this.viewCamera(this.viewTarget);
      this.camReady = true;
      return;
    }
    if (this.cameraMode === "first") {
      // first person: from the driver's seat (or the walker's eyes), fixed to the player
      const ca = Math.cos(this.angle), sa = Math.sin(this.angle);
      this.camYaw = this.angle;
      const f = this.onFoot ? 1.2 : -1.5, l = this.onFoot ? 0 : -2, z = this.onFoot ? 8.9 : 7.2;
      this.cam = { x: this.x + f * ca - l * sa, y: this.y + f * sa + l * ca, z };
      this.look = { x: this.x + ca * 120 - l * sa, y: this.y + sa * 120 + l * ca, z: z - 4 };
      this.camReady = true;
      return;
    }
    const cx = Math.cos(this.camYaw), cy = Math.sin(this.camYaw);
    const BACK = this.onFoot ? 38 : 66, UP = this.onFoot ? 25 : 46, AHEAD = this.onFoot ? 22 : 42;
    // where a building stands between the camera and the player, the camera comes in closer
    let f = 1;
    for (let i = 1; i <= 12; i++) {
      const k = i / 12;
      if (this.buildingAt(this.x - cx * BACK * k, this.y - cy * BACK * k, UP * k)) {
        f = Math.max(0.3, (i - 1) / 12);
        break;
      }
    }
    const want = { x: this.x - cx * BACK * f, y: this.y - cy * BACK * f, z: UP * f };
    const wantLook = { x: this.x + cx * AHEAD, y: this.y + cy * AHEAD, z: this.onFoot ? 5 : 3 };
    if (instant) {
      this.cam = want;
      this.look = wantLook;
      this.camReady = true;
      return;
    }
    const k = 1 - Math.exp(-dt * CAM_FOLLOW);
    this.cam = {
      x: this.cam.x + (want.x - this.cam.x) * k,
      y: this.cam.y + (want.y - this.cam.y) * k,
      z: this.cam.z + (want.z - this.cam.z) * k,
    };
    this.look = {
      x: this.look.x + (wantLook.x - this.look.x) * k,
      y: this.look.y + (wantLook.y - this.look.y) * k,
      z: this.look.z + (wantLook.z - this.look.z) * k,
    };
  }

  /** The height of the ground a walker stands on: sidewalks and parks are a step above the street. */
  private groundZ(x: number, y: number): number {
    const c = Math.floor(x / TILE), r = Math.floor(y / TILE);
    if (c < 0 || r < 0 || c >= COLS || r >= ROWS) return 0;
    const k = this.kind[r][c];
    return k === K_BLOCK ? 1.2 : k === K_PARK ? 1 : 0;
  }

  /** True where a building fills the point (x, y) at height z. */
  private buildingAt(x: number, y: number, z: number): boolean {
    const c = Math.floor(x / TILE), r = Math.floor(y / TILE);
    if (c < 0 || r < 0 || c >= COLS || r >= ROWS || this.kind[r][c] !== K_BLOCK) return false;
    const lx = x - c * TILE, ly = y - r * TILE;
    if (lx < 2 || ly < 2 || lx > TILE - 2 || ly > TILE - 2) return false;
    return (this.heights[r]?.[c] ?? 0) + 4 > z;
  }

  /** The nearest thing of a kind to the player, for a close-up view. */
  private pickViewRef(kind: ViewKind): object | null {
    const near = <T extends { x: number; y: number }>(list: T[]): T | null => {
      let best: T | null = null, bd = Infinity;
      for (const o of list) {
        const d = Math.hypot(o.x - this.x, o.y - this.y);
        if (d < bd) { bd = d; best = o; }
      }
      return best;
    };
    if (kind === "person") return near(this.people);
    if (kind === "car") return near(this.cars.filter((c) => this.onFoot || c.id !== this.carId));
    if (kind === "police") return near(this.police);
    if (kind === "helicopter") return near(this.helis);
    return null;
  }

  /** Close-up cameras: three-quarter views of the nearest person, car, police car, helicopter or the player; or a view across the city. */
  private viewCamera(kind: ViewKind) {
    if (kind === "city") {
      // from high above the player, looking across the city towards its far side, the horizon in the upper part of the frame
      let dx = WORLD_W / 2 - this.x, dy = WORLD_H / 2 - this.y;
      if (Math.hypot(dx, dy) < 250) { dx = 1; dy = 0.35; }
      const l = Math.hypot(dx, dy);
      dx /= l; dy /= l;
      this.cam = { x: this.x - dx * 150, y: this.y - dy * 150, z: 215 };
      this.look = { x: this.x + dx * 420, y: this.y + dy * 420, z: 60 };
      return;
    }
    let ref = this.viewRef;
    const alive =
      kind === "person" ? this.people.includes(ref as Person)
      : kind === "car" ? this.cars.includes(ref as Car) && (this.onFoot || (ref as Car).id !== this.carId)
      : kind === "police" ? this.police.includes(ref as Police)
      : kind === "helicopter" ? this.helis.includes(ref as Heli)
      : true;
    if (!alive) ref = this.viewRef = this.pickViewRef(kind);
    // the subject: where it is, which way it faces, and how close the camera comes
    let sx = this.x, sy = this.y, sz = 0, sa = this.angle, dist = 27, up = 9.5, lookZ = 4;
    const personShot = () => { dist = 15.5; up = 7.6; lookZ = 5.1; };
    if (kind === "person" && ref) {
      const p = ref as Person;
      sx = p.x; sy = p.y; sa = p.angle;
      personShot();
    } else if (kind === "car" && ref) {
      const c = ref as Car;
      sx = c.x; sy = c.y; sa = c.bodyAngle;
    } else if (kind === "police" && ref) {
      const p = ref as Police;
      sx = p.x; sy = p.y; sa = this.policeAngles[this.police.indexOf(p)] || 0;
    } else if (kind === "helicopter") {
      const h = ref as Heli | null;
      // with no helicopter in the air, the view waits where one would hover
      if (h) { sx = h.x; sy = h.y; sz = h.z; sa = h.angle; } else sz = 70;
      dist = 44; up = 9; lookZ = 5.5;
    } else if (this.onFoot) personShot();
    const clear = (a: number) => {
      if (sz > 0) return true;
      for (const k of [1, 0.66, 0.33]) if (this.terrain(sx + Math.cos(sa + a) * dist * k, sy + Math.sin(sa + a) * dist * k) === "block") return false;
      return true;
    };
    if (!clear(this.viewAngle)) this.viewAngle = VIEW_ANGLES.find(clear) ?? this.viewAngle;
    const a = sa + this.viewAngle;
    this.cam = { x: sx + Math.cos(a) * dist, y: sy + Math.sin(a) * dist, z: sz + up };
    this.look = { x: sx, y: sy, z: sz + lookZ };
  }

  /** Frames the nearest thing of a kind close up (or the city); null returns to the chase view. */
  debugView(kind: unknown) {
    this.catchUp();
    if (kind === null || kind === undefined) {
      this.cameraMode = "chase";
      this.viewTarget = null;
      this.viewRef = null;
    } else if (typeof kind === "string" && VIEW_KINDS.includes(kind as ViewKind)) {
      this.cameraMode = "view";
      this.viewTarget = kind as ViewKind;
      this.viewRef = this.pickViewRef(this.viewTarget);
      this.viewAngle = VIEW_ANGLES[0];
    } else return;
    this.camReady = false;
    this.updateCamera(0);
    this.draw();
  }

  /** Moves the models' animations on by one frame and notes what moved. */
  private updateAnim() {
    const seen = new Set<string>();
    const roll = (key: string, x: number, y: number, heading: number): number => {
      seen.add(key);
      let e = this.wheelSpin.get(key);
      if (!e) {
        e = { spin: 0, x, y };
        this.wheelSpin.set(key, e);
      }
      const dx = x - e.x, dy = y - e.y;
      e.x = x;
      e.y = y;
      if (Math.hypot(dx, dy) > 40) return 0; // moved by a reset or a teleport, not by driving
      const d = dx * Math.cos(heading) + dy * Math.sin(heading);
      e.spin = (e.spin + d / WHEEL_R) % (Math.PI * 2000);
      return d;
    };
    let playerWheels = false;
    for (const c of this.cars) {
      const mine = !this.onFoot && c.id === this.carId;
      const d = mine ? roll("c" + c.id, this.x, this.y, this.angle) : roll("c" + c.id, c.x, c.y, c.bodyAngle);
      if (mine && Math.abs(d) > 1e-6) playerWheels = true;
    }
    this.police.forEach((p, i) => roll("p" + i, p.x, p.y, this.policeAngles[i] || 0));
    for (const k of [...this.wheelSpin.keys()]) if (!seen.has(k)) this.wheelSpin.delete(k);
    // people: whose arms and legs are at a different angle than a frame ago
    let people = 0;
    this.people.forEach((p, i) => {
      const swing = Math.sin(p.phase);
      if (this.lastSwing[i] !== undefined && Math.abs(swing - this.lastSwing[i]) > 1e-7) people++;
      this.lastSwing[i] = swing;
    });
    this.lastSwing.length = this.people.length;
    let rotors = 0;
    for (const h of this.helis) {
      const before = this.lastRotor.get(h);
      if (before !== undefined && before !== h.rotor) rotors++;
      this.lastRotor.set(h, h.rotor);
    }
    this.animNow = { people, playerWheels, rotors };
  }

  private spinOf(key: string): number {
    return this.wheelSpin.get(key)?.spin ?? 0;
  }

  /** What the scene is made of and what moved in the last frame. */
  sceneStats(): SceneStats {
    this.catchUp();
    const r = this.renderer?.stats;
    return {
      people: { count: this.people.length, minParts: r ? r.people.minParts : 0, animatedNow: this.animNow.people },
      cars: {
        count: r ? r.cars.count : 0,
        minWheels: r ? r.cars.minWheels : 0,
        playerWheelsSpinning: this.animNow.playerWheels,
        minHeadlights: r ? r.cars.minHeadlights : 0,
        minTaillights: r ? r.cars.minTaillights : 0,
      },
      police: { count: this.police.length, lightbars: r ? r.police.lightbars : 0 },
      helicopters: { count: this.helis.length, rotorsSpinning: this.animNow.rotors },
      lights: r ? r.lights : 0,
      shadows: r ? r.shadows : false,
      textures: r ? r.textures : 0,
      sky: r ? r.sky : false,
      triangles: r ? r.triangles : 0,
    };
  }

  private resetPolice() {
    this.police = this.policePos.map((t) => ({ ...center(t), home: t, next: null, v: 0, a: 0, hits: 0, disabled: false, stall: 0 }));
    this.policeAngles = this.police.map(() => 0);
  }

  private randomPoint(): Pt {
    // Far enough to need a drive, near enough to reach in a big city.
    for (let i = 0; i < 400; i++) {
      const t = this.roadTiles[Math.floor(this.rnd() * this.roadTiles.length)];
      const p = center(t);
      const d = Math.hypot(p.x - this.x, p.y - this.y);
      if (d >= 240 && d <= 1000) return p;
    }
    return center(this.roadTiles[Math.floor(this.rnd() * this.roadTiles.length)]);
  }

  start() {
    this.sound.unlock();
    this.resetRound();
    this.started = true;
    this.running = true;
    this.over = false;
    for (const k of KEYS) this.held[k] = 0;
    this.last = performance.now();
    this.camReady = false;
    this.updateCamera(0);
    this.draw();
  }

  finish() {
    if (!this.running) return;
    this.endRound();
  }

  private endRound() {
    this.endPursuit();
    this.running = false;
    this.over = true;
    this.speed = 0;
    this.chasing = false;
    this.sound.silence();
    this.draw();
    const cb = this.onRoundEnd;
    if (cb) cb(this.score);
  }

  catchPlayer() {
    if (!this.running) return;
    // a moving car caught during a pursuit loses a life as in a plain chase; otherwise the wanted are arrested
    const moving = this.pursuitLeft > 0 && !this.onFoot && Math.abs(this.speed) >= ARREST_SPEED;
    if (this.wanted > 0 && !moving) {
      this.arrest();
      return;
    }
    if (moving) {
      this.wanted = 0;
      this.helis.forEach((h) => (h.leaving = true));
      this.endPursuit();
    }
    this.lives = Math.max(0, this.lives - 1);
    this.resetPolice();
    this.chasing = false;
    this.grace = GRACE_SECONDS;
    this.flash = 0.6;
    if (this.lives <= 0) this.endRound();
    else this.draw();
  }

  private static normKey(key: unknown): Key | Action | null {
    if (typeof key !== "string") return null;
    if (KEYS.includes(key as Key)) return key as Key;
    const l = key.toLowerCase();
    if (l === "e" || l === "c" || l === "f") return l;
    if (l === "shift") return "Shift";
    return null;
  }

  /** Holds one key, or several keys together (an array), for ms milliseconds. */
  press(key: string | string[], ms: number): Promise<void> {
    const list = (Array.isArray(key) ? key : [key]).map((k) => Game.normKey(k)).filter((k): k is Key | Action => k !== null);
    if (!list.length) return Promise.resolve();
    this.catchUp();
    const held = list.filter((k): k is Key => KEYS.includes(k as Key));
    for (const k of held) this.held[k]++;
    for (const k of list) if (k === "e" || k === "c" || k === "f") this.action(k);
    return new Promise((resolve) => {
      setTimeout(() => {
        this.catchUp();
        for (const k of held) this.held[k] = Math.max(0, this.held[k] - 1);
        resolve();
      }, Math.max(0, Number(ms) || 0));
    });
  }

  setKey(key: string, down: boolean, repeat = false) {
    const k = Game.normKey(key);
    if (!k) return;
    if (k === "e" || k === "c" || k === "f") {
      if (down && !repeat) this.action(k);
      return;
    }
    this.catchUp();
    this.kbd[k] = down;
  }

  releaseAll() {
    for (const k of KEYS) this.kbd[k] = false;
  }

  private isDown(k: Key) {
    return this.held[k] > 0 || this.kbd[k];
  }

  state(): GameState {
    this.catchUp();
    this.syncSound();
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
      police: this.police.map((p) => ({ x: p.x, y: p.y, disabled: p.disabled })),
      world: { width: WORLD_W, height: WORLD_H },
      camera: { x: this.cam.x, y: this.cam.y, z: this.cam.z },
      heading: Math.atan2(Math.sin(this.angle), Math.cos(this.angle)),
      chasing: this.chasing,
      sound: { engine: this.sound.engineOn, siren: this.sound.sirenOn },
      onFoot: this.onFoot,
      carId: this.onFoot ? null : this.carId,
      cars: this.cars.map((c) => ({ id: c.id, x: c.x, y: c.y, occupied: c.mode === "player" })),
      carrying: !this.pickup && !!this.target,
      cameraMode: this.cameraMode,
      viewTarget: this.cameraMode === "view" ? this.viewTarget : null,
      cameraDistance: Math.hypot(this.cam.x - this.x, this.cam.y - this.y, this.cam.z - (this.onFoot ? 6 : 5)),
      people: this.people.map((p) => ({ x: p.x, y: p.y })),
      wanted: this.wanted,
      arrests: this.arrests,
      helicopters: this.helis.map((h) => ({ x: h.x, y: h.y })),
      stores: this.stores.map((s) => ({ kind: s.kind, x: s.x, y: s.y })),
      weapon: this.weapon,
      damage: this.carDamage(),
      pursuit: this.pursuitState(),
      officers: this.officers.map((o) => ({ x: o.x, y: o.y })),
      shots: this.shots,
      ammo: this.weapon ? this.ammo : 0,
      hits: this.hits,
    };
  }

  private pursuitState() {
    const on = this.pursuitLeft > 0;
    return { active: on, reason: on ? this.pursuitReason : null, secondsLeft: on ? Math.round(this.pursuitLeft * 10) / 10 : null };
  }

  /** Damage of the car the player is in (0 to 100; 0 on foot). */
  private carDamage(): number {
    const car = !this.onFoot && this.carId !== null ? this.cars[this.carId] : null;
    return car ? Math.min(MAX_DAMAGE, Math.round(car.damage * 10) / 10) : 0;
  }

  speedLimit() {
    return SPEED_LIMIT;
  }

  isRunning() {
    return this.running;
  }

  // ---------- loop ----------
  attach(canvas: HTMLCanvasElement) {
    if (!this.renderer && !this.ctx) {
      this.renderer = Renderer3D.create(canvas, {
        cols: COLS, rows: ROWS, tile: TILE, kind: this.kind, colors: this.blockColors, heights: this.heights,
      });
      if (!this.renderer) this.ctx = canvas.getContext("2d");
    }
    this.last = performance.now();
    this.detach();
    const frame = (t: number) => {
      this.raf = requestAnimationFrame(frame);
      this.lastRaf = performance.now();
      this.frame(t);
    };
    this.raf = requestAnimationFrame(frame);
    // Fallback for when the browser stops sending animation frames (hidden tab): keep the round going.
    this.timer = setInterval(() => {
      if (performance.now() - this.lastRaf > 250) this.catchUp(true);
    }, 100);
    this.draw();
  }

  // ---------- minimap ----------
  private mini: HTMLCanvasElement | null = null;
  private miniBg: HTMLCanvasElement | null = null;

  attachMinimap(canvas: HTMLCanvasElement) {
    this.mini = canvas;
    const bg = document.createElement("canvas");
    bg.width = canvas.width;
    bg.height = canvas.height;
    const g = bg.getContext("2d");
    if (g) {
      const sx = bg.width / COLS, sy = bg.height / ROWS;
      g.fillStyle = "#2a2e36";
      g.fillRect(0, 0, bg.width, bg.height);
      for (let r = 0; r < ROWS; r++)
        for (let c = 0; c < COLS; c++) {
          const k = this.kind[r][c];
          g.fillStyle = k === K_ROAD ? "#9aa0aa" : k === K_BRIDGE ? "#d9c08a" : k === K_WATER ? "#2f6fb0" : k === K_PARK ? "#3f7a3f" : "#4a4f5c";
          g.fillRect(Math.floor(c * sx), Math.floor(r * sy), Math.ceil(sx), Math.ceil(sy));
        }
    }
    this.miniBg = bg;
    this.drawMinimap();
  }

  private drawMinimap() {
    const cv = this.mini;
    if (!cv || !this.miniBg) return;
    const g = cv.getContext("2d");
    if (!g) return;
    const sx = cv.width / WORLD_W, sy = cv.height / WORLD_H;
    g.drawImage(this.miniBg, 0, 0);
    // what the camera sees, roughly
    g.strokeStyle = "rgba(255,255,255,0.35)";
    g.lineWidth = 1;
    g.strokeRect((this.x - 480) * sx, (this.y - 320) * sy, 960 * sx, 640 * sy);
    const blink = Math.floor(performance.now() / 200) % 2 === 0;
    for (const c of this.cars) {
      if (!this.onFoot && c.id === this.carId) continue;
      g.fillStyle = c.mode === "driving" ? "#e8e8e8" : "#b0b0b0";
      g.fillRect(c.x * sx - 2, c.y * sy - 2, 4, 4);
    }
    for (const p of this.people) {
      g.fillStyle = "#ff9ad0";
      g.fillRect(p.x * sx - 1.5, p.y * sy - 1.5, 3, 3);
    }
    // the police station and the weapons stores
    g.fillStyle = "#2f5bff";
    g.strokeStyle = "#ffffff";
    g.lineWidth = 1;
    g.fillRect(this.station.x * sx - 4, this.station.y * sy - 4, 8, 8);
    g.strokeRect(this.station.x * sx - 4, this.station.y * sy - 4, 8, 8);
    for (const st of this.stores) {
      g.fillStyle = st.cooldown > 0 ? "#7a3030" : "#ff2a2a";
      g.beginPath();
      g.moveTo(st.x * sx, st.y * sy - 5);
      g.lineTo(st.x * sx + 5, st.y * sy);
      g.lineTo(st.x * sx, st.y * sy + 5);
      g.lineTo(st.x * sx - 5, st.y * sy);
      g.closePath();
      g.fill();
      g.stroke();
    }
    for (const p of this.police) {
      g.fillStyle = this.chasing ? (blink ? "#ff3b3b" : "#4d7dff") : "#4d7dff";
      g.strokeStyle = "#ffffff";
      g.lineWidth = 1.5;
      g.beginPath();
      g.arc(p.x * sx, p.y * sy, 4.5, 0, Math.PI * 2);
      g.fill();
      g.stroke();
    }
    for (const h of this.helis) {
      g.save();
      g.translate(h.x * sx, h.y * sy);
      g.rotate(h.rotor * 0.2);
      g.strokeStyle = "#ffffff";
      g.lineWidth = 2;
      g.beginPath();
      g.moveTo(-6, 0);
      g.lineTo(6, 0);
      g.moveTo(0, -6);
      g.lineTo(0, 6);
      g.stroke();
      g.fillStyle = "#1d2a5c";
      g.beginPath();
      g.arc(0, 0, 3, 0, Math.PI * 2);
      g.fill();
      g.restore();
    }
    // the player: an arrow in the direction the car faces
    g.save();
    g.translate(this.x * sx, this.y * sy);
    g.rotate(this.angle);
    g.fillStyle = this.onFoot ? "#7dff7a" : "#ffd23a";
    g.strokeStyle = "#1a1a1a";
    g.lineWidth = 1.5;
    g.beginPath();
    g.moveTo(8, 0);
    g.lineTo(-6, -5.5);
    g.lineTo(-3, 0);
    g.lineTo(-6, 5.5);
    g.closePath();
    g.fill();
    g.stroke();
    g.restore();
  }

  /** First key press / click: allow sound. */
  unlockSound() {
    this.sound.unlock();
    this.syncSound();
  }

  detach() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    if (this.raf) cancelAnimationFrame(this.raf);
    this.raf = 0;
  }

  /** Text and effects shown over the canvas (the 3D canvas has no text of its own). */
  overlay() {
    const goal = this.pickup || this.target;
    let arrow: { angle: number; dist: number; kind: "pickup" | "target" } | null = null;
    if (goal && this.running) {
      const a = Math.atan2(goal.y - this.y, goal.x - this.x) - this.camYaw;
      arrow = { angle: Math.atan2(Math.sin(a), Math.cos(a)), dist: Math.round(Math.hypot(goal.x - this.x, goal.y - this.y)), kind: this.pickup ? "pickup" : "target" };
    }
    return {
      arrow,
      bonus: this.lastBonus ? this.lastBonus.text : null,
      running: this.running,
      over: this.over,
      score: this.score,
      flash: Math.max(0, this.flash),
      webgl: !!this.renderer,
      wanted: this.wanted,
      weapon: this.weapon,
      damage: this.carDamage(),
      pursuit: this.pursuitLeft > 0 ? { reason: this.pursuitReason || "", secondsLeft: Math.ceil(this.pursuitLeft) } : null,
      inCar: !this.onFoot,
      ammo: this.weapon ? this.ammo : 0,
      prompt: this.prompts().join("  ·  "),
    };
  }

  /** One animation frame: move everything by the time since the last frame, then draw. */
  private frame(t: number) {
    // rAF timestamps are the frame's start time; never move the clock backwards.
    this.advance(Math.max(this.last, Math.min(t, performance.now())), false);
    this.syncSound();
    this.draw();
  }

  /**
   * Brings the simulation up to date when no animation frames are arriving (hidden page, or a frame is
   * long overdue). While frames arrive, they alone move the game, so every frame shows one smooth step.
   */
  private catchUp(force = false) {
    const now = performance.now();
    if (force || now - this.lastRaf > 250) this.advance(now, force);
  }

  private advance(now: number, uncapped: boolean) {
    const real = (now - this.last) / 1000;
    if (real <= 0) return;
    this.last = now;
    const realDt = Math.min(real, 5);
    // Movement within one frame is capped so a slow frame never turns into a jump.
    const simDt = uncapped ? realDt : Math.min(realDt, MAX_FRAME_DT);
    if (this.running) {
      if (this.tickClock(realDt)) {
        let left = simDt;
        while (left > 1e-9 && this.running) {
          const step = Math.min(left, SUB_STEP);
          this.update(step);
          left -= step;
        }
      }
    }
    this.updateAnim();
    this.updateCamera(simDt);
  }

  /** Round clock and timers run on real time. Returns false when the round ended. */
  private tickClock(dt: number): boolean {
    this.elapsed += dt;
    this.timeLeft -= dt;
    if (this.grace > 0) this.grace -= dt;
    if (this.pursuitLeft > 0) {
      const car = !this.onFoot && this.carId !== null ? this.cars[this.carId] : null;
      // the clock does not run out on someone sitting in a wreck: the police are on their way
      if (!(car && car.damage >= MAX_DAMAGE)) this.pursuitLeft -= dt;
      if (this.pursuitLeft <= 0) {
        // the pursuit is over without an arrest
        this.endPursuit();
        this.wanted = 0;
        this.wantedLost = 0;
        this.wantedHeat = 0;
        this.lastBonus = { text: "You lost the police", t: 2.5 };
      }
    }
    if (this.flash > 0) this.flash -= dt;
    if (this.lastBonus) {
      this.lastBonus.t -= dt;
      if (this.lastBonus.t <= 0) this.lastBonus = null;
    }
    if (this.timeLeft <= 0) {
      this.timeLeft = 0;
      this.endRound();
      return false;
    }
    return true;
  }

  private syncSound() {
    const live = this.running && !this.over;
    this.sound.update(live && !this.onFoot && this.speed !== 0, this.speed, live && this.chasing);
  }

  private update(dt: number) {
    this.moveTraffic(dt);
    this.movePeople(dt);
    if (this.onFoot) this.updateFoot(dt);
    else this.updateCar(dt);
    this.syncPlayerCar();
    this.updateWorld(dt);
  }

  /**
   * Car physics. The engine's pull falls off as the car nears its top speed, so it gains speed quickly at
   * first and ever more slowly; with no pedal the car coasts against rolling and air drag; the brakes take
   * time; and the faster the car goes, the wider it turns.
   */
  private updateCar(dt: number) {
    const car = this.carId !== null ? this.cars[this.carId] : null;
    const wrecked = !!car && car.damage >= MAX_DAMAGE;
    if (this.stun > 0) this.stun -= dt;
    const power = !wrecked && this.stun <= 0;
    const up = this.isDown("ArrowUp") && !this.isDown("ArrowDown"), down = this.isDown("ArrowDown") && !this.isDown("ArrowUp");
    let v = this.speed;
    if ((down && v > 0) || (up && v < 0)) {
      // the brakes (they still work in a wreck)
      const dv = (BRAKE + ROLL_DRAG) * dt;
      v = Math.abs(v) <= dv ? 0 : v - Math.sign(v) * dv;
    } else if (up && power) v += ((MAX_SPEED - v) / ACCEL_TIME) * dt;
    else if (down && power) v -= ((MAX_REVERSE + v) / REVERSE_TIME) * dt;
    else if (v !== 0) {
      // coasting: momentum carries the car on while drag slows it
      const dv = (ROLL_DRAG + AIR_DRAG * Math.abs(v)) * dt;
      v = Math.abs(v) <= dv ? 0 : v - Math.sign(v) * dv;
    }
    this.speed = v;
    const steerIn = (this.isDown("ArrowRight") ? 1 : 0) - (this.isDown("ArrowLeft") ? 1 : 0);
    // The wheel turns gradually towards full lock and back to centre.
    const ds = steerIn - this.steerVal;
    const maxDs = STEER_RAMP * dt;
    this.steerVal += Math.abs(ds) <= maxDs ? ds : Math.sign(ds) * maxDs;
    const steer = this.steerVal;
    if (steer !== 0 && this.speed !== 0) {
      const sp = Math.abs(this.speed);
      // full turn rate from 50 px/s; above that the tyres give less and the circle widens
      const wide = 1 - (1 - TURN_FAST) * Math.min(1, Math.max(0, (sp - 50) / (MAX_SPEED - 50)));
      const factor = Math.min(1, sp / 50) * wide * Math.sign(this.speed);
      const na = this.angle + steer * TURN_RATE * factor * dt;
      if (!this.carHits(this.x, this.y, na)) this.angle = na;
    }
    if (this.speed !== 0) {
      const nx = this.x + Math.cos(this.angle) * this.speed * dt;
      const ny = this.y + Math.sin(this.angle) * this.speed * dt;
      if (this.carHits(nx, ny, this.angle)) {
        const impact = Math.abs(this.speed);
        if (!this.touching) this.collisions++;
        this.touching = true;
        if (impact > BOUNCE_SPEED) {
          // a crash: the car bounces back, the engine cuts out for a moment, and the car is damaged
          this.speed = -this.speed * RESTITUTION;
          this.stun = STUN_SECONDS;
          if (car && car.damage < MAX_DAMAGE) {
            car.damage = Math.min(MAX_DAMAGE, car.damage + (impact - BOUNCE_SPEED) * DAMAGE_PER_SPEED);
            if (car.damage >= MAX_DAMAGE) this.lastBonus = { text: "Car wrecked! The police are coming", t: 4 };
          }
        } else this.speed = 0; // a gentle touch just stops it
      } else {
        this.x = nx;
        this.y = ny;
        this.touching = false;
      }
    }
  }

  private updateWorld(dt: number) {
    // --- packages ---
    if (this.pickup && Math.hypot(this.pickup.x - this.x, this.pickup.y - this.y) < REACH_DIST) {
      this.pickUp();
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
    // --- offences ---
    const mine = !this.onFoot && this.carId !== null ? this.cars[this.carId] : null;
    const wreck = !!mine && mine.damage >= MAX_DAMAGE;
    if (mine) {
      if (Math.abs(this.speed) > SPEED_LIMIT) this.offence("speeding");
      this.hitOthers(mine);
      if (wreck) this.offence("wrecked car");
    }
    // --- police ---
    const hunting = this.wanted > 0;
    const pursued = this.pursuitLeft > 0;
    const chasing = this.grace <= 0 && (hunting || pursued);
    this.chasing = chasing;
    this.wreckT = wreck && chasing ? this.wreckT + dt : 0;
    const carTile: Tile = this.nearestRoadTile(this.x, this.y);
    const chaseField = chasing ? this.distanceField(carTile) : null;
    this.police.forEach((p, i) => {
      const ox = p.x, oy = p.y;
      // a car whose officers are out waits for them; near a wreck the police pull up instead of ramming it
      const hold = this.officers.some((o) => o.car === p) || (wreck && chasing && Math.hypot(p.x - this.x, p.y - this.y) < DEPLOY_DIST);
      if (p.stall > 0) p.stall -= dt;
      if (hold || p.disabled || p.stall > 0) {
        p.v = 0;
        return;
      }
      // Police cars speed up and slow down gradually too.
      const want = chasing ? POLICE_CHASE_SPEED + 8 * this.wanted : POLICE_RETURN_SPEED;
      const dv = want - p.v;
      p.v += Math.abs(dv) <= POLICE_ACCEL * dt ? dv : Math.sign(dv) * POLICE_ACCEL * dt;
      if (chasing) this.movePolice(p, chaseField!, carTile, p.v * dt, true);
      else this.movePolice(p, this.distanceField(p.home), p.home, p.v * dt, false);
      const moved = Math.hypot(p.x - ox, p.y - oy);
      if (moved > 1e-3) {
        // Turn the body smoothly towards the direction of travel.
        p.a = Math.atan2(p.y - oy, p.x - ox);
        let d = p.a - this.policeAngles[i];
        d = Math.atan2(Math.sin(d), Math.cos(d));
        this.policeAngles[i] += d * (1 - Math.exp(-dt * 14));
      } else {
        p.v = 0; // stopped (at home, or blocked): pull away gently next time
      }
    });
    if (this.grace <= 0) {
      for (const p of this.police) {
        if (p.disabled || p.stall > 0) continue; // out of action, or braking after being hit
        const d = Math.hypot(p.x - this.x, p.y - this.y);
        if (hunting) {
          // wanted: an arrest, if the player is on foot or nearly stopped (in a wreck the officers walk up)
          if (d < ARREST_DIST && (this.onFoot || Math.abs(this.speed) < ARREST_SPEED)) {
            if (wreck) continue;
            this.arrest();
            break;
          } else if (pursued && d < CATCH_DIST && !this.onFoot && Math.abs(this.speed) >= ARREST_SPEED) {
            // a pursued car that a police car reaches is caught, as in a plain chase
            this.catchPlayer();
            break;
          }
        } else if (d < CATCH_DIST) {
          this.catchPlayer();
          break;
        }
      }
    }
    if (!this.running) return;
    this.updateOfficers(dt, wreck && chasing);
    if (!this.running) return;
    this.updateWanted(dt);
    this.updateHelis(dt);
  }

  /** The player's car knocking into other cars and people: each contact is an offence. */
  private hitOthers(mine: Car) {
    const ca = Math.cos(this.angle), sa = Math.sin(this.angle);
    const impact = Math.abs(this.speed);
    for (const c of this.cars) {
      if (c === mine) continue;
      const dx = c.x - this.x, dy = c.y - this.y;
      const lx = dx * ca + dy * sa, ly = -dx * sa + dy * ca;
      // the other car's box seen from the player's car (roughly: it may stand at any angle)
      const rel = c.bodyAngle - this.angle;
      const ex = Math.abs(Math.cos(rel)) * (CAR_LEN / 2) + Math.abs(Math.sin(rel)) * (CAR_WID / 2);
      const ey = Math.abs(Math.sin(rel)) * (CAR_LEN / 2) + Math.abs(Math.cos(rel)) * (CAR_WID / 2);
      const touch = Math.abs(lx) < CAR_LEN / 2 + ex - 1 && Math.abs(ly) < CAR_WID / 2 + ey - 1;
      if (!touch) {
        this.hitCars.delete(c.id);
        continue;
      }
      if (this.hitCars.has(c.id) || impact < 8) continue;
      this.hitCars.add(c.id);
      this.offence("hit a car");
      // the other car is shoved away and dented; the player's car loses some speed and is dented too
      const l = Math.hypot(dx, dy) || 1;
      const dir = Math.sign(this.speed) || 1;
      let kx = (dx / l) * 0.5 + ca * dir * 0.5, ky = (dy / l) * 0.5 + sa * dir * 0.5;
      const kl = Math.hypot(kx, ky) || 1;
      kx /= kl; ky /= kl;
      c.kx = kx * impact * 0.9;
      c.ky = ky * impact * 0.9;
      c.damage = Math.min(MAX_DAMAGE, c.damage + impact * 0.1);
      if (impact > BOUNCE_SPEED) {
        this.speed *= 0.8;
        if (mine.damage < MAX_DAMAGE) {
          mine.damage = Math.min(MAX_DAMAGE, mine.damage + (impact - BOUNCE_SPEED) * 0.04);
          if (mine.damage >= MAX_DAMAGE) this.lastBonus = { text: "Car wrecked! The police are coming", t: 4 };
        }
      }
    }
    this.people.forEach((p, i) => {
      const dx = p.x - this.x, dy = p.y - this.y;
      const lx = dx * ca + dy * sa, ly = -dx * sa + dy * ca;
      const touch = Math.abs(lx) < CAR_LEN / 2 + 3 && Math.abs(ly) < CAR_WID / 2 + 3;
      if (!touch) {
        this.hitPeople.delete(i);
        return;
      }
      if (this.hitPeople.has(i) || impact < 8) return;
      this.hitPeople.add(i);
      p.stun = 3;
      this.offence("hit a person");
    });
  }

  /** Officers on foot: they get out of a police car that pulled up at the wreck, walk to the player and arrest them. */
  private updateOfficers(dt: number, wreck: boolean) {
    if (wreck && !this.officers.length && this.police.length) {
      let best = this.police[0], bd = Infinity;
      for (const p of this.police) {
        if (p.disabled) continue;
        const d = Math.hypot(p.x - this.x, p.y - this.y);
        if (d < bd) { bd = d; best = p; }
      }
      if (bd < Infinity && (bd < DEPLOY_DIST || this.wreckT > WRECK_WAIT)) {
        const a = Math.atan2(this.y - best.y, this.x - best.x);
        // one from each side of the police car; from far away they run
        const v = bd > 120 ? Math.max(OFFICER_RUN, bd / 5) : OFFICER_SPEED;
        for (const side of [-1, 1]) {
          this.officers.push({ x: best.x - Math.sin(a) * 8 * side, y: best.y + Math.cos(a) * 8 * side, angle: a, phase: side > 0 ? 0 : Math.PI, t: 0, v, car: best });
        }
      }
    }
    if (!this.officers.length) return;
    if (!wreck && !this.onFoot) {
      // the suspect drove off in another car: back to the patrol car
      this.officers = [];
      return;
    }
    let reached = false;
    this.officers.forEach((o, i) => {
      o.t += dt;
      // each walks up to their own side of the player
      const side = i % 2 ? 1 : -1;
      const tx = this.x - Math.sin(this.angle) * 5 * side, ty = this.y + Math.cos(this.angle) * 5 * side;
      const dx = tx - o.x, dy = ty - o.y;
      const d = Math.hypot(dx, dy);
      const v = this.onFoot ? Math.max(o.v, OFFICER_RUN) : o.v;
      if (d > 1.5) {
        const step = Math.min(d, v * dt);
        o.x += (dx / d) * step;
        o.y += (dy / d) * step;
        let da = Math.atan2(dy, dx) - o.angle;
        da = Math.atan2(Math.sin(da), Math.cos(da));
        o.angle += da * (1 - Math.exp(-dt * 10));
        o.phase += v * dt * 0.3;
      }
      if (Math.hypot(this.x - o.x, this.y - o.y) <= OFFICER_REACH && o.t >= OFFICER_MIN_SECONDS) reached = true;
    });
    if (reached && this.grace <= 0) this.arrest();
  }

  /** The road tile under a point, or the nearest one around it (the player may be on a sidewalk). */
  private nearestRoadTile(px: number, py: number): Tile {
    const c0 = Math.floor(px / TILE), r0 = Math.floor(py / TILE);
    if (c0 >= 0 && c0 < COLS && r0 >= 0 && r0 < ROWS && this.road[r0][c0]) return { c: c0, r: r0 };
    let best: Tile = { c: Math.max(0, Math.min(COLS - 1, c0)), r: Math.max(0, Math.min(ROWS - 1, r0)) };
    let bd = Infinity;
    for (let dr = -3; dr <= 3; dr++)
      for (let dc = -3; dc <= 3; dc++) {
        const c = c0 + dc, r = r0 + dr;
        if (c < 0 || r < 0 || c >= COLS || r >= ROWS || !this.road[r][c]) continue;
        const cc = center({ c, r });
        const d = Math.hypot(cc.x - px, cc.y - py);
        if (d < bd) {
          bd = d;
          best = { c, r };
        }
      }
    return best;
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
        if (off > 0.5 && this.road[cur.r][cur.c]) {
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
    this.drawMinimap();
    if (this.renderer) {
      const hidden = this.grace > 0 && Math.floor(this.grace * 10) % 2 === 0;
      const mine = !this.onFoot && this.carId !== null ? this.cars[this.carId] : null;
      const first = this.cameraMode === "first";
      this.renderer.render({
        camera: this.cam,
        look: this.look,
        time: performance.now() / 1000,
        near: first || (this.cameraMode === "view" && this.viewTarget !== "city") ? 0.6 : 2,
        car: mine
          ? {
              x: this.x, y: this.y, angle: this.angle, visible: !hidden, carrying: !this.pickup && !!this.target,
              color: wreckColor(mine), kind: carKind(mine.id), spin: this.spinOf("c" + mine.id), steer: this.steerVal * Math.min(1, 0.35 + Math.abs(this.speed) / 120), firstPerson: first,
            }
          : null,
        walker: this.onFoot
          ? {
              x: this.x, y: this.y, z: this.groundZ(this.x, this.y), angle: this.angle, phase: this.walkPhase, stride: Math.min(1.45, Math.abs(this.speed) / WALK_SPEED),
              visible: !first && !hidden, carrying: !this.pickup && !!this.target,
            }
          : null,
        cars: this.cars.filter((c) => c !== mine).map((c) => ({ x: c.x, y: c.y, angle: c.bodyAngle, color: wreckColor(c), kind: carKind(c.id), spin: this.spinOf("c" + c.id) })),
        police: this.police.map((p, i) => ({ x: p.x, y: p.y, angle: this.policeAngles[i] || 0, spin: this.spinOf("p" + i), flashing: !p.disabled && this.running && (this.chasing || this.wanted > 0), disabled: p.disabled })),
        pickup: this.pickup,
        target: this.target,
        people: this.people.map((p, i) => ({ x: p.x, y: p.y, angle: p.angle, phase: p.stun && p.stun > 0 ? 0 : p.phase, color: p.color, id: i + 1 })),
        officers: this.officers.map((o) => ({ x: o.x, y: o.y, angle: o.angle, phase: o.phase })),
        helicopters: this.helis.map((h) => ({ x: h.x, y: h.y, z: h.z, angle: h.angle, rotor: h.rotor })),
        stores: this.stores.map((st) => ({ x: st.x, y: st.y, face: st.face, open: st.cooldown <= 0 })),
        station: { x: this.station.x, y: this.station.y, face: this.station.face },
        tracer: this.tracer && performance.now() - this.tracer.at < TRACER_SECONDS * 1000 ? this.tracer : null,
      });
      return;
    }
    this.draw2d();
  }

  private draw2d() {
    const g = this.ctx;
    if (!g) return;
    // ground / roads; the view follows the car over the big city
    // the 2D view is a fixed 960 x 640 window on the city, scaled to cover the canvas
    const cw = g.canvas.width, chh = g.canvas.height;
    const fit = Math.max(cw / W, chh / H);
    g.setTransform(fit, 0, 0, fit, (cw - W * fit) / 2, (chh - H * fit) / 2);
    g.fillStyle = "#3b3f45";
    g.fillRect(0, 0, W, H);
    const vx = Math.max(0, Math.min(WORLD_W - W, this.x - W / 2));
    const vy = Math.max(0, Math.min(WORLD_H - H, this.y - H / 2));
    g.save();
    g.translate(-vx, -vy);
    const c0 = Math.floor(vx / TILE), c1 = Math.min(COLS, c0 + COLS_VIEW);
    const r0 = Math.floor(vy / TILE), r1 = Math.min(ROWS, r0 + ROWS_VIEW);
    for (let r = r0; r < r1; r++) {
      for (let c = c0; c < c1; c++) {
        const k = this.kind[r][c];
        const x = c * TILE, y = r * TILE;
        if (k === K_WATER || k === K_BRIDGE) {
          g.fillStyle = "#2f6fb0";
          g.fillRect(x, y, TILE, TILE);
          if (k === K_BRIDGE) {
            g.fillStyle = "#8d8778";
            g.fillRect(x, y, TILE, TILE);
          }
          continue;
        }
        if (k === K_PARK) {
          g.fillStyle = "#4f8a46";
          g.fillRect(x, y, TILE, TILE);
          continue;
        }
        if (this.road[r][c]) continue;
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
    for (let r = r0; r < r1; r++)
      for (let c = c0; c < c1; c++) {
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

    // other cars
    for (const c of this.cars) {
      if (!this.onFoot && c.id === this.carId) continue;
      g.save();
      g.translate(c.x, c.y);
      g.rotate(c.bodyAngle);
      g.fillStyle = c.color;
      g.fillRect(-CAR_LEN / 2, -CAR_WID / 2, CAR_LEN, CAR_WID);
      g.fillStyle = "#9fd4ff";
      g.fillRect(2, -CAR_WID / 2 + 2, 5, CAR_WID - 4);
      g.restore();
    }
    for (const p of this.people) {
      g.fillStyle = p.color;
      g.beginPath();
      g.arc(p.x, p.y, 3.5, 0, Math.PI * 2);
      g.fill();
    }
    for (const o of this.officers) {
      g.fillStyle = "#1d2a5c";
      g.beginPath();
      g.arc(o.x, o.y, 4, 0, Math.PI * 2);
      g.fill();
    }
    for (const st of this.stores) {
      g.fillStyle = "#ff2a2a";
      g.fillRect(st.x - 5, st.y - 5, 10, 10);
    }
    g.fillStyle = "#2f5bff";
    g.fillRect(this.station.x - 6, this.station.y - 6, 12, 12);
    for (const h of this.helis) {
      g.fillStyle = "rgba(0,0,0,0.25)";
      g.beginPath();
      g.arc(h.x, h.y, 14, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#1d2a5c";
      g.fillRect(h.x - 8, h.y - 4, 16, 8);
    }
    // the player on foot
    if (this.onFoot && !(this.grace > 0 && Math.floor(this.grace * 10) % 2 === 0)) {
      g.save();
      g.translate(this.x, this.y);
      g.rotate(this.angle);
      g.fillStyle = "#ffd23a";
      g.beginPath();
      g.arc(0, 0, 5, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#3a2a1a";
      g.fillRect(2, -1.5, 4, 3);
      if (!this.pickup && this.target) {
        g.fillStyle = "#c27a1a";
        g.fillRect(3, -4, 6, 8);
      }
      g.restore();
    }
    // player car
    if (!this.onFoot && !(this.grace > 0 && Math.floor(this.grace * 10) % 2 === 0)) {
      g.save();
      g.translate(this.x, this.y);
      g.rotate(this.angle);
      g.fillStyle = this.carId !== null && this.cars[this.carId] ? this.cars[this.carId].color : "#e0402a";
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
    g.restore();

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
