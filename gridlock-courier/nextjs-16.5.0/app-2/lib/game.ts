// Gridlock Courier game engine: pure canvas drawing, no external assets.
export const W = 960;
export const H = 640;
// The city (map units): 2.5 x 2.5 times the canvas, i.e. 6.25 times its area.
export const WORLD_W = 2400;
export const WORLD_H = 1600;
const ROAD = 64;
const CELL = 16;
const CAR_R = 10;
const MAX_FWD = 270;
const MAX_REV = 90;
export const SPEED_LIMIT = 170;
const POLICE_SPEED = 205;
const POLICE_CARS = 6;
const ROUND = 120;
const LIVES = 3;
const MAX_DELIVERIES = 30;
const PICK_R = 20;

export type Rect = { x: number; y: number; w: number; h: number; color: string; roof: string; height: number };
export type Pt = { x: number; y: number };
export type Box = { x: number; y: number; w: number; h: number };
export type Terrain = "road" | "bridge" | "water" | "block";
export type Marker = { kind: "player" | "police" | "car" | "person" | "helicopter" | "store" | "station"; x: number; y: number };
// people walking along the pavements: along a road (axis, road index), on one side of it, one way
export type Person = { x: number; y: number; a: number; axis: "h" | "v"; road: number; side: 1 | -1; dir: 1 | -1; speed: number; color: number };
export type Heli = { x: number; y: number; a: number; alt: number; phase: number };
// a shop front on a building's east wall; the point is on the street in front of the door
export type Store = { kind: "weapons"; x: number; y: number; wallX: number; stock: string };
export type Station = { x: number; y: number; a: number; wallX: number };
export type Vec3 = { x: number; y: number; z: number };
export type Police = { x: number; y: number; sx: number; sy: number; a: number };
export type Key = "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight" | "e" | "c" | "Shift";
export const ALL_KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "e", "c", "Shift"];
// a key name from a test or a keyboard event, or null if the game does not use it
export function normKey(k: unknown): Key | null {
  if (typeof k !== "string") return null;
  if (k === "e" || k === "E") return "e";
  if (k === "c" || k === "C") return "c";
  return (ALL_KEYS as string[]).includes(k) ? (k as Key) : null;
}
// Cars in the city other than the police: the player's own, parked ones and traffic.
export type Car = {
  id: number; x: number; y: number; a: number; speed: number; color: number;
  occupied: boolean;
  // traffic: drives along a lane; null once parked (or left by the player)
  lane: { axis: "h" | "v"; road: number; dir: 1 | -1; turnAt: number | null; next: { axis: "h" | "v"; road: number; dir: 1 | -1 } | null } | null;
  blockedFor: number;
};
export type CameraMode = "chase" | "first";
export const CAR_COLORS: [number, number, number][] = [
  [0.91, 0.27, 0.17], [0.2, 0.45, 0.85], [0.95, 0.78, 0.2], [0.25, 0.65, 0.35], [0.85, 0.85, 0.82],
  [0.15, 0.15, 0.17], [0.6, 0.3, 0.7], [0.95, 0.55, 0.2],
];
const LANE = 11;     // traffic drives this far right of a road's centre line
const CURB = 25;     // parked cars stand this far from it
const PARKED_CARS = 18;
const TRAFFIC_CARS = 12;
const TRAFFIC_SPEED = 85;
const WALK = 55;
const RUN = 125;
const FOOT_R = 4;
const ENTER_R = 36;
const PEOPLE = 16;
const PED_OFF = 26;        // pavement line, this far from a road's centre line
const STORE_R = 30;        // how close to a shop front E works
const HELI_SPEED = 150;
const ARREST_SPEED = 35;   // "nearly stopped"
const MAX_WANTED = 5;
export const WEAPONS = ["pistol", "shotgun", "rifle"];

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
  world: { width: number; height: number };
  onFoot: boolean; carId: number | null; cars: { id: number; x: number; y: number; occupied: boolean }[];
  carrying: boolean; cameraMode: CameraMode; cameraDistance: number;
  people: Pt[]; wanted: number; arrests: number; helicopters: Pt[];
  stores: { kind: string; x: number; y: number }[]; weapon: string | null;
};

// Camera rig: the scene uses X = map x, Z = map y, Y = height above the street (map units).
export const CAM_BACK = 120;
export const CAM_HEIGHT = 115;
export const CAM_LOOK_AHEAD = 60;
const FOOT_BACK = 70;
// first-person eye, relative to the car: a little behind the centre, on the driver's (left) side
const EYE_BACK = -0.5, EYE_LEFT = 2.5, EYE_H = 9;


export class Game {
  private seed: number;
  private rng: () => number = Math.random;
  buildings: Rect[] = [];
  vRoads: number[] = [];
  hRoads: number[] = [];
  // rivers: each is a band of water across the whole city; bridges are where a road crosses one
  rivers: (Box & { vertical: boolean })[] = [];
  water: Box[] = [];   // water pieces (rivers minus the bridges), these block the car
  bridges: (Box & { alongX: boolean })[] = []; // bridge decks (road band x river band)
  readonly worldW = WORLD_W;
  readonly worldH = WORLD_H;
  // camera (scene coordinates) and the heading it follows
  cam: Vec3 = { x: 0, y: CAM_HEIGHT, z: 0 };
  camLook: Vec3 = { x: 0, y: 0, z: 0 };
  camAngle = 0;
  private camDist = CAM_BACK;
  private spots: Pt[] = [];
  private grid: Uint8Array = new Uint8Array(0); // 1 = drivable
  private gw = Math.ceil(WORLD_W / CELL);
  private gh = Math.ceil(WORLD_H / CELL);
  private dist: Int32Array = new Int32Array(0);
  private distAge = 1e9;
  private start0: Pt & { a: number } = { x: 0, y: 0, a: 0 };

  x = 0; y = 0; a = 0; speed = 0;
  cars: Car[] = [];
  carId: number | null = 0;   // the car the player is in, or null on foot
  cameraMode: CameraMode = "chase";
  fpMix = 0;                  // 0 = chase view, 1 = first person (eases between them)
  private focusOff = { x: 0, y: 0 }; // eases the camera across a jump when getting in or out
  private lastCar = 0;
  steer = 0; // -1..1, eases toward the held direction so turns build up gradually
  score = 0; timeLeft = ROUND; lives = LIVES; deliveries = 0; over = false; started = false; collisions = 0;
  pickup: Pt | null = null; target: Pt | null = null; pickedAt = 0; elapsed = 0;
  police: Police[] = [];
  chaseTimer = 0;
  people: Person[] = [];
  helicopters: Heli[] = [];
  stores: Store[] = [];
  stations: Station[] = [];
  wanted = 0;
  arrests = 0;
  weapon: string | null = null;
  private unseen = 0;          // seconds no police has been near a wanted player
  private pedRng: () => number = Math.random;
  private heliRng: () => number = Math.random;
  private wasHit = false;
  flash = 0;
  lastMsg = ""; msgTimer = 0;
  drawNow = false; // ask the renderer for an immediate frame (e.g. when a round starts)
  keys = new Set<Key>();
  get onFoot(): boolean { return this.carId === null; }
  get carrying(): boolean { return this.target !== null; }
  playerCar(): Car | null { return this.carId === null ? null : this.cars.find((c) => c.id === this.carId) || null; }
  private pressCount = new Map<Key, number>();
  onRoundEnd: ((score: number) => void) | null = null;
  // Sound hook: given the game, brings the sound in line and reports what is playing.
  syncSound: ((g: Game) => { engine: boolean; siren: boolean }) | null = null;

  // police chase a speeding car, and hunt the player while the wanted level is above 0
  get chasing(): boolean { return this.started && !this.over && (this.chaseTimer > 0 || this.wanted > 0); }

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
    this.vRoads = roads(WORLD_W);
    this.hRoads = roads(WORLD_H);
    const palette = ["#7a5c58", "#5d6b7a", "#8a7a5a", "#6b5a7a", "#5a7a66", "#7a6a5a", "#606a72"];
    const roofs = ["#a4807a", "#8094a8", "#b5a57d", "#9480a6", "#7fa68c", "#a69280", "#8a959e"];
    const xs = [0, ...this.vRoads.flatMap((v) => [v - ROAD / 2, v + ROAD / 2]), WORLD_W];
    const ys = [0, ...this.hRoads.flatMap((v) => [v - ROAD / 2, v + ROAD / 2]), WORLD_H];
    // rivers: one running north-south and one running east-west, each inside a gap between two roads
    // (never next to the starting road), so every road that meets one crosses it on a bridge
    const startRow = Math.floor((this.hRoads.length - 1) / 2);
    const pickGap = (edges: number[], avoid: (k: number) => boolean) => {
      const n = edges.length / 2; // gaps between consecutive edges pairs: [edges[2k], edges[2k+1]]
      const ok: number[] = [];
      for (let k = 1; k < n - 1; k++) if (!avoid(k) && edges[2 * k + 1] - edges[2 * k] >= 110) ok.push(k);
      const mid = ok.filter((k) => k >= n * 0.3 && k <= n * 0.7);
      const pool = mid.length ? mid : ok.length ? ok : [Math.floor(n / 2)];
      const k = pool[Math.floor(r() * pool.length)];
      const a = edges[2 * k], b = edges[2 * k + 1];
      const wdt = Math.min(b - a - 30, 64 + Math.floor(r() * 22));
      const c = a + (b - a) / 2 + (r() - 0.5) * Math.max(0, b - a - 30 - wdt);
      return [Math.round(c - wdt / 2), Math.round(c + wdt / 2)];
    };
    const [rx0, rx1] = pickGap(xs, (k) => k === 0 || k === 1);
    const [ry0, ry1] = pickGap(ys, (k) => k === startRow || k === startRow + 1);
    this.rivers = [
      { x: rx0, y: 0, w: rx1 - rx0, h: WORLD_H, vertical: true },
      { x: 0, y: ry0, w: WORLD_W, h: ry1 - ry0, vertical: false },
    ];
    this.water = []; this.bridges = [];
    for (let j = 0; j < ys.length; j += 2) this.water.push({ x: rx0, y: ys[j], w: rx1 - rx0, h: ys[j + 1] - ys[j] });
    for (let i = 0; i < xs.length; i += 2) this.water.push({ x: xs[i], y: ry0, w: xs[i + 1] - xs[i], h: ry1 - ry0 });
    for (const hy of this.hRoads) this.bridges.push({ x: rx0, y: hy - ROAD / 2, w: rx1 - rx0, h: ROAD, alongX: true });
    for (const vx of this.vRoads) this.bridges.push({ x: vx - ROAD / 2, y: ry0, w: ROAD, h: ry1 - ry0, alongX: false });
    this.water = this.water.filter((b) => b.w > 0 && b.h > 0);
    // cut a span [a,b] by the river band [c0,c1]
    const cut = (a: number, b: number, c0: number, c1: number): number[][] => {
      if (c1 <= a || c0 >= b) return [[a, b]];
      const out: number[][] = [];
      if (c0 - a > 0) out.push([a, c0]);
      if (b - c1 > 0) out.push([c1, b]);
      return out;
    };
    this.buildings = [];
    for (let i = 0; i < xs.length; i += 2) {
      for (let j = 0; j < ys.length; j += 2) {
        const bx = xs[i], bx2 = xs[i + 1], by = ys[j], by2 = ys[j + 1];
        if (bx2 - bx < 4 || by2 - by < 4) continue;
        const riverCut = (rx0 < bx2 && rx1 > bx) || (ry0 < by2 && ry1 > by);
        for (const [cx0, cx1] of cut(bx, bx2, rx0, rx1))
          for (const [cy0, cy1] of cut(by, by2, ry0, ry1)) {
            const w = cx1 - cx0, h = cy1 - cy0;
            if (riverCut && (w < 34 || h < 34)) {
              // a narrow strip of riverbank: a park
              this.buildings.push({ x: cx0, y: cy0, w, h, color: "#4f7a45", roof: "#5f8f52", height: 0 });
              continue;
            }
            // split big blocks into 1-2 buildings for variety
            const split = w > 140 && r() < 0.5;
            const parts = split ? [[cx0, (cx0 + cx1) / 2 - 3], [(cx0 + cx1) / 2 + 3, cx1]] : [[cx0, cx1]];
            for (const [px, px2] of parts) {
              const c = Math.floor(r() * palette.length);
              this.buildings.push({ x: px, y: cy0, w: px2 - px, h, color: palette[c], roof: roofs[c], height: 0 });
            }
          }
      }
    }
    // some blocks become parks
    for (const b of this.buildings) if (b.height === 0 && b.color !== "#4f7a45" && r() < 0.06) { b.color = "#4f7a45"; b.roof = "#5f8f52"; b.height = -1; }
    // building heights come from their own random stream so the 2D layout stays as before
    const hr = mulberry32(this.seed ^ 0x51ed270b);
    for (const b of this.buildings) {
      const hh = Math.round(45 + hr() * 95 + Math.min(b.w, b.h) * 0.15);
      b.height = b.color === "#4f7a45" ? 0 : hh;
    }
    this.blockers = [...this.buildings, ...this.water];
    this.bucketize();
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
    this.spots = this.spots.filter((p) => this.terrain(p.x, p.y) === "road" && !this.blocked(p.x, p.y, CAR_R + 2));
    this.start0 = { x: this.vRoads[0], y: this.hRoads[Math.floor((this.hRoads.length - 1) / 2)], a: 0 };
    this.placeShops();
  }

  // Weapons stores and police stations on the east walls of buildings that face a plain street.
  private placeShops() {
    const r = mulberry32(this.seed ^ 0x7f4a7c15);
    const cands = this.buildings.filter((b) => b.height > 0 && b.h >= 44 && b.w >= 30);
    for (let i = cands.length - 1; i > 0; i--) { const j = Math.floor(r() * (i + 1)); [cands[i], cands[j]] = [cands[j], cands[i]]; }
    const used: Pt[] = [this.start0];
    this.stores = []; this.stations = [];
    const want = [["weapons", "pistol"], ["station", ""], ["weapons", "shotgun"], ["station", ""]];
    for (const [kind, stock] of want) {
      for (const b of cands) {
        const wallX = b.x + b.w, y = Math.round(b.y + b.h / 2);
        const x = wallX + 6;
        let ok = true;
        for (let d = 2; d <= 44 && ok; d += 3) if (this.terrain(wallX + d, y) !== "road") ok = false;
        if (!ok || this.blocked(wallX + 22, y, CAR_R + 3) || this.blocked(x + 10, y, FOOT_R + 1)) continue;
        if (!used.every((p) => Math.hypot(p.x - x, p.y - y) > 380)) continue;
        used.push({ x, y });
        if (kind === "weapons") this.stores.push({ kind: "weapons", x, y, wallX, stock });
        else this.stations.push({ x: wallX + 22, y, a: -Math.PI / 2, wallX });
        break;
      }
    }
    // (a city always has room for these, but never leave the game without one)
    if (!this.stores.length) this.stores.push({ kind: "weapons", x: this.start0.x + 40, y: this.start0.y, wallX: this.start0.x + 34, stock: "pistol" });
    if (!this.stations.length) this.stations.push({ x: this.start0.x, y: this.start0.y, a: this.start0.a, wallX: this.start0.x - 40 });
  }

  private blockers: Box[] = [];
  // blockers sorted into coarse buckets so collision tests only look at nearby ones
  private buckets: Box[][] = [];
  private static BUCKET = 160;
  private bw = Math.ceil(WORLD_W / Game.BUCKET);
  private bh = Math.ceil(WORLD_H / Game.BUCKET);
  private bucketize() {
    const B = Game.BUCKET;
    this.buckets = Array.from({ length: this.bw * this.bh }, () => []);
    for (const b of this.blockers) {
      const gx0 = Math.max(0, Math.floor((b.x - 20) / B)), gx1 = Math.min(this.bw - 1, Math.floor((b.x + b.w + 20) / B));
      const gy0 = Math.max(0, Math.floor((b.y - 20) / B)), gy1 = Math.min(this.bh - 1, Math.floor((b.y + b.h + 20) / B));
      for (let gy = gy0; gy <= gy1; gy++) for (let gx = gx0; gx <= gx1; gx++) this.buckets[gy * this.bw + gx].push(b);
    }
  }
  private near(x: number, y: number): Box[] {
    const gx = Math.max(0, Math.min(this.bw - 1, Math.floor(x / Game.BUCKET)));
    const gy = Math.max(0, Math.min(this.bh - 1, Math.floor(y / Game.BUCKET)));
    return this.buckets[gy * this.bw + gx] || [];
  }

  // What is at a map point: "road", "bridge", "water" or "block" (buildings, parks, outside the city).
  terrain(x: number, y: number): Terrain {
    x = Number(x); y = Number(y);
    if (!Number.isFinite(x) || !Number.isFinite(y) || x < 0 || y < 0 || x > WORLD_W || y > WORLD_H) return "block";
    const inside = (b: Box) => x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h;
    const inRiver = this.rivers.some((rv) => rv.vertical ? x >= rv.x && x <= rv.x + rv.w : y >= rv.y && y <= rv.y + rv.h);
    if (inRiver) {
      if (this.bridges.some(inside)) return "bridge";
      return "water";
    }
    if (this.buildings.some(inside)) return "block";
    return "road";
  }

  minimap(): Marker[] {
    return [
      { kind: "player", x: this.x, y: this.y },
      ...this.police.map((p) => ({ kind: "police" as const, x: p.x, y: p.y })),
      ...this.cars.filter((c) => !c.occupied).map((c) => ({ kind: "car" as const, x: c.x, y: c.y })),
      ...this.people.map((p) => ({ kind: "person" as const, x: p.x, y: p.y })),
      ...this.helicopters.map((h) => ({ kind: "helicopter" as const, x: h.x, y: h.y })),
      ...this.stores.map((s) => ({ kind: "store" as const, x: s.x, y: s.y })),
      ...this.stations.map((s) => ({ kind: "station" as const, x: s.x, y: s.y })),
    ];
  }

  // Move the player to a map point, facing the heading, at a standstill.
  teleport(x: number, y: number, heading: number) {
    const nx = Number(x), ny = Number(y), na = Number(heading);
    if (Number.isFinite(nx)) this.x = Math.max(0, Math.min(WORLD_W, nx));
    if (Number.isFinite(ny)) this.y = Math.max(0, Math.min(WORLD_H, ny));
    if (Number.isFinite(na)) this.a = Math.atan2(Math.sin(na), Math.cos(na));
    this.speed = 0; this.steer = 0; this.wasHit = false;
    this.distAge = 1e9;
    this.syncCar();
    this.focusOff = { x: 0, y: 0 };
    this.snapCamera();
    this.drawNow = true;
  }

  private blocked(x: number, y: number, r: number): boolean {
    if (x - r < 0 || y - r < 0 || x + r > WORLD_W || y + r > WORLD_H) return true;
    for (const b of this.near(x, y)) {
      const nx = Math.max(b.x, Math.min(x, b.x + b.w));
      const ny = Math.max(b.y, Math.min(y, b.y + b.h));
      if ((x - nx) ** 2 + (y - ny) ** 2 < r * r) return true;
    }
    return false;
  }

  // A spot at least minD from every avoided point; with maxD, also at most maxD from the first one,
  // so packages stay within a reasonable drive in the big city.
  private pickSpot(avoid: Pt[], minD: number, maxD = Infinity): Pt {
    for (let tries = 0; tries < 300; tries++) {
      const s = this.spots[Math.floor(this.rng() * this.spots.length)];
      const far = tries < 200 && Math.hypot(avoid[0].x - s.x, avoid[0].y - s.y) > maxD;
      if (!far && avoid.every((p) => Math.hypot(p.x - s.x, p.y - s.y) >= minD)) return { ...s };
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
    this.pickup = this.pickSpot([this.start0], 200, 700);
    this.police = [];
    const used: Pt[] = [this.start0];
    for (let i = 0; i < POLICE_CARS; i++) {
      const p = this.pickSpot(used, 300);
      used.push(p);
      this.police.push({ x: p.x, y: p.y, sx: p.x, sy: p.y, a: 0 });
    }
    this.placeCars();
    this.wanted = 0; this.arrests = 0; this.weapon = null; this.unseen = 0;
    this.helicopters = [];
    this.heliRng = mulberry32(this.seed ^ 0x3c6ef372);
    this.placePeople();
  }

  // People on the pavements, from their own random stream.
  private placePeople() {
    const r = mulberry32(this.seed ^ 0x1b873593);
    this.people = [];
    for (let tries = 0; tries < 2000 && this.people.length < PEOPLE; tries++) {
      const axis: "h" | "v" = r() < 0.5 ? "h" : "v";
      const roads = axis === "h" ? this.hRoads : this.vRoads;
      const road = Math.floor(r() * roads.length);
      const side: 1 | -1 = r() < 0.5 ? 1 : -1;
      const dir: 1 | -1 = r() < 0.5 ? 1 : -1;
      const along = 40 + r() * ((axis === "h" ? WORLD_W : WORLD_H) - 80);
      const x = axis === "h" ? along : roads[road] + side * PED_OFF, y = axis === "h" ? roads[road] + side * PED_OFF : along;
      const t = this.terrain(x, y);
      if (t !== "road" && t !== "bridge") continue;
      if (Math.hypot(x - this.start0.x, y - this.start0.y) < 80) continue;
      if (this.people.some((p) => Math.hypot(p.x - x, p.y - y) < 60)) continue;
      const a = axis === "h" ? (dir > 0 ? 0 : Math.PI) : (dir > 0 ? Math.PI / 2 : -Math.PI / 2);
      this.people.push({ x, y, a, axis, road, side, dir, speed: 24 + r() * 14, color: Math.floor(r() * 6) });
    }
    this.pedRng = r;
  }

  // The player's car at the start, parked cars along the kerbs and traffic in the lanes. They come
  // from their own random stream, so the rest of a seeded game stays as it was.
  private placeCars() {
    const r = mulberry32(this.seed ^ 0x2c1b3c6d);
    this.cars = [{ id: 0, x: this.start0.x, y: this.start0.y, a: this.start0.a, speed: 0, color: 0, occupied: true, lane: null, blockedFor: 0 }];
    this.carId = 0; this.lastCar = 0;
    this.focusOff = { x: 0, y: 0 };
    const taken: Pt[] = [this.start0];
    const free = (x: number, y: number, d: number) => taken.every((p) => Math.hypot(p.x - x, p.y - y) >= d);
    const onRoad = (x: number, y: number) => this.terrain(x, y) === "road";
    // away from the intersections, so they never stand where traffic turns
    const clearOfJunction = (along: number, cross: number[]) => cross.every((c) => Math.abs(along - c) > ROAD / 2 + 18);
    let id = 1;
    for (let tries = 0; tries < 600 && id <= PARKED_CARS; tries++) {
      const vertical = r() < 0.5;
      const roads = vertical ? this.vRoads : this.hRoads;
      const road = roads[Math.floor(r() * roads.length)];
      const along = 30 + r() * ((vertical ? WORLD_H : WORLD_W) - 60);
      const side = r() < 0.5 ? -1 : 1;
      const x = vertical ? road + side * CURB : along, y = vertical ? along : road + side * CURB;
      if (!clearOfJunction(along, vertical ? this.hRoads : this.vRoads)) continue;
      if (!onRoad(x, y) || !onRoad(x + (vertical ? 0 : 14), y + (vertical ? 14 : 0)) || !onRoad(x - (vertical ? 0 : 14), y - (vertical ? 14 : 0))) continue;
      if (!free(x, y, id === 1 ? 160 : 60) || Math.hypot(x - this.start0.x, y - this.start0.y) < 160) continue;
      // parked facing the way traffic on that side drives
      const a = vertical ? (side < 0 ? Math.PI / 2 : -Math.PI / 2) : (side > 0 ? 0 : Math.PI);
      this.cars.push({ id: id++, x, y, a, speed: 0, color: 1 + Math.floor(r() * (CAR_COLORS.length - 1)), occupied: false, lane: null, blockedFor: 0 });
      taken.push({ x, y });
    }
    for (let tries = 0; tries < 600 && id <= PARKED_CARS + TRAFFIC_CARS; tries++) {
      const vertical = r() < 0.5;
      const roads = vertical ? this.vRoads : this.hRoads;
      const ri = Math.floor(r() * roads.length);
      const dir: 1 | -1 = r() < 0.5 ? 1 : -1;
      const along = 60 + r() * ((vertical ? WORLD_H : WORLD_W) - 120);
      const x = vertical ? roads[ri] - dir * LANE : along, y = vertical ? along : roads[ri] + dir * LANE;
      if (!free(x, y, 120) || Math.hypot(x - this.start0.x, y - this.start0.y) < 220) continue;
      const a = vertical ? (dir > 0 ? Math.PI / 2 : -Math.PI / 2) : (dir > 0 ? 0 : Math.PI);
      this.cars.push({ id: id++, x, y, a, speed: TRAFFIC_SPEED, color: 1 + Math.floor(r() * (CAR_COLORS.length - 1)), occupied: false,
        lane: { axis: vertical ? "v" : "h", road: ri, dir, turnAt: null, next: null }, blockedFor: 0 });
      taken.push({ x, y });
    }
    this.trafficRng = r;
  }
  private trafficRng: () => number = Math.random;

  // keep the car the player sits in where the player is
  private syncCar() {
    const c = this.playerCar();
    if (c) { c.x = this.x; c.y = this.y; c.a = this.a; c.speed = this.speed; }
  }

  // E: get out of the car, or into the nearest free car within reach (stealing it).
  toggleCar() {
    if (!this.started || this.over) return;
    const before = { x: this.x, y: this.y };
    const car = this.playerCar();
    if (car) {
      this.syncCar();
      // step out on the driver's (left) side, else the other side, else behind or in front
      const fx = Math.cos(car.a), fy = Math.sin(car.a), rx = -fy, ry = fx;
      const spots = [[-rx * 18, -ry * 18], [rx * 18, ry * 18], [-fx * 22, -fy * 22], [fx * 22, fy * 22], [-rx * 12 - fx * 8, -ry * 12 - fy * 8]];
      let px = car.x - rx * 18, py = car.y - ry * 18;
      for (const [dx, dy] of spots)
        if (!this.blocked(car.x + dx, car.y + dy, FOOT_R)) { px = car.x + dx; py = car.y + dy; break; }
      car.occupied = false; car.speed = 0; car.lane = null;
      this.lastCar = car.id;
      this.carId = null;
      this.x = px; this.y = py; this.speed = 0; this.steer = 0; this.wasHit = false;
      this.message("On foot. Press E next to a car to get in.");
    } else {
      // at a weapons store's door, E robs the store rather than taking a car parked outside
      const shop = this.nearStore();
      if (shop) { this.stealWeapon(shop); return; }
      let best: Car | null = null, bd = ENTER_R;
      for (const c of this.cars) {
        if (c.occupied) continue;
        const d = Math.hypot(c.x - this.x, c.y - this.y) - (c.id === this.lastCar ? 0.5 : 0);
        if (d <= bd) { bd = d; best = c; }
      }
      if (!best) { this.message("No car close enough. Walk up to one and press E."); return; }
      const stolen = best.id !== this.lastCar || best.lane !== null;
      best.occupied = true; best.lane = null; best.speed = 0;
      this.carId = best.id; this.lastCar = best.id;
      this.x = best.x; this.y = best.y; this.a = best.a; this.speed = 0; this.steer = 0; this.wasHit = false;
      if (stolen) this.raiseWanted(1);
      this.message(stolen ? "You stole a car! The police are looking for you." : "Back in the car.");
    }
    this.focusOff = { x: this.focusOff.x + before.x - this.x, y: this.focusOff.y + before.y - this.y };
    this.distAge = 1e9;
    this.drawNow = true;
  }

  nearStore(): Store | null {
    if (!this.onFoot) return null;
    let best: Store | null = null, bd = STORE_R;
    for (const s of this.stores) {
      const d = Math.hypot(s.x - this.x, s.y - this.y);
      if (d <= bd) { bd = d; best = s; }
    }
    return best;
  }

  private stealWeapon(s: Store) {
    this.weapon = s.stock;
    this.raiseWanted(2);
    this.message(`You stole a ${s.stock}! Wanted level ${this.wanted}.`);
    this.drawNow = true;
  }

  raiseWanted(n: number) {
    if (n > this.wanted) { this.wanted = Math.min(MAX_WANTED, n); this.distAge = 1e9; }
    this.unseen = 0;
  }

  // test hook: set the wanted level directly
  setWanted(n: unknown) {
    const v = Math.round(Number(n));
    if (!Number.isFinite(v)) return;
    this.wanted = Math.max(0, Math.min(MAX_WANTED, v));
    this.unseen = 0;
    this.distAge = 1e9;
    this.syncHelicopters();
    this.drawNow = true;
  }

  // The police reach a player who is on foot or nearly stopped while wanted: they lose a life, the
  // wanted level is cleared, and they start again (in their own car) outside a police station.
  arrest() {
    if (!this.started || this.over) return;
    this.lives = Math.max(0, this.lives - 1);
    this.arrests++;
    this.wanted = 0; this.unseen = 0; this.chaseTimer = 0;
    this.helicopters = [];
    this.weapon = null;
    for (const p of this.police) { p.x = p.sx; p.y = p.sy; }
    this.flash = 0.6;
    if (this.lives <= 0) { this.end("Arrested! No lives left."); return; }
    let st = this.stations[0];
    for (const s of this.stations) if (Math.hypot(s.x - this.x, s.y - this.y) < Math.hypot(st.x - this.x, st.y - this.y)) st = s;
    const car = this.playerCar() || this.cars.find((c) => c.id === this.lastCar) || null;
    if (car) {
      car.x = st.x; car.y = st.y; car.a = st.a; car.speed = 0; car.lane = null; car.occupied = true;
      this.carId = car.id; this.lastCar = car.id;
    } else this.carId = null;
    this.x = st.x; this.y = st.y; this.a = st.a; this.speed = 0; this.steer = 0; this.wasHit = false;
    this.focusOff = { x: 0, y: 0 };
    this.distAge = 1e9;
    this.snapCamera();
    this.drawNow = true;
    this.message("Arrested! -1 life. Released at the police station.");
  }

  // helicopters join at wanted level 3 (one more for each level above)
  private syncHelicopters() {
    const want = this.started && !this.over && this.wanted >= 3 ? this.wanted - 2 : 0;
    if (this.helicopters.length > want) this.helicopters.length = want;
    const r = this.heliRng;
    while (this.helicopters.length < want) {
      let x = 0, y = 0;
      for (let k = 0; k < 12; k++) {
        const ang = r() * Math.PI * 2;
        x = Math.max(30, Math.min(WORLD_W - 30, this.x + Math.cos(ang) * 520));
        y = Math.max(30, Math.min(WORLD_H - 30, this.y + Math.sin(ang) * 520));
        if (Math.hypot(x - this.x, y - this.y) > 300) break;
      }
      this.helicopters.push({ x, y, a: Math.atan2(this.y - y, this.x - x), alt: 260, phase: r() * Math.PI * 2 });
    }
  }

  private moveHelicopters(dt: number) {
    this.syncHelicopters();
    this.helicopters.forEach((h, i) => {
      h.phase += dt * 0.9;
      // circle tightly over the player, each helicopter on its own side
      const ang = h.phase + (i * Math.PI * 2) / Math.max(1, this.helicopters.length);
      const tx = this.x + Math.cos(ang) * 22, ty = this.y + Math.sin(ang) * 22;
      const dx = tx - h.x, dy = ty - h.y, dl = Math.hypot(dx, dy);
      const step = Math.min(dl, HELI_SPEED * dt);
      if (dl > 0.001) {
        h.x += (dx / dl) * step; h.y += (dy / dl) * step;
        let da = Math.atan2(dy, dx) - h.a; da = Math.atan2(Math.sin(da), Math.cos(da));
        if (dl > 5) h.a += da * (1 - Math.exp(-dt * 4));
      }
      h.alt += (85 - h.alt) * (1 - Math.exp(-dt * 0.8));
    });
  }

  // People walk along the pavements and choose a way at each corner; they step out of a car's way.
  private movePeople(dt: number) {
    const r = this.pedRng;
    const car = this.onFoot ? null : { x: this.x, y: this.y };
    for (const p of this.people) {
      let move = p.speed * dt;
      for (let guard = 0; guard < 3 && move > 0; guard++) {
        const h = p.axis === "h";
        const along = h ? p.x : p.y;
        const lim = h ? WORLD_W : WORLD_H;
        // the next corner ahead: a crossing road's pavement line
        const cross = h ? this.vRoads : this.hRoads;
        let next = p.dir > 0 ? lim - 30 : 30, ci = -1, cs: 1 | -1 = 1;
        for (let k = 0; k < cross.length; k++)
          for (const sd of [-1, 1] as const) {
            const c = cross[k] + sd * PED_OFF;
            if ((c - along) * p.dir > 0.01 && (c - next) * p.dir < 0) { next = c; ci = k; cs = sd; }
          }
        const left = (next - along) * p.dir;
        if (left > move) { if (h) p.x += p.dir * move; else p.y += p.dir * move; break; }
        if (h) p.x = next; else p.y = next;
        move -= Math.max(0, left);
        if (ci < 0) { p.dir = (p.dir * -1) as 1 | -1; continue; } // the city's edge: turn back
        if (r() < 0.45) {
          // turn onto the crossing road's pavement, either way along it
          const myLine = (h ? this.hRoads : this.vRoads)[p.road] + p.side * PED_OFF;
          const crossLim = h ? WORLD_H : WORLD_W;
          let nd: 1 | -1 = r() < 0.5 ? 1 : -1;
          if (myLine + nd * 60 < 30 || myLine + nd * 60 > crossLim - 30) nd = (nd * -1) as 1 | -1;
          p.axis = h ? "v" : "h"; p.road = ci; p.side = cs; p.dir = nd;
        }
      }
      const ta = p.axis === "h" ? (p.dir > 0 ? 0 : Math.PI) : (p.dir > 0 ? Math.PI / 2 : -Math.PI / 2);
      let da = ta - p.a; da = Math.atan2(Math.sin(da), Math.cos(da));
      p.a += da * (1 - Math.exp(-dt * 10));
      if (car) {
        const dx = p.x - car.x, dy = p.y - car.y, d = Math.hypot(dx, dy);
        if (d < 16 && d > 0.01) { p.x = car.x + (dx / d) * 16; p.y = car.y + (dy / d) * 16; }
      }
    }
  }

  toggleCamera() {
    this.cameraMode = this.cameraMode === "chase" ? "first" : "chase";
    this.drawNow = true;
  }

  // picks up the current package, exactly as reaching it does
  debugPickup() {
    if (!this.started || this.over || !this.pickup) return;
    this.pickUp();
  }
  private pickUp() {
    if (!this.pickup) return;
    this.target = this.pickSpot([this.pickup, { x: this.x, y: this.y }], 260, 900);
    this.pickup = null;
    this.pickedAt = this.elapsed;
    this.message("Package picked up! Deliver it to the green target.");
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

  keyDown(k: Key) {
    // E and C act once when they go down, not while held
    if (!this.keys.has(k)) {
      if (k === "e") this.toggleCar();
      else if (k === "c") this.toggleCamera();
    }
    this.keys.add(k);
  }
  keyUp(k: Key) { if (!(this.pressCount.get(k)! > 0)) this.keys.delete(k); }

  // hold one key, or several together, for ms milliseconds
  press(key: unknown, ms: number): Promise<void> {
    const list = (Array.isArray(key) ? key : [key]).map(normKey).filter((k): k is Key => k !== null);
    const ks = [...new Set(list)];
    for (const k of ks) {
      const held = (this.pressCount.get(k) || 0) > 0;
      this.pressCount.set(k, (this.pressCount.get(k) || 0) + 1);
      if (!held) { const had = this.keys.has(k); this.keys.delete(k); this.keyDown(k); if (had) this.keys.add(k); }
    }
    return new Promise((res) => {
      setTimeout(() => {
        for (const k of ks) {
          const n = (this.pressCount.get(k) || 1) - 1;
          this.pressCount.set(k, n);
          if (n <= 0) this.keys.delete(k);
        }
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
      world: { width: WORLD_W, height: WORLD_H },
      onFoot: this.onFoot,
      carId: this.carId,
      cars: this.cars.map((c) => ({ id: c.id, x: c.x, y: c.y, occupied: c.occupied })),
      carrying: this.carrying,
      cameraMode: this.cameraMode,
      cameraDistance: Math.hypot(this.cam.x - this.x, this.cam.y, this.cam.z - this.y),
      people: this.people.map((p) => ({ x: p.x, y: p.y })),
      wanted: this.wanted,
      arrests: this.arrests,
      helicopters: this.helicopters.map((h) => ({ x: h.x, y: h.y })),
      stores: this.stores.map((s) => ({ kind: s.kind, x: s.x, y: s.y })),
      weapon: this.weapon,
    };
  }

  // How far back the camera can sit behind the car before a building gets in the way.
  private clearBehind(ang: number): number {
    const cx = Math.cos(ang), cy = Math.sin(ang);
    const maxBack = this.onFoot ? FOOT_BACK : CAM_BACK;
    for (let d = 8; d <= maxBack; d += 4) {
      const px = this.x - cx * d, py = this.y - cy * d;
      if (px < -40 || py < -40 || px > WORLD_W + 40 || py > WORLD_H + 40) return d;
      // only buildings tall enough to hide the car get in the camera's way (not water or parks)
      for (const b of this.near(px, py))
        if (((b as Rect).height ?? 0) > 0 && px > b.x - 2 && px < b.x + b.w + 2 && py > b.y - 2 && py < b.y + b.h + 2)
          return Math.max(30, d - 6);
    }
    return maxBack;
  }

  private placeCamera() {
    const ca = this.camAngle;
    const k = this.camDist / CAM_BACK;
    const px = this.x + this.focusOff.x, py = this.y + this.focusOff.y;
    const chase = { x: px - Math.cos(ca) * this.camDist, y: CAM_HEIGHT * (0.55 + 0.45 * k) * (this.onFoot ? 0.75 : 1), z: py - Math.sin(ca) * this.camDist };
    const chaseLook = { x: px + Math.cos(ca) * CAM_LOOK_AHEAD, y: 0, z: py + Math.sin(ca) * CAM_LOOK_AHEAD };
    const m = this.fpMix * this.fpMix * (3 - 2 * this.fpMix);
    if (m <= 0) { this.cam = chase; this.camLook = chaseLook; return; }
    // first person: from the driver's seat, or from the eyes of the player on foot
    const fx = Math.cos(this.a), fy = Math.sin(this.a), rx = -fy, ry = fx;
    const eye = this.onFoot
      ? { x: px + fx * 0.5, y: 8.5, z: py + fy * 0.5 }
      : { x: px + fx * EYE_BACK - rx * EYE_LEFT, y: EYE_H, z: py + fy * EYE_BACK - ry * EYE_LEFT };
    const look = { x: eye.x + fx * 100, y: this.onFoot ? 4 : 3, z: eye.z + fy * 100 };
    const L = (a: number, b: number) => a + (b - a) * m;
    this.cam = { x: L(chase.x, eye.x), y: L(chase.y, eye.y), z: L(chase.z, eye.z) };
    this.camLook = { x: L(chaseLook.x, look.x), y: L(chaseLook.y, look.y), z: L(chaseLook.z, look.z) };
  }

  snapCamera() {
    this.camAngle = this.a;
    this.camDist = this.clearBehind(this.a);
    this.fpMix = this.cameraMode === "first" ? 1 : 0;
    this.placeCamera();
  }

  updateCamera(dt: number) {
    // switch views over about a quarter of a second
    const fpWant = this.cameraMode === "first" ? 1 : 0;
    const dm = fpWant - this.fpMix, maxDm = dt / 0.25;
    this.fpMix = Math.abs(dm) <= maxDm ? fpWant : this.fpMix + Math.sign(dm) * maxDm;
    const decay = Math.exp(-dt * 7);
    this.focusOff.x *= decay; this.focusOff.y *= decay;
    if (Math.hypot(this.focusOff.x, this.focusOff.y) < 0.01) this.focusOff = { x: 0, y: 0 };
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

    const up = this.keys.has("ArrowUp"), down = this.keys.has("ArrowDown");
    const left = this.keys.has("ArrowLeft"), right = this.keys.has("ArrowRight");
    if (this.onFoot) this.walk(dt, up, down, left, right);
    else this.drive(dt, up, down, left, right);
    this.syncCar();
    this.moveTraffic(dt);
    this.movePeople(dt);

    // packages
    if (this.pickup && Math.hypot(this.x - this.pickup.x, this.y - this.pickup.y) < PICK_R) {
      this.pickUp();
    } else if (this.target && Math.hypot(this.x - this.target.x, this.y - this.target.y) < PICK_R) {
      const s = Math.floor(this.elapsed - this.pickedAt);
      if (this.deliveries < MAX_DELIVERIES) {
        const pts = 100 + Math.max(0, 50 - 5 * s);
        this.score += pts;
        this.message(`Delivered in ${s}s: +${pts}`);
      } else this.message("Delivered (no more points this round)");
      this.deliveries++;
      this.pickup = this.pickSpot([this.target, { x: this.x, y: this.y }], 200, 800);
      this.target = null;
    }

    // police
    if (this.speed > SPEED_LIMIT) this.chaseTimer = 2.0;
    else this.chaseTimer = Math.max(0, this.chaseTimer - dt);
    this.distAge += dt;
    if (this.chasing) {
      if (this.distAge > 0.15) { this.computeDist(); this.distAge = 0; }
      const reach = this.onFoot ? FOOT_R + 13 : CAR_R + 11;
      for (const p of this.police) {
        this.movePolice(p, dt);
        if (Math.hypot(p.x - this.x, p.y - this.y) >= reach) continue;
        const slow = this.onFoot || Math.abs(this.speed) <= ARREST_SPEED;
        if (this.wanted > 0 && slow) { this.arrest(); break; }
        if (this.chaseTimer > 0) { this.catchPlayer(); break; }
      }
      if (this.over) return;
    }
    // wanted level: helicopters from level 3, and it slowly cools off while no police is close
    if (this.wanted > 0) {
      const seen = this.police.some((p) => Math.hypot(p.x - this.x, p.y - this.y) < 320)
        || this.helicopters.some((h) => Math.hypot(h.x - this.x, h.y - this.y) < 200);
      this.unseen = seen ? 0 : this.unseen + dt;
      if (this.unseen > 20) { this.wanted--; this.unseen = 0; if (this.wanted === 0) this.message("The police lost track of you."); }
    }
    this.moveHelicopters(dt);
  }

  // car controls
  private drive(dt: number, up: boolean, down: boolean, left: boolean, right: boolean) {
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
  }

  // on foot: Up walks forward, Down steps back, Left/Right turn, Shift runs
  private walk(dt: number, up: boolean, down: boolean, left: boolean, right: boolean) {
    const run = this.keys.has("Shift");
    const dir = (right ? 1 : 0) - (left ? 1 : 0);
    const ds = dir - this.steer, maxDs = 10 * dt;
    this.steer = Math.abs(ds) <= maxDs ? dir : this.steer + Math.sign(ds) * maxDs;
    if (this.steer !== 0) {
      this.a += this.steer * 3.2 * dt;
      this.a = Math.atan2(Math.sin(this.a), Math.cos(this.a));
    }
    const want = up ? (run ? RUN : WALK) : down ? -WALK * 0.6 : 0;
    const dv = want - this.speed, maxDv = 700 * dt;
    this.speed = Math.abs(dv) <= maxDv ? want : this.speed + Math.sign(dv) * maxDv;
    if (this.speed === 0) return;
    const nx = this.x + Math.cos(this.a) * this.speed * dt;
    const ny = this.y + Math.sin(this.a) * this.speed * dt;
    // walls stop a person but they slide along them; nobody gets stuck inside one
    if (!this.blocked(nx, ny, FOOT_R) || this.blocked(this.x, this.y, FOOT_R)) { this.x = nx; this.y = ny; }
    else if (!this.blocked(nx, this.y, FOOT_R)) this.x = nx;
    else if (!this.blocked(this.x, ny, FOOT_R)) this.y = ny;
    this.x = Math.max(0, Math.min(WORLD_W, this.x));
    this.y = Math.max(0, Math.min(WORLD_H, this.y));
  }

  // where a lane runs: the cross coordinate of its line
  private laneLine(axis: "h" | "v", road: number, dir: 1 | -1) {
    return axis === "h" ? this.hRoads[road] + dir * LANE : this.vRoads[road] - dir * LANE;
  }

  // Traffic drives in the right-hand lane, picks a way at each junction, turns round at the city's
  // edge, and waits behind the player or another car in its way.
  private moveTraffic(dt: number) {
    const r = this.trafficRng;
    for (const c of this.cars) {
      const ln = c.lane;
      if (!ln || c.occupied) continue;
      const h = ln.axis === "h";
      const fx = Math.cos(c.a), fy = Math.sin(c.a);
      // anything just ahead in the lane?
      let blocked = false;
      const ahead = (x: number, y: number, len: number) => {
        const dx = x - c.x, dy = y - c.y;
        const fwd = dx * fx + dy * fy, side = Math.abs(-dx * fy + dy * fx);
        return fwd > 0 && fwd < len && side < 13;
      };
      if (ahead(this.x, this.y, this.onFoot ? 26 : 34)) blocked = true;
      if (!blocked) for (const o of this.cars) {
        if (o === c) continue;
        if (ahead(o.x, o.y, 32) && (o.occupied || !o.lane || Math.cos(o.a - c.a) > 0.3)) { blocked = true; break; }
      }
      if (blocked) c.blockedFor += dt; else c.blockedFor = 0;
      // after a long wait, edge past whatever is in the way
      const want = blocked && c.blockedFor < 4 ? 0 : TRAFFIC_SPEED;
      const dv = want - c.speed, maxDv = (want < c.speed ? 260 : 90) * dt;
      c.speed = Math.abs(dv) <= maxDv ? want : c.speed + Math.sign(dv) * maxDv;
      // turn the body gradually toward the lane's direction
      const target = h ? (ln.dir > 0 ? 0 : Math.PI) : (ln.dir > 0 ? Math.PI / 2 : -Math.PI / 2);
      let da = target - c.a; da = Math.atan2(Math.sin(da), Math.cos(da));
      c.a += da * (1 - Math.exp(-dt * 8));
      if (c.speed <= 0) continue;
      let move = c.speed * dt;
      for (let guard = 0; guard < 3 && move > 0; guard++) {
        const h = ln.axis === "h"; // (it changes when the car turns)
        const along = h ? c.x : c.y;
        if (ln.turnAt === null) {
          // the next junction ahead and the way to go there
          const cross = h ? this.vRoads : this.hRoads;
          const lim = h ? WORLD_W : WORLD_H;
          let ci = -1;
          for (let k = 0; k < cross.length; k++) {
            const t = cross[k];
            if ((t - along) * ln.dir > LANE + 1 && (ci < 0 || (t - cross[ci]) * ln.dir < 0)) ci = k;
          }
          const options: { axis: "h" | "v"; road: number; dir: 1 | -1 }[] = [];
          if (ci >= 0) {
            const nextAlong = cross[ci] + ln.dir * 200;
            if (nextAlong > 40 && nextAlong < lim - 40) options.push({ axis: ln.axis, road: ln.road, dir: ln.dir }, { axis: ln.axis, road: ln.road, dir: ln.dir });
            const myCoord = h ? this.hRoads[ln.road] : this.vRoads[ln.road];
            const crossLen = h ? WORLD_H : WORLD_W;
            for (const d of [1, -1] as const) if (myCoord + d * 120 > 40 && myCoord + d * 120 < crossLen - 40) options.push({ axis: h ? "v" : "h", road: ci, dir: d });
          }
          if (!options.length) {
            // nowhere ahead: turn round into the other lane here
            ln.dir = (ln.dir * -1) as 1 | -1;
            if (h) c.y = this.laneLine("h", ln.road, ln.dir); else c.x = this.laneLine("v", ln.road, ln.dir);
            c.a += Math.PI;
            break;
          }
          const pick = options[Math.floor(r() * options.length)];
          if (pick.axis === ln.axis) { ln.turnAt = cross[ci] + ln.dir * (ROAD / 2 + 2); ln.next = null; }
          else { ln.turnAt = this.laneLine(pick.axis, pick.road, pick.dir); ln.next = pick; }
        }
        const left = (ln.turnAt - along) * ln.dir;
        if (left > move) {
          if (h) c.x += ln.dir * move; else c.y += ln.dir * move;
          move = 0;
        } else {
          const rest = move - Math.max(0, left);
          if (h) c.x = ln.turnAt; else c.y = ln.turnAt;
          if (ln.next) {
            const n = ln.next;
            ln.axis = n.axis; ln.road = n.road; ln.dir = n.dir;
            if (n.axis === "h") c.y = this.laneLine("h", n.road, n.dir); else c.x = this.laneLine("v", n.road, n.dir);
          }
          ln.turnAt = null; ln.next = null;
          move = rest;
        }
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
    let step = (POLICE_SPEED + 8 * this.wanted) * dt;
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
    const chase = this.chasing;
    const msg = this.msgTimer > 0 && this.started && !this.over;
    return [this.score, Math.ceil(this.timeLeft), this.lives, this.deliveries, Math.round(Math.abs(this.speed) / 3),
      this.speed > SPEED_LIMIT, chase, msg, this.started, this.over, this.lastMsg, this.onFoot, this.carrying, this.cameraMode,
      this.wanted, this.weapon, !!this.nearStore()].join("|");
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
    if (this.chasing) {
      ctx.fillStyle = "#ff5a5a"; ctx.textAlign = "right"; ctx.fillText(this.wanted > 0 ? "POLICE HUNT!" : "POLICE CHASE!", 942, 23);
    }
    if (this.started && !this.over) {
      // wanted level: five stars under the top bar, on the right
      ctx.fillStyle = "rgba(10,12,16,0.6)"; ctx.fillRect(W - 8 - 196, 40, 196, 22);
      ctx.font = "bold 13px sans-serif"; ctx.textAlign = "left";
      ctx.fillStyle = this.wanted > 0 ? "#ffd25a" : "#c8c8c8"; ctx.fillText("WANTED", W - 196, 51);
      ctx.font = "bold 17px sans-serif";
      for (let i = 0; i < MAX_WANTED; i++) {
        ctx.fillStyle = i < this.wanted ? "#ffd25a" : "rgba(255,255,255,0.25)";
        ctx.fillText("★", W - 136 + i * 24, 51);
      }
      ctx.font = "bold 16px sans-serif";
    }
    if (this.started && !this.over) {
      // what the player is doing, under the top bar
      const status = `${this.nearStore() ? "At the weapons store (E: steal a weapon)" : this.onFoot ? "On foot (E: get in a car, Shift: run)" : "Driving (E: get out)"}${this.carrying ? " · carrying a package" : ""}${this.weapon ? ` · armed: ${this.weapon}` : ""} · C: ${this.cameraMode === "first" ? "first-person" : "chase"} view`;
      ctx.font = "bold 13px sans-serif"; ctx.textAlign = "left";
      const tw = ctx.measureText(status).width;
      ctx.fillStyle = "rgba(10,12,16,0.6)"; ctx.fillRect(8, 40, tw + 16, 20);
      ctx.fillStyle = this.carrying ? "#ffc35a" : "#e8e8e8"; ctx.fillText(status, 16, 50);
      ctx.font = "bold 16px sans-serif";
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
