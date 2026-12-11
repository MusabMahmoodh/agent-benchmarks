// The city's fixed geometry: ground, roads and their markings, pavements, buildings, parks, street furniture.
// It also lists what stands in the sun's way, from which the ground's shadows are drawn.
import { MeshBuilder, hexRgb, type RGB, type Mat, M_PLAIN, M_WALL, M_ROAD, M_GLOW, M_GROUND, M_WATER, M_BRICK, M_SHOP, M_PAVE, M_SIGN, M_ROOF } from "./mesh";
import { rng, SIGN_COLS, SIGN_ROWS, SIGN_COUNT, type Caster } from "./textures";

export type CityScene = { cols: number; rows: number; tile: number; kind: number[][]; colors: string[][]; heights: number[][] };

const K_ROAD = 1, K_BRIDGE = 2, K_WATER = 3, K_PARK = 4;
export const WATER_Z = -5;
/** Where the upper storeys start, and how tall a storey and the ground floor are. */
export const SHOP_Z = 1.2, SHOP_H = 10, STOREY = 8;

const mixc = (a: RGB, b: RGB, t: number): RGB => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const mul = (a: RGB, k: number): RGB => [a[0] * k, a[1] * k, a[2] * k];

/** A tree: a trunk and a crown, round or pointed. */
function tree(mb: MeshBuilder, cast: Caster[], x: number, y: number, z: number, size: number, r: () => number, detail = 1) {
  const trunk: RGB = [0.36 + 0.06 * r(), 0.26, 0.17];
  const g = 0.5 + 0.18 * r();
  const leaf: RGB = [0.22 + 0.14 * r(), g, 0.16 + 0.08 * r()];
  if (r() < 0.22) {
    // a conifer: two cones
    const th = 2.5 * size, rad = 3.2 * size, hh = 13 * size;
    mb.prism(x, y, z, 0.5 * size, th, 4, trunk);
    const dark = mul(leaf, 0.75);
    for (const [z0, rr, h] of [[z + th, rad, hh * 0.6], [z + th + hh * 0.35, rad * 0.7, hh * 0.65]]) {
      const n = 6;
      for (let i = 0; i < n; i++) {
        const a0 = (i / n) * 6.2832, a1 = ((i + 1) / n) * 6.2832;
        mb.poly([[x + Math.cos(a0) * rr, y + Math.sin(a0) * rr, z0], [x + Math.cos(a1) * rr, y + Math.sin(a1) * rr, z0], [x, y, z0 + h]], i % 2 ? dark : mul(dark, 1.12), M_PLAIN, [x, y, z0]);
      }
    }
    cast.push({ t: 1, x, y, z: z + th + hh * 0.3, r: rad * 0.8 }, { t: 1, x, y, z: z + th + hh * 0.7, r: rad * 0.45 });
    return;
  }
  const th = (5 + 3 * r()) * size, rx = (4 + 2 * r()) * size, rz = (3.6 + 2 * r()) * size;
  mb.prism(x, y, z, 0.6 * size, th, detail ? 5 : 4, trunk);
  const cz = z + th + rz * 0.62;
  mb.ellipsoid(x, y, cz, rx, rx * (0.85 + 0.3 * r()), rz, detail ? 8 : 6, detail ? 5 : 4, (_nx, _ny, nz): Mat => [mul(leaf, 0.9 + 0.22 * nz), M_PLAIN]);
  if (detail && r() < 0.5) {
    const a = r() * 6.28;
    mb.ellipsoid(x + Math.cos(a) * rx * 0.6, y + Math.sin(a) * rx * 0.6, cz - rz * 0.25, rx * 0.62, rx * 0.62, rz * 0.6, 5, 3, (_nx, _ny, nz): Mat => [mul(leaf, 0.9 + 0.3 * nz), M_PLAIN]);
  }
  cast.push({ t: 1, x, y, z: cz, r: rx * 0.95 }, { t: 2, x, y, z: th, w: 1.1 * size });
}

/** A sign from the sheet of signs, as a flat rectangle: `a` is its bottom-left corner, `u` runs along it, `up` up it. */
export function sign(mb: MeshBuilder, idx: number, a: number[], u: number[], up: number[], n: number[]) {
  const i = idx;
  const u1 = (i % SIGN_COLS) / SIGN_COLS, u0 = u1 + 1 / SIGN_COLS; // the view is mirrored, so the sheet runs right to left
  const v1 = Math.floor(i / SIGN_COLS) / SIGN_ROWS, v0 = v1 + 1 / SIGN_ROWS; // the canvas's top row is v = 0
  const p00 = a, p10 = [a[0] + u[0], a[1] + u[1], a[2] + u[2]];
  const p11 = [p10[0] + up[0], p10[1] + up[1], p10[2] + up[2]], p01 = [a[0] + up[0], a[1] + up[1], a[2] + up[2]];
  mb.v(p00, n, [u0, v0, 1], M_SIGN); mb.v(p10, n, [u1, v0, 1], M_SIGN); mb.v(p11, n, [u1, v1, 1], M_SIGN);
  mb.v(p00, n, [u0, v0, 1], M_SIGN); mb.v(p11, n, [u1, v1, 1], M_SIGN); mb.v(p01, n, [u0, v1, 1], M_SIGN);
}

/** A street lamp at (x, y) whose arm reaches out along (dx, dy). */
function lamp(mb: MeshBuilder, cast: Caster[], x: number, y: number, z: number, dx: number, dy: number) {
  const metal: RGB = [0.24, 0.26, 0.28];
  mb.prism(x, y, z, 0.32, 15, 4, metal);
  mb.beam([x, y, z + 14.8], [x + dx * 4.6, y + dy * 4.6, z + 15.6], 0.3, 0.3, metal);
  mb.box(x + dx * 4.4, y + dy * 4.4, z + 15.1, dx ? 2.2 : 1.1, dx ? 1.1 : 2.2, 0.5, 0, [0.3, 0.32, 0.34]);
  mb.box(x + dx * 4.4, y + dy * 4.4, z + 14.85, dx ? 1.7 : 0.8, dx ? 0.8 : 1.7, 0.25, 0, [1, 0.95, 0.78], M_GLOW, undefined, undefined, true);
  cast.push({ t: 2, x, y, z: z + 15, w: 0.5 }, { t: 1, x: x + dx * 4.4, y: y + dy * 4.4, z: z + 15, r: 1 });
}

/** Traffic lights on a post at a street corner. */
function trafficLight(mb: MeshBuilder, cast: Caster[], x: number, y: number, z: number, phase: number) {
  const metal: RGB = [0.2, 0.21, 0.22];
  mb.prism(x, y, z, 0.3, 9.4, 4, metal);
  mb.box(x, y, z + 9.4, 1.3, 1.3, 3.6, 0, [0.1, 0.1, 0.11]);
  const red: RGB = [1, 0.16, 0.12], amber: RGB = [0.45, 0.33, 0.08], green: RGB = [0.2, 1, 0.45];
  const dimR: RGB = [0.36, 0.07, 0.06], dimG: RGB = [0.06, 0.3, 0.14];
  // lenses facing the two streets: one street has red, the other green
  mb.box(x, y, z + 12, 1.5, 0.6, 0.6, 0, phase ? red : dimR, phase ? M_GLOW : M_PLAIN);
  mb.box(x, y, z + 11, 1.5, 0.6, 0.6, 0, amber);
  mb.box(x, y, z + 10, 1.5, 0.6, 0.6, 0, phase ? dimG : green, phase ? M_PLAIN : M_GLOW);
  mb.box(x, y, z + 12, 0.6, 1.5, 0.6, 0, phase ? dimR : red, phase ? M_PLAIN : M_GLOW);
  mb.box(x, y, z + 11, 0.6, 1.5, 0.6, 0, amber);
  mb.box(x, y, z + 10, 0.6, 1.5, 0.6, 0, phase ? green : dimG, phase ? M_GLOW : M_PLAIN);
  cast.push({ t: 2, x, y, z: z + 12, w: 0.7 });
}

export type CityChunk = { mesh: MeshBuilder; detail: MeshBuilder; x0: number; y0: number; x1: number; y1: number };

export function buildCity(s: CityScene, chunkTiles: number): { global: MeshBuilder; chunks: CityChunk[]; casters: Caster[]; lamps: number } {
  const casters: Caster[] = [];
  const T = s.tile;
  const chunks: CityChunk[] = [];
  let lamps = 0;
  const K = (r: number, c: number) => (r < 0 || c < 0 || r >= s.rows || c >= s.cols ? -1 : s.kind[r][c]);
  const drive = (r: number, c: number) => K(r, c) === K_ROAD || K(r, c) === K_BRIDGE;
  const wet = (r: number, c: number) => K(r, c) === K_WATER || K(r, c) === K_BRIDGE;
  // The avenue is two tiles wide. A driving tile is one half of it when the tile above or below is a
  // driving tile that also runs east-west: +1 when the other half lies below (south), -1 above, else 0.
  const ewRun = (r: number, c: number) => drive(r, c) && (drive(r, c - 1) || drive(r, c + 1));
  const avenueHalf = (r: number, c: number) => (!ewRun(r, c) ? 0 : ewRun(r + 1, c) ? 1 : ewRun(r - 1, c) ? -1 : 0);
  const asphalt: RGB = [0.3, 0.31, 0.33];
  const deck: RGB = [0.4, 0.4, 0.4];
  const walk: RGB = [0.78, 0.76, 0.71];
  const curb: RGB = [0.56, 0.55, 0.52];
  const yellow: RGB = [0.95, 0.78, 0.25];
  const white: RGB = [0.92, 0.92, 0.9];
  const stone: RGB = [0.5, 0.47, 0.42];
  const rail: RGB = [0.82, 0.8, 0.74];
  const water: RGB = [0.13, 0.33, 0.45];
  const up = [0, 0, 1];
  const DIRS: [number, number][] = [[1, 0], [0, 1], [-1, 0], [0, -1]]; // [dc, dr]

  const tileMesh = (mb: MeshBuilder, dt: MeshBuilder, r: number, c: number) => {
    const x = c * T, y = r * T;
    const k = s.kind[r][c];
    const rnd = rng(r * 7919 + c * 104729 + 13);
    // a flat rectangle on the ground; `sw` swaps x and y within the tile (for streets that run north-south)
    const flat = (ax: number, ay: number, bx: number, by: number, z: number, col: RGB, m: number, sw = false, to: MeshBuilder = mb) => {
      if (sw) { let t = ax; ax = ay; ay = t; t = bx; bx = by; by = t; }
      to.quad([x + ax, y + ay, z], [x + bx, y + ay, z], [x + bx, y + by, z], [x + ax, y + by, z], up, col, m);
    };
    // the side of a raised slab (sidewalk, park) where it meets lower ground
    const sides = (z0: number, z1: number, col: RGB, low: (r: number, c: number) => boolean) => {
      if (low(r - 1, c)) mb.quad([x, y, z0], [x + T, y, z0], [x + T, y, z1], [x, y, z1], [0, -1, 0], col, M_PLAIN);
      if (low(r + 1, c)) mb.quad([x, y + T, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x, y + T, z1], [0, 1, 0], col, M_PLAIN);
      if (low(r, c - 1)) mb.quad([x, y, z0], [x, y + T, z0], [x, y + T, z1], [x, y, z1], [-1, 0, 0], col, M_PLAIN);
      if (low(r, c + 1)) mb.quad([x + T, y, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x + T, y, z1], [1, 0, 0], col, M_PLAIN);
    };
    const markings = (ew: boolean, z: number) => {
      const sw = !ew;
      // double yellow line in the middle, dashed white lane lines, solid white edge lines
      flat(0, T / 2 - 0.75, T, T / 2 - 0.3, z, yellow, M_ROAD, sw);
      flat(0, T / 2 + 0.3, T, T / 2 + 0.75, z, yellow, M_ROAD, sw);
      for (const o of [3, 23]) {
        flat(o, T / 2 - 10.2, o + 10, T / 2 - 9.8, z, white, M_ROAD, sw, dt);
        flat(o, T / 2 + 9.8, o + 10, T / 2 + 10.2, z, white, M_ROAD, sw, dt);
      }
      flat(0, 1.2, T, 1.7, z, white, M_ROAD, sw);
      flat(0, T - 1.7, T, T - 1.2, z, white, M_ROAD, sw);
    };

    if (k === K_WATER || k === K_BRIDGE) {
      mb.quad([x, y, WATER_Z], [x + T, y, WATER_Z], [x + T, y + T, WATER_Z], [x, y + T, WATER_Z], up, water, M_WATER);
      // embankment walls where the water meets land
      const z0 = WATER_Z, z1 = 0;
      if (!wet(r - 1, c) && r > 0) mb.quad([x, y, z0], [x + T, y, z0], [x + T, y, z1], [x, y, z1], [0, 1, 0], stone, M_PLAIN);
      if (!wet(r + 1, c) && r < s.rows - 1) mb.quad([x, y + T, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x, y + T, z1], [0, -1, 0], stone, M_PLAIN);
      if (!wet(r, c - 1) && c > 0) mb.quad([x, y, z0], [x, y + T, z0], [x, y + T, z1], [x, y, z1], [1, 0, 0], stone, M_PLAIN);
      if (!wet(r, c + 1) && c < s.cols - 1) mb.quad([x + T, y, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x + T, y, z1], [-1, 0, 0], stone, M_PLAIN);
    }
    // one half of the avenue: a solid edge line on the outer side, a dashed lane line, and one of the
    // two yellow lines along the middle of the avenue
    const av = k === K_ROAD || k === K_BRIDGE ? avenueHalf(r, c) : 0;
    const avenueMarkings = (z: number) => {
      if (av > 0) {
        flat(0, 1.2, T, 1.7, z, white, M_ROAD);
        flat(0, T - 0.75, T, T - 0.3, z, yellow, M_ROAD);
      } else {
        flat(0, T - 1.7, T, T - 1.2, z, white, M_ROAD);
        flat(0, 0.3, T, 0.75, z, yellow, M_ROAD);
      }
      for (const o of [3, 23]) flat(o, T / 2 - 0.2, o + 10, T / 2 + 0.2, z, white, M_ROAD, false, dt);
    };
    if (k === K_BRIDGE) {
      // deck, slab, railings and a pier
      const ew = drive(r, c - 1) || drive(r, c + 1);
      mb.box(x + T / 2, y + T / 2, -2.2, T, T, 2.2, 0, [0.55, 0.53, 0.5], M_PLAIN, deck, M_ROAD);
      mb.prism(x + T / 2, y + T / 2, WATER_Z - 1, 3.2, -WATER_Z - 1, 8, [0.5, 0.48, 0.45]);
      if (av) {
        // the avenue's bridge is two tiles wide, with a railing on its outer side only
        avenueMarkings(0.15);
        const ry = av > 0 ? y : y + T - 1.2;
        mb.box(x + T / 2, ry + 0.6, 0, T, 1.2, 3.6, 0, rail);
        casters.push({ t: 0, x0: x, y0: ry, x1: x + T, y1: ry + 1.2, z: 3.6 });
        if ((r + c) % 2 === 0) {
          lamp(dt, casters, x + T / 2, ry + 0.6, 3.6, 0, av);
          lamps++;
        }
        return;
      }
      markings(ew, 0.15);
      if (ew) {
        mb.box(x + T / 2, y + 0.6, 0, T, 1.2, 3.6, 0, rail);
        mb.box(x + T / 2, y + T - 0.6, 0, T, 1.2, 3.6, 0, rail);
        casters.push({ t: 0, x0: x, y0: y, x1: x + T, y1: y + 1.2, z: 3.6 }, { t: 0, x0: x, y0: y + T - 1.2, x1: x + T, y1: y + T, z: 3.6 });
      } else {
        mb.box(x + 0.6, y + T / 2, 0, 1.2, T, 3.6, 0, rail);
        mb.box(x + T - 0.6, y + T / 2, 0, 1.2, T, 3.6, 0, rail);
        casters.push({ t: 0, x0: x, y0: y, x1: x + 1.2, y1: y + T, z: 3.6 }, { t: 0, x0: x + T - 1.2, y0: y, x1: x + T, y1: y + T, z: 3.6 });
      }
      // lamp posts on the railings
      if ((r + c) % 2 === 0) {
        const lp = ew ? [[x + T / 2, y + 0.6, 0, 1], [x + T / 2, y + T - 0.6, 0, -1]] : [[x + 0.6, y + T / 2, 1, 0], [x + T - 0.6, y + T / 2, -1, 0]];
        for (const [lx, ly, dx, dy] of lp) {
          lamp(dt, casters, lx, ly, 3.6, dx, dy);
          lamps++;
        }
      }
      return;
    }
    if (k === K_WATER) return;
    if (k === K_ROAD) {
      flat(0, 0, T, T, 0, asphalt, M_ROAD);
      const L = drive(r, c - 1), R = drive(r, c + 1), U = drive(r - 1, c), D = drive(r + 1, c);
      const z = 0.15;
      // on the avenue, a crossing is where a street arrives on the outer side of either half
      const avCross = av !== 0 && (drive(r - av, c) || drive(r + 2 * av, c));
      if (av !== 0 && !avCross) avenueMarkings(z);
      else if ((L || R) && !(U || D)) markings(true, z);
      else if ((U || D) && !(L || R)) markings(false, z);
      else {
        // a junction: zebra crossings on the sides where streets arrive
        const zebra = (side: number) => {
          for (let i = 0; i < 5; i++) {
            const o = 9 + i * 5;
            if (side === 0) flat(1.5, o, 7.5, o + 2.2, z, white, M_ROAD, false, dt);
            else if (side === 1) flat(T - 7.5, o, T - 1.5, o + 2.2, z, white, M_ROAD, false, dt);
            else if (side === 2) flat(o, 1.5, o + 2.2, 7.5, z, white, M_ROAD, false, dt);
            else flat(o, T - 7.5, o + 2.2, T - 1.5, z, white, M_ROAD, false, dt);
          }
        };
        if (L) zebra(0);
        if (R) zebra(1);
        if (U && av >= 0) zebra(2);
        if (D && av <= 0) zebra(3);
      }
      // a low guard rail where the road ends at the water
      const guard: RGB = [0.85, 0.3, 0.2];
      if (K(r - 1, c) === K_WATER) mb.box(x + T / 2, y + 1, 0, T, 2, 3, 0, guard);
      if (K(r + 1, c) === K_WATER) mb.box(x + T / 2, y + T - 1, 0, T, 2, 3, 0, guard);
      if (K(r, c - 1) === K_WATER) mb.box(x + 1, y + T / 2, 0, 2, T, 3, 0, guard);
      if (K(r, c + 1) === K_WATER) mb.box(x + T - 1, y + T / 2, 0, 2, T, 3, 0, guard);
      return;
    }
    if (k === K_PARK) {
      const lawn: RGB = [0.36 + 0.04 * rnd(), 0.58 + 0.05 * rnd(), 0.3];
      flat(0, 0, T, T, 1, lawn, M_GROUND);
      sides(0, 1, curb, (rr, cc) => K(rr, cc) !== K_PARK);
      // gravel paths across the lawn, joining up with the next park tile
      const path: RGB = [0.86, 0.79, 0.62];
      flat(0, T / 2 - 2, T, T / 2 + 2, 1.06, path, M_PAVE);
      if ((r + c) % 2 === 0) flat(T / 2 - 2, 0, T / 2 + 2, T, 1.07, path, M_PAVE);
      // trees and bushes in the four quarters
      for (const [qx, qy] of [[10, 9], [30, 9], [10, 31], [30, 31]]) {
        const tx = x + qx + (rnd() - 0.5) * 9, ty = y + qy + (rnd() - 0.5) * 7;
        const what = rnd();
        if (what < 0.72) tree(mb, casters, tx, ty, 1, 0.85 + 0.5 * rnd(), rnd);
        else if (what < 0.9) {
          const g: RGB = [0.2, 0.44 + 0.1 * rnd(), 0.2];
          mb.ellipsoid(tx, ty, 2, 2.6, 2.2, 1.7, 5, 3, (_a, _b, nz): Mat => [mul(g, 0.85 + 0.3 * nz), M_PLAIN]);
          casters.push({ t: 1, x: tx, y: ty, z: 1.5, r: 2.2 });
        }
      }
      // a bench beside the path
      if (rnd() < 0.6) {
        const bx = x + 8 + rnd() * 24, by = y + T / 2 + (rnd() < 0.5 ? -3.2 : 3.2);
        dt.box(bx, by, 1, 4.4, 1.2, 1.1, 0, [0.45, 0.3, 0.18]);
        dt.box(bx, by + (by > y + T / 2 ? 0.5 : -0.5), 2.1, 4.4, 0.3, 1.1, 0, [0.5, 0.33, 0.2]);
      }
      // a lamp where two paths cross
      if ((r + c) % 2 === 0) {
        lamp(dt, casters, x + T / 2 + 3, y + T / 2 + 3, 1, -0.3, -0.3);
        lamps++;
      }
      return;
    }

    // ---- a building on its pavement ----
    flat(0, 0, T, T, SHOP_Z, walk, M_PAVE);
    sides(0, SHOP_Z, curb, (rr, cc) => K(rr, cc) !== 0 && K(rr, cc) !== -1);
    const h = s.heights[r][c];
    const base = hexRgb(s.colors[r][c]);
    const tall = h >= 70;
    const office = rnd() < (tall ? 0.8 : 0.22);
    // offices are pale concrete and steel; houses are warm brick
    const brickTones: RGB[] = [[0.66, 0.36, 0.28], [0.72, 0.5, 0.36], [0.56, 0.3, 0.26], [0.78, 0.68, 0.52], [0.62, 0.44, 0.34]];
    const officeTones: RGB[] = [[0.8, 0.8, 0.78], [0.66, 0.72, 0.78], [0.84, 0.78, 0.68], [0.6, 0.64, 0.68], [0.74, 0.76, 0.7]];
    const tone = (office ? officeTones : brickTones)[Math.floor(rnd() * 5)];
    const col = mixc(tone, mul(base, 1.25), 0.38);
    const M = office ? M_WALL : M_BRICK;
    const roofCol: RGB = mixc([0.42, 0.42, 0.44], mul(col, 0.7), 0.3 + 0.3 * rnd());
    // whole storeys, the roof no higher than the building's height in the game (helicopters fly just above that)
    const storeys = Math.max(1, Math.floor((h - 11.6) / STOREY));
    const upperZ = SHOP_Z + SHOP_H;
    const zAt = (n: number) => upperZ + n * STOREY + 1.6; // the top of a part with n upper storeys (and a parapet)
    type Rect = [number, number, number, number];
    // a part of the building from z0 up to z1 over the rectangle `q` (tile coordinates): walls, and a roof sunk behind a parapet
    const part = (q: Rect, z0: number, z1: number, m: number, c2: RGB = col) => {
      const X0 = x + q[0], X1 = x + q[2], Y0 = y + q[1], Y1 = y + q[3];
      mb.quad([X1, Y0, z0], [X1, Y1, z0], [X1, Y1, z1], [X1, Y0, z1], [1, 0, 0], c2, m);
      mb.quad([X0, Y1, z0], [X0, Y0, z0], [X0, Y0, z1], [X0, Y1, z1], [-1, 0, 0], c2, m);
      mb.quad([X1, Y1, z0], [X0, Y1, z0], [X0, Y1, z1], [X1, Y1, z1], [0, 1, 0], c2, m);
      mb.quad([X0, Y0, z0], [X1, Y0, z0], [X1, Y0, z1], [X0, Y0, z1], [0, -1, 0], c2, m);
    };
    const roof = (q: Rect, z1: number, c2: RGB = roofCol) => {
      mb.quad([x + q[0], y + q[1], z1 - 1], [x + q[2], y + q[1], z1 - 1], [x + q[2], y + q[3], z1 - 1], [x + q[0], y + q[3], z1 - 1], up, c2, M_ROOF);
    };
    const shade = (q: Rect, z: number) => casters.push({ t: 0, x0: x + q[0], y0: y + q[1], x1: x + q[2], y1: y + q[3], z });
    // things on a roof
    const furnish = (q: Rect, z1: number, mast: boolean) => {
      const z = z1 - 1;
      const w = q[2] - q[0], d = q[3] - q[1];
      const at = (fx: number, fy: number) => [x + q[0] + 2.5 + fx * (w - 5), y + q[1] + 2.5 + fy * (d - 5)];
      const [ax, ay] = at(rnd(), rnd());
      mb.box(ax, ay, z, 5, 4.2, 3.6, 0, mul(col, 0.8), M_PLAIN, [0.4, 0.4, 0.42]); // stair head
      const n = 1 + Math.floor(rnd() * 3);
      for (let i = 0; i < n; i++) {
        const [bx, by] = at(rnd(), rnd());
        dt.box(bx, by, z, 2.6, 2.2, 1.7, 0, [0.72, 0.73, 0.74], M_PLAIN, [0.5, 0.52, 0.54]); // air conditioning
      }
      if (!office && rnd() < 0.45 && w >= 14 && d >= 14) {
        // a water tank on legs
        const [tx, ty] = at(0.2 + 0.6 * rnd(), 0.2 + 0.6 * rnd());
        dt.box(tx, ty, z, 2.4, 2.4, 2.2, 0, [0.25, 0.22, 0.2]);
        dt.prism(tx, ty, z + 2.2, 2.3, 4.2, 7, [0.5, 0.36, 0.24]);
        dt.taper(z + 6.4, { x: tx, y: ty, lx: 4, ly: 4 }, z + 7.8, { x: tx, y: ty, lx: 0.4, ly: 0.4 }, [0.36, 0.26, 0.2]);
      }
      if (mast) {
        const [mx, my] = at(0.5, 0.5);
        mb.prism(mx, my, z, 0.35, 9, 4, [0.75, 0.75, 0.76]);
        mb.box(mx, my, z + 9, 0.9, 0.9, 0.9, 0, [1, 0.2, 0.15], M_GLOW);
      }
    };
    const full: Rect = [4, 4, T - 4, T - 4];
    // every building has a ground floor of shop fronts
    part(full, SHOP_Z, upperZ, M_SHOP);
    const top = zAt(storeys);
    const shape = rnd();
    const flip = rnd() < 0.5;
    const R4 = (a: number, b: number, c2: number, d: number): Rect => (flip ? [b, a, d, c2] : [a, b, c2, d]);
    if (tall) {
      if (shape < 0.28) {
        part(full, upperZ, top, M); roof(full, top); shade(full, top); furnish(full, top, rnd() < 0.5);
      } else if (shape < 0.56) {
        // a tower on a podium
        const pod = zAt(Math.max(1, Math.round(storeys * (0.2 + 0.2 * rnd()))));
        const q = R4(4, 12, 36, 28);
        part(full, upperZ, pod, M); roof(full, pod); shade(full, pod);
        part(q, pod - 1, top, M); roof(q, top); shade(q, top); furnish(q, top, true);
      } else if (shape < 0.8) {
        // three steps
        const z1 = zAt(Math.round(storeys * 0.5)), z2 = zAt(Math.round(storeys * 0.8));
        const q1 = R4(4, 4, 36, 28), q2: Rect = [12, 12, 28, 28];
        part(full, upperZ, z1, M); roof(full, z1); shade(full, z1);
        part(q1, z1 - 1, z2, M); roof(q1, z2); shade(q1, z2);
        part(q2, z2 - 1, top, M); roof(q2, top); shade(q2, top);
        const cx = x + 20, cy = y + 20;
        mb.taper(top - 1, { x: cx, y: cy, lx: 5, ly: 5 }, top + 6, { x: cx, y: cy, lx: 0.6, ly: 0.6 }, mul(col, 0.85));
        mb.prism(cx, cy, top + 6, 0.25, 6, 4, [0.8, 0.8, 0.8]);
      } else {
        // two slabs of different heights
        const z1 = zAt(Math.max(2, Math.round(storeys * (0.55 + 0.2 * rnd()))));
        const qa = R4(4, 4, 20, 36), qb = R4(20, 4, 36, 36);
        part(qa, upperZ, top, M); roof(qa, top); shade(qa, top); furnish(qa, top, true);
        part(qb, upperZ, z1, M, mul(col, 0.92)); roof(qb, z1); shade(qb, z1);
      }
    } else if (shape < 0.3) {
      part(full, upperZ, top, M); roof(full, top); shade(full, top); furnish(full, top, false);
    } else if (shape < 0.55) {
      // an L around a yard
      const qa = R4(4, 4, 36, 20), qb = R4(4, 20, 20, 36);
      part(qa, upperZ, top, M); roof(qa, top); shade(qa, top); furnish(qa, top, false);
      part(qb, upperZ, top, M); roof(qb, top); shade(qb, top);
      roof(full, upperZ + 1.05);
      shade(full, upperZ);
    } else if (shape < 0.8 && !office) {
      // a pitched roof
      const eave = top - 1.6;
      part(full, upperZ, eave, M);
      const tile: RGB = rnd() < 0.6 ? [0.62, 0.3, 0.22] : [0.34, 0.36, 0.42];
      const rz = eave + 7;
      const P = (px: number, py: number, z: number) => (flip ? [x + py, y + px, z] : [x + px, y + py, z]);
      const mid = P(20, 20, eave);
      mb.poly([P(3, 3, eave - 0.6), P(37, 3, eave - 0.6), P(37, 20, rz), P(3, 20, rz)], tile, M_PLAIN, mid);
      mb.poly([P(3, 37, eave - 0.6), P(37, 37, eave - 0.6), P(37, 20, rz), P(3, 20, rz)], mul(tile, 0.92), M_PLAIN, mid);
      mb.poly([P(4, 4, eave), P(4, 36, eave), P(4, 20, rz)], mul(col, 0.95), M_PLAIN, mid);
      mb.poly([P(36, 4, eave), P(36, 36, eave), P(36, 20, rz)], mul(col, 0.95), M_PLAIN, mid);
      // a chimney
      const ch = P(10 + rnd() * 18, 13, 0);
      mb.box(ch[0], ch[1], eave + 1, 2.4, 2.4, 6.5, 0, mul(col, 0.8));
      shade(full, eave + 4.5);
    } else {
      // two halves of different heights
      const z1 = zAt(Math.max(0, storeys - 1 - Math.floor(rnd() * 2)));
      const qa = R4(4, 4, 36, 20), qb = R4(4, 20, 36, 36);
      part(qa, upperZ, top, M); roof(qa, top); shade(qa, top); furnish(qa, top, false);
      part(qb, upperZ, z1, M, mul(col, 0.9)); roof(qb, z1); shade(qb, z1);
    }

    // ---- the street side of the pavement ----
    for (let d = 0; d < 4; d++) {
      const [dc, dr] = DIRS[d];
      if (K(r + dr, c + dc) !== K_ROAD) continue;
      // a point on this side: `along` runs along the kerb (0..T), `inn` is the distance in from the kerb
      const at = (along: number, inn: number): [number, number] =>
        dc ? [x + (dc > 0 ? T - inn : inn), y + along] : [x + along, y + (dr > 0 ? T - inn : inn)];
      const pick = (r * 3 + c * 5 + d) % 3;
      if (pick === 0) {
        const [lx, ly] = at(T / 2, 1.3);
        lamp(dt, casters, lx, ly, SHOP_Z, dc, dr);
        lamps++;
      } else if (pick === 1) {
        const [tx, ty] = at(8 + rnd() * 24, 1.9);
        tree(dt, casters, tx, ty, SHOP_Z, 0.62 + 0.14 * rnd(), rnd, 0);
      } else if (rnd() < 0.5) {
        // a litter bin or a post box
        const [bx, by] = at(6 + rnd() * 28, 1.6);
        if (rnd() < 0.5) dt.prism(bx, by, SHOP_Z, 0.7, 2.2, 6, [0.16, 0.3, 0.2]);
        else dt.box(bx, by, SHOP_Z, 1.2, 1.2, 2.8, 0, [0.75, 0.12, 0.1]);
      }
      // a shop sign above the shop front
      if (rnd() < 0.7) {
        const wdt = 11, hgt = wdt / 4;
        const a0 = 8 + Math.floor(rnd() * 2) * 16 - wdt / 2 + 4;
        const z0 = SHOP_Z + SHOP_H - 2.2 + rnd() * 1.2;
        const idx = Math.floor(rnd() * SIGN_COUNT);
        const out = 3.7; // just proud of the wall
        // the sheet's left edge must be on the reader's left: the projection mirrors x, so run each sign accordingly
        if (d === 0) sign(dt, idx, [x + T - out, y + a0, z0], [0, wdt, 0], [0, 0, hgt], [1, 0, 0]);
        else if (d === 2) sign(dt, idx, [x + out, y + a0 + wdt, z0], [0, -wdt, 0], [0, 0, hgt], [-1, 0, 0]);
        else if (d === 1) sign(dt, idx, [x + a0 + wdt, y + T - out, z0], [-wdt, 0, 0], [0, 0, hgt], [0, 1, 0]);
        else sign(dt, idx, [x + a0, y + out, z0], [wdt, 0, 0], [0, 0, hgt], [0, -1, 0]);
      }
    }
    // traffic lights on corners that face a junction
    if ((r + c) % 2 === 0)
      for (const [sx, sy] of [[1, 1], [-1, -1]]) {
        if (K(r + sy, c) === K_ROAD && K(r, c + sx) === K_ROAD) trafficLight(dt, casters, x + (sx > 0 ? T - 1.4 : 1.4), y + (sy > 0 ? T - 1.4 : 1.4), SHOP_Z, (r >> 1) & 1);
      }
  };

  for (let r0 = 0; r0 < s.rows; r0 += chunkTiles)
    for (let c0 = 0; c0 < s.cols; c0 += chunkTiles) {
      const c1 = Math.min(s.cols, c0 + chunkTiles), r1 = Math.min(s.rows, r0 + chunkTiles);
      const mesh = new MeshBuilder(), detail = new MeshBuilder();
      for (let r = r0; r < r1; r++) for (let c = c0; c < c1; c++) tileMesh(mesh, detail, r, c);
      chunks.push({ mesh, detail, x0: c0 * T, y0: r0 * T, x1: c1 * T, y1: r1 * T });
    }

  // Things drawn whatever the camera sees: the city's edge wall and the land around the city.
  const global = new MeshBuilder();
  {
    const W = s.cols * T, H = s.rows * T;
    const wall: RGB = [0.6, 0.57, 0.52];
    global.box(W / 2, -3, 0, W + 12, 6, 7, 0, wall);
    global.box(W / 2, H + 3, 0, W + 12, 6, 7, 0, wall);
    global.box(-3, H / 2, 0, 6, H, 7, 0, wall);
    global.box(W + 3, H / 2, 0, 6, H, 7, 0, wall);
    casters.push({ t: 0, x0: -6, y0: -6, x1: W + 6, y1: 0, z: 7 }, { t: 0, x0: -6, y0: H, x1: W + 6, y1: H + 6, z: 7 }, { t: 0, x0: -6, y0: 0, x1: 0, y1: H, z: 7 }, { t: 0, x0: W, y0: 0, x1: W + 6, y1: H, z: 7 });
    const grass: RGB = [0.4, 0.56, 0.31];
    const ext = 1600, step = 200;
    // a frame of land around the city, in pieces small enough for the haze to be worked out at their corners
    for (let gx = -ext; gx < W + ext; gx += step)
      for (let gy = -ext; gy < H + ext; gy += step) {
        if (gx >= 0 && gx + step <= W && gy >= 0 && gy + step <= H) continue;
        global.quad([gx, gy, -0.5], [gx + step, gy, -0.5], [gx + step, gy + step, -0.5], [gx, gy + step, -0.5], up, grass, M_GROUND);
      }
    // trees scattered over the land outside
    const rnd = rng(4242);
    for (let i = 0; i < 110; i++) {
      const side = Math.floor(rnd() * 4), far = 25 + rnd() * rnd() * 330, along = rnd();
      const tx = side === 0 ? -far : side === 1 ? W + far : -100 + along * (W + 200);
      const ty = side === 2 ? -far : side === 3 ? H + far : -100 + along * (H + 200);
      tree(global, casters, tx, ty, -0.5, 1 + 0.8 * rnd(), rnd, 0);
    }
  }
  return { global, chunks, casters, lamps };
}
