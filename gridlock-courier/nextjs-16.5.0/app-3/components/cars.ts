// Cars around the city (besides the police): the player's own car, parked cars and traffic that drives
// the road network in the right-hand lane. Traffic follows smooth curves (cubic Bezier segments), so it
// always stays on the road and never jumps.
import { TILE } from "./world";

export const CAR_COLORS = ["#d6453b", "#3b7fd6", "#e6e6e2", "#2f9e6a", "#8a5fc4", "#e0a020", "#3a414d", "#c86a2c"];
export const LANE_OFFSET = 10; // traffic lane centre, from the road's centre line
export const PARK_OFFSET = 24; // parked cars, from the road's centre line (next to the curb)

export type P2 = [number, number];

export interface Seg {
  p: [P2, P2, P2, P2];
  lut: number[]; // cumulative arc length at LUT_N + 1 evenly spaced t values
  len: number;
  turn: boolean; // inside an intersection, changing direction
  junction: boolean; // crossing an intersection (straight on or turning)
}

const LUT_N = 16;

export function makeSeg(p0: P2, p1: P2, p2: P2, p3: P2, turn: boolean, junction = turn): Seg {
  const p: [P2, P2, P2, P2] = [p0, p1, p2, p3];
  const lut = [0];
  let prev = bez(p, 0), len = 0;
  for (let i = 1; i <= LUT_N; i++) {
    const q = bez(p, i / LUT_N);
    len += Math.hypot(q[0] - prev[0], q[1] - prev[1]);
    lut.push(len);
    prev = q;
  }
  return { p, lut, len: Math.max(1e-6, len), turn, junction };
}

function bez(p: [P2, P2, P2, P2], t: number): P2 {
  const u = 1 - t;
  const a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
  return [a * p[0][0] + b * p[1][0] + c * p[2][0] + d * p[3][0], a * p[0][1] + b * p[1][1] + c * p[2][1] + d * p[3][1]];
}

function bezD(p: [P2, P2, P2, P2], t: number): P2 {
  const u = 1 - t;
  const a = 3 * u * u, b = 6 * u * t, c = 3 * t * t;
  return [
    a * (p[1][0] - p[0][0]) + b * (p[2][0] - p[1][0]) + c * (p[3][0] - p[2][0]),
    a * (p[1][1] - p[0][1]) + b * (p[2][1] - p[1][1]) + c * (p[3][1] - p[2][1]),
  ];
}

/** Position and heading at arc length s along the segment. */
export function segAt(seg: Seg, s: number): { x: number; y: number; angle: number } {
  s = Math.max(0, Math.min(seg.len, s));
  let i = 1;
  while (i < LUT_N && seg.lut[i] < s) i++;
  const l0 = seg.lut[i - 1], l1 = seg.lut[i];
  const t = (i - 1 + (l1 > l0 ? (s - l0) / (l1 - l0) : 0)) / LUT_N;
  const q = bez(seg.p, t), d = bezD(seg.p, t);
  return { x: q[0], y: q[1], angle: Math.atan2(d[1], d[0]) };
}

// ---------- road graph: intersections and the open road between them ----------
export interface Node { c: number; r: number; x: number; y: number; nb: (number | -1)[] } // nb by DIR index
export const DIRS: P2[] = [[1, 0], [0, 1], [-1, 0], [0, -1]]; // east, south, west, north (map y points down)

export function buildGraph(roadCols: number[], roadRows: number[], drivable: (c: number, r: number) => boolean): Node[] {
  const nodes: Node[] = [];
  const idx = new Map<string, number>();
  for (const r of roadRows) for (const c of roadCols) {
    if (!drivable(c, r) || !drivable(c + 1, r + 1)) continue;
    idx.set(`${c},${r}`, nodes.length);
    nodes.push({ c, r, x: (c + 1) * TILE, y: (r + 1) * TILE, nb: [-1, -1, -1, -1] });
  }
  for (const n of nodes) {
    const ci = roadCols.indexOf(n.c), ri = roadRows.indexOf(n.r);
    // east
    if (ci + 1 < roadCols.length) {
      const c2 = roadCols[ci + 1];
      let ok = true;
      for (let c = n.c + 2; c < c2 && ok; c++) ok = drivable(c, n.r) && drivable(c, n.r + 1);
      const j = idx.get(`${c2},${n.r}`);
      if (ok && j !== undefined) { n.nb[0] = j; nodes[j].nb[2] = nodes.indexOf(n); }
    }
    // south
    if (ri + 1 < roadRows.length) {
      const r2 = roadRows[ri + 1];
      let ok = true;
      for (let r = n.r + 2; r < r2 && ok; r++) ok = drivable(n.c, r) && drivable(n.c + 1, r);
      const j = idx.get(`${n.c},${r2}`);
      if (ok && j !== undefined) { n.nb[1] = j; nodes[j].nb[3] = nodes.indexOf(n); }
    }
  }
  return nodes;
}

const right = (d: P2): P2 => [-d[1], d[0]];
/** Where a car going in direction d enters the intersection n (in its lane). */
export function entryPt(n: Node, d: P2): P2 {
  const rt = right(d);
  return [n.x - d[0] * TILE + rt[0] * LANE_OFFSET, n.y - d[1] * TILE + rt[1] * LANE_OFFSET];
}
/** Where a car leaves the intersection n going in direction d. */
export function exitPt(n: Node, d: P2): P2 {
  const rt = right(d);
  return [n.x + d[0] * TILE + rt[0] * LANE_OFFSET, n.y + d[1] * TILE + rt[1] * LANE_OFFSET];
}

export function roadSeg(a: Node, b: Node, di: number): Seg {
  const d = DIRS[di];
  const p0 = exitPt(a, d), p3 = entryPt(b, d);
  return makeSeg(p0, [p0[0] + (p3[0] - p0[0]) / 3, p0[1] + (p3[1] - p0[1]) / 3], [p0[0] + (2 * (p3[0] - p0[0])) / 3, p0[1] + (2 * (p3[1] - p0[1])) / 3], p3, false);
}

export function turnSeg(n: Node, di: number, do_: number): Seg {
  const d = DIRS[di], d2 = DIRS[do_];
  const p0 = entryPt(n, d), p3 = exitPt(n, d2);
  let k: number;
  if (di === do_) k = Math.hypot(p3[0] - p0[0], p3[1] - p0[1]) / 3;
  else if ((di + 2) % 4 === do_) k = 34; // U-turn at a dead end
  else k = (0.55 * Math.hypot(p3[0] - p0[0], p3[1] - p0[1])) / Math.SQRT2;
  return makeSeg(p0, [p0[0] + d[0] * k, p0[1] + d[1] * k], [p3[0] - d2[0] * k, p3[1] - d2[1] * k], p3, di !== do_, true);
}

export interface Car {
  id: number;
  x: number; y: number; angle: number; speed: number;
  color: number; // index into CAR_COLORS
  driver: boolean; // an AI driver is at the wheel (traffic)
  stolen: boolean;
  // traffic driving state
  seg: Seg | null; s: number; node: number; dir: number; next: number; cruise: number;
  wait: number; ignoreUntil: number;
}
