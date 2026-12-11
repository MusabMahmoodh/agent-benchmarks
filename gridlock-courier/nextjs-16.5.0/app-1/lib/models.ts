// The game's models: cars, police cars, people and helicopters. All shapes are original and generated here.
// Model space: x forward, y sideways, z up; the origin is on the ground under the model's middle.
import { MeshBuilder, type Mat, type RGB, M_PLAIN, M_GLOW, M_GLASS, M_PAINT, M_TINT, M_TINT2, M_GLOWTINT } from "./mesh";

const WHITE: RGB = [1, 1, 1];
const TRIM: RGB = [0.07, 0.07, 0.08];
const RUBBER: RGB = [0.06, 0.06, 0.065];
const CHROME: RGB = [0.72, 0.74, 0.77];
const GLASS: RGB = [0.1, 0.15, 0.2];
const NAVY: RGB = [0.06, 0.09, 0.22];
const POLICE_WHITE: RGB = [0.94, 0.95, 0.96];

export const WHEEL_R = 1.9;

export type CarKind = "sedan" | "wagon" | "police";

export type CarModel = {
  lower: MeshBuilder; // body, bumpers, lights
  upper: MeshBuilder; // cabin with windows and roof
  interior: MeshBuilder; // what the driver sees: dashboard, pillars, roof edge
  wheels: { x: number; y: number; z: number; front: boolean }[];
  headlights: number;
  taillights: number;
  lightbar: { x: number; y: number; z: number; side: number }[]; // lens positions (police only)
  roofZ: number;
  beltZ: number;
};

// 3 x 5 pixel letters for the word on the police cars' doors
const FONT: Record<string, string[]> = {
  P: ["111", "101", "111", "100", "100"],
  O: ["111", "101", "101", "101", "111"],
  L: ["100", "100", "100", "100", "111"],
  I: ["111", "010", "010", "010", "111"],
  C: ["111", "100", "100", "100", "111"],
  E: ["111", "100", "111", "100", "111"],
};

/** Writes a word on a car's side (the plane y = const), readable from outside. */
function sideText(mb: MeshBuilder, word: string, xMid: number, y: number, zTop: number, px: number, col: RGB) {
  // The picture is mirrored (see the projection), so on the +y side the word runs towards +x.
  const dir = y > 0 ? 1 : -1;
  const len = word.length * 4 - 1;
  const n = [0, y > 0 ? 1 : -1, 0];
  word.split("").forEach((ch, i) => {
    const rows = FONT[ch];
    if (!rows) return;
    rows.forEach((row, r) => {
      for (let c = 0; c < 3; c++) {
        if (row[c] !== "1") continue;
        const u0 = (i * 4 + c - len / 2) * px, u1 = u0 + px;
        const x0 = xMid + dir * u0, x1 = xMid + dir * u1;
        const z1 = zTop - r * px, z0 = z1 - px;
        mb.quad([x0, y, z0], [x1, y, z0], [x1, y, z1], [x0, y, z1], n, col, M_PLAIN);
      }
    });
  });
}

/** A point on a four-cornered face: u runs a -> b (and d -> c), v runs a -> d. */
function bil(a: number[], b: number[], c: number[], d: number[], u: number, v: number, off: number[]): number[] {
  const o: number[] = [];
  for (let k = 0; k < 3; k++) o.push((a[k] * (1 - u) + b[k] * u) * (1 - v) + (d[k] * (1 - u) + c[k] * u) * v + off[k]);
  return o;
}

export function buildCar(kind: CarKind): CarModel {
  const lower = new MeshBuilder(), upper = new MeshBuilder(), interior = new MeshBuilder();
  const police = kind === "police";
  const wagon = kind === "wagon";
  const paint: Mat = police ? [NAVY, M_PAINT] : [WHITE, M_PAINT];
  const door: Mat = police ? [POLICE_WHITE, M_PAINT] : paint;
  const sill: Mat = [TRIM, M_PLAIN];
  const beltZ = wagon ? 5.7 : 5.5;

  // ---- lower body: a skin over cross-sections from the tail to the nose ----
  const sec = (x: number, w: number, zb: number, zt: number) => [
    [x, -w + 0.8, zb], [x, w - 0.8, zb], [x, w, zb + 0.9], [x, w, zt - 0.8], [x, w - 0.55, zt], [x, -w + 0.55, zt], [x, -w, zt - 0.8], [x, -w, zb + 0.9],
  ];
  const hood = wagon ? 5.0 : 4.75;
  const rings = [
    sec(-11, 4.3, 2.3, beltZ - 0.7),
    sec(-10.4, 4.9, 1.5, beltZ - 0.2),
    sec(-8.6, 5, 1.3, beltZ),
    sec(-3.2, 5, 1.3, beltZ),
    sec(3.4, 5, 1.3, beltZ),
    sec(4.6, 5, 1.3, beltZ - 0.1),
    sec(9.3, 4.9, 1.4, hood),
    sec(10.5, 4.6, 1.6, hood - 0.45),
    sec(11, 4.1, 2.3, hood - 0.85),
  ];
  lower.loft(
    rings,
    (i, j) => {
      if (j === 0 || j === 1 || j === 7) return sill;
      if (police && (i === 2 || i === 3) && j !== 4) return door; // white doors
      return paint;
    },
    paint,
    paint,
  );
  // wheel arches
  const wheels = [
    { x: 6.9, y: 4.5, z: WHEEL_R, front: true }, { x: 6.9, y: -4.5, z: WHEEL_R, front: true },
    { x: -6.9, y: 4.5, z: WHEEL_R, front: false }, { x: -6.9, y: -4.5, z: WHEEL_R, front: false },
  ];
  for (const w of wheels) {
    const s = Math.sign(w.y);
    const arch: number[][] = [];
    for (let k = 0; k <= 8; k++) {
      const a = (k / 8) * Math.PI;
      arch.push([w.x + Math.cos(a) * 2.55, s * 5.03, WHEEL_R + Math.sin(a) * 2.45]);
    }
    arch.push([w.x - 2.55, s * 5.03, 1.2], [w.x + 2.55, s * 5.03, 1.2]);
    lower.poly(arch, [0.03, 0.03, 0.035], M_PLAIN, [w.x, 0, 2]);
  }
  // bumpers, grille, plates
  lower.xbox(10.75, 0, 2.25, 0.9, 8.9, 1.0, TRIM);
  lower.xbox(-10.8, 0, 2.3, 0.9, 9.2, 1.0, TRIM);
  lower.xbox(10.98, 0, hood - 1.55, 0.2, 4.0, 0.75, [0.03, 0.03, 0.035]);
  lower.xbox(11.02, 0, hood - 1.55, 0.2, 3.6, 0.12, CHROME);
  lower.xbox(11.22, 0, 2.3, 0.1, 2.2, 0.7, [0.9, 0.9, 0.86]);
  lower.xbox(-11.27, 0, 3.4, 0.1, 2.2, 0.75, [0.9, 0.9, 0.86]);
  // two headlights and two tail lights
  const headY = [3.15, -3.15], tailY = [3.3, -3.3];
  for (const y of headY) {
    lower.xbox(10.72, y, hood - 1.35, 0.7, 1.9, 0.8, [1, 0.97, 0.82], M_GLOW);
    lower.xbox(10.6, y, hood - 1.35, 0.7, 2.2, 1.05, CHROME);
    lower.xbox(10.9, y * 1.02, 2.25, 0.7, 1.0, 0.3, [1, 0.6, 0.1], M_GLOW); // indicators
  }
  for (const y of tailY) {
    lower.xbox(-10.86, y, beltZ - 1.35, 0.6, 2.1, 0.8, [0.95, 0.06, 0.05], M_GLOW);
    lower.xbox(-10.9, y - Math.sign(y) * 1.35, beltZ - 1.35, 0.5, 0.6, 0.8, [0.9, 0.9, 0.85], M_PLAIN);
  }
  // doors: seams, handles, mirrors
  for (const s of [1, -1]) {
    for (const x of [-3.2, 3.5]) lower.xbox(x, s * 5.0, 3.5, 0.1, 0.08, 3.6, [0.02, 0.02, 0.025]);
    for (const x of [-2.2, 2.6]) lower.xbox(x - 0.4, s * 5.02, beltZ - 1.0, 1.0, 0.14, 0.24, police ? TRIM : CHROME);
    lower.xbox(3.7, s * 5.35, beltZ + 0.25, 0.8, 1.0, 0.6, paint[0], paint[1]);
  }
  if (police) {
    for (const s of [1, -1]) {
      sideText(lower, "POLICE", 0.1, s * 5.035, 4.5, 0.3, NAVY);
      // a blue stripe along the doors under the word
      lower.quad([-4.3, s * 5.03, 2.3], [4.6, s * 5.03, 2.3], [4.6, s * 5.03, 2.65], [-4.3, s * 5.03, 2.65], [0, s, 0], [0.1, 0.3, 0.8], M_PLAIN);
    }
    // push bar on the nose
    for (const y of [1.6, -1.6]) lower.beam([11.5, y, 1.5], [11.5, y, 4.2], 0.3, 0.3, TRIM);
    lower.beam([11.5, -2.2, 3.9], [11.5, 2.2, 3.9], 0.3, 0.3, TRIM);
    lower.beam([11.5, -2.2, 2.6], [11.5, 2.2, 2.6], 0.3, 0.3, TRIM);
    for (const y of [1.6, -1.6]) lower.beam([10.8, y, 2.2], [11.5, y, 2.2], 0.3, 0.3, TRIM);
  }

  // ---- cabin: sloping pillars, windows all round, roof ----
  const roofZ = wagon ? 8.9 : 8.3;
  const xf0 = 4.5, xf1 = wagon ? 2.0 : 1.5; // windscreen bottom / top
  const xr1 = wagon ? -9.2 : -5.4, xr0 = wagon ? -10.2 : -8.4; // rear window top / bottom
  const wb = 4.55, wt = 3.85;
  const A = (x: number, y: number, z: number) => [x, y, z];
  const fbl = A(xf0, wb, beltZ), fbr = A(xf0, -wb, beltZ), ftl = A(xf1, wt, roofZ), ftr = A(xf1, -wt, roofZ);
  const rbl = A(xr0, wb, beltZ), rbr = A(xr0, -wb, beltZ), rtl = A(xr1, wt, roofZ), rtr = A(xr1, -wt, roofZ);
  const mid = [(xf0 + xr0) / 2, 0, (beltZ + roofZ) / 2];
  const cab: Mat = police ? [POLICE_WHITE, M_PAINT] : paint;
  const cabinFaces = (mb: MeshBuilder, withGlass: boolean) => {
    const face = (a: number[], b: number[], c: number[], d: number[], panes: number[][]) => {
      mb.poly([a, b, c, d], cab[0], cab[1], mid);
      if (!withGlass) return;
      // the outward direction of the face
      const ux = b[0] - a[0], uy = b[1] - a[1], uz = b[2] - a[2], vx = d[0] - a[0], vy = d[1] - a[1], vz = d[2] - a[2];
      let n = [uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx];
      const l = Math.hypot(n[0], n[1], n[2]);
      n = n.map((q) => q / l);
      if ((a[0] - mid[0]) * n[0] + (a[1] - mid[1]) * n[1] + (a[2] - mid[2]) * n[2] < 0) n = n.map((q) => -q);
      const off = n.map((q) => q * 0.05);
      for (const [u0, u1, v0, v1] of panes)
        mb.quad(bil(a, b, c, d, u0, v0, off), bil(a, b, c, d, u1, v0, off), bil(a, b, c, d, u1, v1, off), bil(a, b, c, d, u0, v1, off), n, GLASS, M_GLASS);
    };
    face(fbl, fbr, ftr, ftl, [[0.05, 0.95, 0.08, 0.92]]); // windscreen
    face(rbl, rbr, rtr, rtl, [[0.06, 0.94, 0.1, 0.9]]); // rear window
    const side = wagon ? [[0.04, 0.3, 0.1, 0.9], [0.33, 0.64, 0.1, 0.9], [0.67, 0.95, 0.1, 0.9]] : [[0.05, 0.47, 0.1, 0.9], [0.51, 0.94, 0.1, 0.9]];
    face(rbl, fbl, ftl, rtl, side);
    face(rbr, fbr, ftr, rtr, side);
    mb.poly([ftl, ftr, rtr, rtl], cab[0], cab[1], mid);
  };
  cabinFaces(upper, true);
  if (wagon) {
    // roof rails
    for (const s of [1, -1]) upper.beam([xf1 - 1.2, s * 3.3, roofZ + 0.3], [xr1 + 1.2, s * 3.3, roofZ + 0.3], 0.25, 0.25, TRIM);
    for (const s of [1, -1]) for (const x of [xf1 - 1.4, xr1 + 1.4]) upper.xbox(x, s * 3.3, roofZ + 0.15, 0.3, 0.3, 0.3, TRIM);
  } else if (!police) {
    upper.beam([-4.6, 0, roofZ], [-5.6, 0, roofZ + 1.6], 0.1, 0.1, TRIM); // aerial
  }
  const lightbar: CarModel["lightbar"] = [];
  if (police) {
    const bx = (xf1 + xr1) / 2 + 0.6;
    upper.xbox(bx, 0, roofZ + 0.2, 1.7, 6.6, 0.4, TRIM);
    upper.xbox(bx, 0, roofZ + 0.75, 1.3, 1.0, 0.7, [0.85, 0.87, 0.9], M_GLASS);
    lightbar.push({ x: bx, y: 1.9, z: roofZ + 0.75, side: 1 }, { x: bx, y: -1.9, z: roofZ + 0.75, side: -1 });
    upper.beam([-4.9, 2.2, roofZ], [-5.9, 2.2, roofZ + 2.4], 0.1, 0.1, TRIM);
    // roof number panel
    upper.quad([xr1 + 0.6, -1.6, roofZ + 0.03], [bx - 1.4, -1.6, roofZ + 0.03], [bx - 1.4, 1.6, roofZ + 0.03], [xr1 + 0.6, 1.6, roofZ + 0.03], [0, 0, 1], NAVY, M_PAINT);
  }

  // ---- what the driver sees from the seat (the driver sits at y = -2) ----
  const dash: RGB = [0.17, 0.17, 0.19], dark: RGB = [0.08, 0.08, 0.09];
  interior.xbox(-3.3, 0, beltZ - 0.02, 9.8, 9.4, 0.12, dark); // cabin floor, seats' shadow
  interior.xbox(3.05, 0, beltZ - 0.55, 2.9, 9.1, 1.4, dash); // dashboard
  interior.xbox(4.2, 0, beltZ + 0.2, 0.6, 8.6, 0.12, dark); // vents under the windscreen
  interior.xbox(2.3, -2, beltZ + 0.3, 1.1, 2.3, 0.5, dark); // instrument hood
  for (const y of [-2.5, -1.5]) interior.xbox(1.73, y, beltZ + 0.26, 0.05, 0.42, 0.18, [0.55, 0.68, 0.74], M_GLOW); // dials
  interior.xbox(1.58, 0.2, beltZ - 0.3, 0.06, 1.5, 0.7, [0.1, 0.3, 0.42], M_GLOW); // centre screen
  for (const s of [1, -1]) {
    interior.beam([xf0, s * wb, beltZ], [xf1, s * wt, roofZ], 0.3, 0.3, cab[0], cab[1]);
    interior.xbox(-2.5, s * 4.8, beltZ - 0.3, 10, 0.45, 1.0, dash); // door tops
  }
  interior.xbox((xf1 + xr1) / 2, 0, roofZ + 0.1, xf1 - xr1, wt * 2, 0.2, [0.2, 0.2, 0.21]);
  interior.xbox(xf1 - 0.25, 0, roofZ - 0.5, 0.12, 1.3, 0.42, [0.04, 0.04, 0.05]); // mirror
  interior.xbox(xf1 - 0.33, 0, roofZ - 0.5, 0.02, 1.15, 0.3, [0.45, 0.56, 0.68], M_GLOW);

  return { lower, upper, interior, wheels, headlights: headY.length, taillights: tailY.length, lightbar, roofZ, beltZ };
}

/** A wheel centred on its axle (the axle runs along y): tyre, rim and spokes, so its turning shows. */
export function buildWheel(): MeshBuilder {
  const mb = new MeshBuilder();
  const N = 16, W = 1.5;
  mb.cylY(0, 0, 0, WHEEL_R, W, N, RUBBER, M_PLAIN, RUBBER, M_PLAIN);
  // rim discs just outside the tyre's side faces, with five spokes
  for (const s of [1, -1]) {
    const y = s * (W / 2 + 0.03);
    const n = [0, s, 0];
    for (let i = 0; i < N; i++) {
      const a0 = (i / N) * Math.PI * 2, a1 = ((i + 1) / N) * Math.PI * 2;
      mb.tri([0, y, 0], [Math.cos(a0) * 1.25, y, Math.sin(a0) * 1.25], [Math.cos(a1) * 1.25, y, Math.sin(a1) * 1.25], n, [0.2, 0.2, 0.22], M_PLAIN);
    }
    const y2 = s * (W / 2 + 0.07);
    for (let k = 0; k < 5; k++) {
      const a = (k / 5) * Math.PI * 2, c = Math.cos(a), sn = Math.sin(a);
      const P = (r: number, t: number) => [c * r - sn * t, y2, sn * r + c * t];
      mb.quad(P(0.2, -0.2), P(1.2, -0.13), P(1.2, 0.13), P(0.2, 0.2), n, CHROME, M_PLAIN);
    }
    for (let i = 0; i < 8; i++) {
      const a0 = (i / 8) * Math.PI * 2, a1 = ((i + 1) / 8) * Math.PI * 2;
      mb.tri([0, y2 + s * 0.02, 0], [Math.cos(a0) * 0.36, y2 + s * 0.02, Math.sin(a0) * 0.36], [Math.cos(a1) * 0.36, y2 + s * 0.02, Math.sin(a1) * 0.36], n, CHROME, M_PLAIN);
    }
  }
  return mb;
}

/** The steering wheel, centred on its hub, facing the driver (-x), drawn in the first-person view. */
export function buildSteeringWheel(): MeshBuilder {
  const mb = new MeshBuilder();
  const R = 0.82, N = 16, col: RGB = [0.2, 0.2, 0.22];
  for (let i = 0; i < N; i++) {
    const a0 = (i / N) * Math.PI * 2, a1 = ((i + 1) / N) * Math.PI * 2;
    mb.beam([0, Math.cos(a0) * R, Math.sin(a0) * R], [0, Math.cos(a1) * R, Math.sin(a1) * R], 0.13, 0.13, col);
  }
  for (const a of [Math.PI, 0, -Math.PI / 2]) mb.beam([0, 0, 0], [0, Math.cos(a) * R, Math.sin(a) * R], 0.16, 0.1, [0.26, 0.26, 0.28]);
  mb.xbox(0, 0, 0, 0.14, 0.5, 0.4, [0.3, 0.3, 0.32]);
  return mb;
}

/** A unit lens for the light bar, centred. */
export function buildLens(): MeshBuilder {
  const mb = new MeshBuilder();
  mb.xbox(0, 0, 0, 1.3, 2.7, 0.7, WHITE, M_GLOWTINT);
  return mb;
}

export function buildParcel(): MeshBuilder {
  const mb = new MeshBuilder();
  mb.xbox(0, 0, 0, 2.6, 2.6, 2.2, [0.72, 0.5, 0.26]);
  mb.xbox(0, 0, 0, 2.64, 0.5, 2.24, [0.85, 0.78, 0.6]);
  mb.xbox(0, 0, 0, 0.5, 2.64, 2.24, [0.85, 0.78, 0.6]);
  return mb;
}

// ---- people ----
export const PERSON = {
  hipZ: 4.45, hipY: 0.52, thigh: 2.15, shin: 2.0,
  shoulderZ: 7.3, shoulderY: 1.42, upperArm: 1.65, forearm: 1.55,
  neckZ: 7.55,
};

export type PersonModel = { torso: MeshBuilder; head: MeshBuilder; upperArm: MeshBuilder; forearm: MeshBuilder; thigh: MeshBuilder; shin: MeshBuilder; parts: number };

export function buildPerson(): PersonModel {
  const P = PERSON;
  const shirt: Mat = [WHITE, M_TINT], trousers: Mat = [WHITE, M_TINT2];
  // torso: hips (second tint: trousers), chest and shoulders (first tint: shirt)
  const torso = new MeshBuilder();
  torso.taper(P.hipZ - 0.55, { x: 0, y: 0, lx: 0.95, ly: 1.75 }, P.hipZ + 0.2, { x: 0, y: 0, lx: 1.05, ly: 1.9 }, trousers[0], trousers[1]);
  torso.taper(P.hipZ + 0.2, { x: 0, y: 0, lx: 1.0, ly: 1.8 }, P.hipZ + 1.4, { x: 0.03, y: 0, lx: 1.1, ly: 1.95 }, shirt[0], shirt[1]);
  torso.taper(P.hipZ + 1.4, { x: 0.03, y: 0, lx: 1.1, ly: 1.95 }, P.shoulderZ - 0.1, { x: 0.05, y: 0, lx: 1.25, ly: 2.5 }, shirt[0], shirt[1]);
  torso.taper(P.shoulderZ - 0.1, { x: 0.05, y: 0, lx: 1.25, ly: 2.5 }, P.neckZ, { x: 0, y: 0, lx: 0.8, ly: 1.5 }, shirt[0], shirt[1]);
  // head: neck, skull with hair, eyes, nose (first tint: skin, second tint: hair)
  const head = new MeshBuilder();
  const skin: Mat = [WHITE, M_TINT], hair: Mat = [WHITE, M_TINT2];
  head.taper(-0.1, { x: 0, y: 0, lx: 0.5, ly: 0.55 }, 0.5, { x: 0.02, y: 0, lx: 0.5, ly: 0.55 }, skin[0], skin[1]);
  head.ellipsoid(0.05, 0, 1.2, 0.78, 0.7, 0.9, 10, 7, (nx, _ny, nz) => (nz > 0.5 || (nx < -0.2 && nz > -0.4) || (nx < 0.3 && nz > 0.2) ? hair : skin));
  for (const s of [1, -1]) head.xbox(0.8, s * 0.27, 1.3, 0.08, 0.16, 0.12, [0.08, 0.06, 0.05]);
  head.taper(0.95, { x: 0.86, y: 0, lx: 0.22, ly: 0.2 }, 1.28, { x: 0.8, y: 0, lx: 0.1, ly: 0.14 }, [0.93, 0.93, 0.93], M_TINT);
  // arms hang from the shoulder / elbow (the joint is at the origin)
  const upperArm = new MeshBuilder();
  upperArm.taper(-P.upperArm, { x: 0, y: 0, lx: 0.52, ly: 0.5 }, 0.1, { x: 0, y: 0, lx: 0.66, ly: 0.6 }, shirt[0], shirt[1]);
  const forearm = new MeshBuilder();
  forearm.taper(-P.forearm + 0.35, { x: 0, y: 0, lx: 0.4, ly: 0.38 }, 0.08, { x: 0, y: 0, lx: 0.5, ly: 0.48 }, WHITE, M_TINT2);
  forearm.taper(-P.forearm - 0.15, { x: 0.05, y: 0, lx: 0.42, ly: 0.3 }, -P.forearm + 0.35, { x: 0, y: 0, lx: 0.46, ly: 0.36 }, WHITE, M_TINT2);
  // legs hang from the hip / knee
  const thigh = new MeshBuilder();
  thigh.taper(-P.thigh, { x: 0, y: 0, lx: 0.72, ly: 0.7 }, 0.15, { x: 0, y: 0, lx: 0.92, ly: 0.88 }, WHITE, M_TINT);
  const shin = new MeshBuilder();
  shin.taper(-P.shin + 0.35, { x: 0, y: 0, lx: 0.55, ly: 0.55 }, 0.1, { x: 0, y: 0, lx: 0.72, ly: 0.7 }, WHITE, M_TINT);
  shin.taper(-P.shin - 0.25, { x: 0.3, y: 0, lx: 1.5, ly: 0.66 }, -P.shin + 0.3, { x: 0.12, y: 0, lx: 0.95, ly: 0.6 }, WHITE, M_TINT2); // shoe
  // head, torso, two arms (upper and lower) and two legs (upper and lower)
  return { torso, head, upperArm, forearm, thigh, shin, parts: 10 };
}

// ---- helicopter ----
export type HeliModel = { body: MeshBuilder; rotor: MeshBuilder; tailRotor: MeshBuilder; rotorZ: number; tailRotorAt: number[]; beaconAt: number[] };

export function buildHelicopter(): HeliModel {
  const body = new MeshBuilder();
  const N = 12;
  const ring = (x: number, cz: number, ry: number, rz: number) => {
    const r: number[][] = [];
    for (let j = 0; j < N; j++) {
      const a = ((j + 0.5) / N) * Math.PI * 2;
      // a slightly flattened belly
      const s = Math.sin(a);
      r.push([x, Math.cos(a) * ry, cz + (s < 0 ? s * rz * 0.85 : s * rz)]);
    }
    return r;
  };
  const st = [
    ring(10.6, 3.3, 0.5, 0.45), ring(9.6, 3.5, 2.3, 1.9), ring(7.6, 4.0, 3.6, 3.0), ring(4.6, 4.5, 4.3, 3.9), ring(0.5, 4.7, 4.4, 4.2),
    ring(-4, 4.8, 4.0, 3.8), ring(-7.5, 5.2, 2.6, 2.5), ring(-9.8, 5.7, 1.2, 1.3), ring(-23, 6.6, 0.5, 0.55),
  ];
  const white: Mat = [POLICE_WHITE, M_PAINT], navy: Mat = [NAVY, M_PAINT], glass: Mat = [GLASS, M_GLASS];
  body.loft(
    st,
    (i, j) => {
      const a = ((j + 1) / N) * Math.PI * 2; // the middle of segment j
      const s = Math.sin(a);
      if (i <= 2 && s > -0.3) return glass; // the cockpit's bubble
      if (i === 3 && s > 0.2 && s < 0.9) return glass; // side windows
      if (i >= 7) return s > 0 ? white : navy; // tail boom
      if (s < -0.25) return navy;
      if (i === 4 && s < 0.3) return [[0.1, 0.3, 0.8], M_PAINT];
      return white;
    },
    navy,
    white,
  );
  // word on the sides
  for (const s of [1, -1]) sideText(body, "POLICE", -1.6, s * 4.45, 5.6, 0.34, NAVY);
  // engine housing and mast
  body.taper(8.2, { x: -1.5, y: 0, lx: 8, ly: 3.4 }, 9.4, { x: -1.8, y: 0, lx: 6, ly: 2.2 }, POLICE_WHITE, M_PAINT);
  body.xbox(-5.2, 0, 8.6, 0.5, 1.6, 0.8, TRIM);
  body.xbox(0, 0, 9.9, 0.7, 0.7, 1.2, [0.2, 0.2, 0.22]);
  // tail: fin, stabiliser
  body.extrudeY([[-20.5, 6.8], [-23.6, 6.8], [-25.4, 11.4], [-23.6, 11.4]], -0.18, 0.18, NAVY, M_PAINT);
  body.extrudeY([[-21.5, 6.2], [-23.4, 6.2], [-24.2, 4.2], [-23.4, 4.2]], -0.15, 0.15, NAVY, M_PAINT);
  body.xbox(-18.5, 0, 6.5, 2.2, 6.4, 0.22, POLICE_WHITE, M_PAINT);
  for (const s of [1, -1]) body.xbox(-18.5, s * 3.2, 6.7, 2.4, 0.2, 1.5, NAVY, M_PAINT);
  // skids and struts
  for (const s of [1, -1]) {
    body.beam([-6.5, s * 3.7, 0.25], [8, s * 3.7, 0.25], 0.45, 0.4, [0.12, 0.12, 0.13]);
    body.beam([8, s * 3.7, 0.25], [9.4, s * 3.7, 0.9], 0.45, 0.4, [0.12, 0.12, 0.13]);
    for (const x of [-3.5, 4.5]) body.beam([x, s * 3.7, 0.3], [x, s * 2.4, 1.9], 0.35, 0.35, [0.12, 0.12, 0.13]);
  }
  // searchlight under the nose
  body.xbox(7.4, 0, 0.9, 1.2, 1.2, 0.9, [0.15, 0.15, 0.16]);
  body.xbox(8.05, 0, 0.9, 0.15, 0.9, 0.7, [1, 0.97, 0.8], M_GLOW);
  // main rotor: hub and four blades, turning around z
  const rotor = new MeshBuilder();
  rotor.xbox(0, 0, 0, 1.6, 1.6, 0.5, [0.2, 0.2, 0.22]);
  for (let k = 0; k < 4; k++) {
    rotor.place(0, 0, 0, (k * Math.PI) / 2, 0, 0.06);
    rotor.xbox(10.3, 0, 0.1, 19, 1.15, 0.12, [0.1, 0.1, 0.11]);
    rotor.xbox(19.3, 0, 0.1, 1.2, 1.17, 0.14, [0.95, 0.75, 0.1]);
    rotor.unplace();
  }
  // tail rotor: turns around y
  const tailRotor = new MeshBuilder();
  tailRotor.xbox(0, 0, 0, 0.5, 0.5, 0.5, [0.2, 0.2, 0.22]);
  tailRotor.xbox(0, 0.1, 0, 0.55, 0.1, 5.6, [0.1, 0.1, 0.11]);
  tailRotor.xbox(0, 0.1, 0, 5.6, 0.1, 0.55, [0.1, 0.1, 0.11]);
  return { body, rotor, tailRotor, rotorZ: 10.5, tailRotorAt: [-24, 0.45, 9], beaconAt: [-8, 0, 9.3] };
}
