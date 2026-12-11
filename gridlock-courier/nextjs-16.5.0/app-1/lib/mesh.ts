// Mesh building and matrix helpers for the WebGL renderer. Everything is generated in code.

export type RGB = [number, number, number];

export const FLOATS = 10; // pos3 normal3 color3 material1
// materials
export const M_PLAIN = 0;
export const M_WALL = 1;
export const M_ROAD = 2;
export const M_GLOW = 3;
export const M_GROUND = 4;
export const M_GLASS = 5;
export const M_WATER = 6;
export const M_PAINT = 7; // glossy, colour multiplied by the draw's tint
export const M_TINT = 8; // matte, colour multiplied by the draw's tint
export const M_TINT2 = 9; // matte, colour multiplied by the draw's second tint
export const M_GLOWTINT = 10; // unlit, colour multiplied by the draw's tint
// the city's textured surfaces
export const M_BRICK = 11; // brick walls with windows (M_WALL is the office facade)
export const M_SHOP = 12; // ground-floor shop fronts
export const M_PAVE = 13; // paving slabs
export const M_SIGN = 14; // a sign: the "colour" holds its place on the sheet of signs
export const M_ROOF = 15; // roofing

export type Mat = [RGB, number];

export function hexRgb(h: string): RGB {
  const v = parseInt(h.slice(1), 16);
  return [((v >> 16) & 255) / 255, ((v >> 8) & 255) / 255, (v & 255) / 255];
}

export class MeshBuilder {
  data: number[] = [];
  /** Optional 3x4 row-major transform applied to everything added. */
  xf: number[] | null = null;
  get count() {
    return this.data.length / FLOATS;
  }
  v(p: number[], n: number[], c: RGB, m: number) {
    const t = this.xf;
    if (t) {
      this.data.push(
        t[0] * p[0] + t[1] * p[1] + t[2] * p[2] + t[3], t[4] * p[0] + t[5] * p[1] + t[6] * p[2] + t[7], t[8] * p[0] + t[9] * p[1] + t[10] * p[2] + t[11],
        t[0] * n[0] + t[1] * n[1] + t[2] * n[2], t[4] * n[0] + t[5] * n[1] + t[6] * n[2], t[8] * n[0] + t[9] * n[1] + t[10] * n[2],
        c[0], c[1], c[2], m,
      );
    } else this.data.push(p[0], p[1], p[2], n[0], n[1], n[2], c[0], c[1], c[2], m);
  }
  /** Places what follows at (x, y, z), rotated by yaw around z, then pitch around y, then roll around x. */
  place(x: number, y: number, z: number, yaw = 0, pitch = 0, roll = 0) {
    const cy = Math.cos(yaw), sy = Math.sin(yaw), cp = Math.cos(pitch), sp = Math.sin(pitch), cr = Math.cos(roll), sr = Math.sin(roll);
    // R = Rz(yaw) * Ry(pitch) * Rx(roll)
    this.xf = [
      cy * cp, cy * sp * sr - sy * cr, cy * sp * cr + sy * sr, x,
      sy * cp, sy * sp * sr + cy * cr, sy * sp * cr - cy * sr, y,
      -sp, cp * sr, cp * cr, z,
    ];
  }
  unplace() {
    this.xf = null;
  }
  /** Adds another mesh, placed by the current transform. */
  add(o: MeshBuilder) {
    const d = o.data;
    for (let i = 0; i < d.length; i += FLOATS) this.v([d[i], d[i + 1], d[i + 2]], [d[i + 3], d[i + 4], d[i + 5]], [d[i + 6], d[i + 7], d[i + 8]], d[i + 9]);
  }
  quad(a: number[], b: number[], c: number[], d: number[], n: number[], col: RGB, m: number) {
    this.v(a, n, col, m); this.v(b, n, col, m); this.v(c, n, col, m);
    this.v(a, n, col, m); this.v(c, n, col, m); this.v(d, n, col, m);
  }
  tri(a: number[], b: number[], c: number[], n: number[], col: RGB, m: number) {
    this.v(a, n, col, m); this.v(b, n, col, m); this.v(c, n, col, m);
  }
  // Box centred at (cx, cy) on the ground plane, from z0 to z0 + h, rotated by yaw around z.
  box(cx: number, cy: number, z0: number, lx: number, ly: number, h: number, yaw: number, col: RGB, m = M_PLAIN, topCol?: RGB, topM?: number, bottom = false) {
    const c = Math.cos(yaw), s = Math.sin(yaw);
    const hx = lx / 2, hy = ly / 2;
    const P = (x: number, y: number, z: number) => [cx + x * c - y * s, cy + x * s + y * c, z];
    const N = (x: number, y: number) => [x * c - y * s, x * s + y * c, 0];
    const z1 = z0 + h;
    const p000 = P(-hx, -hy, z0), p100 = P(hx, -hy, z0), p110 = P(hx, hy, z0), p010 = P(-hx, hy, z0);
    const p001 = P(-hx, -hy, z1), p101 = P(hx, -hy, z1), p111 = P(hx, hy, z1), p011 = P(-hx, hy, z1);
    this.quad(p100, p110, p111, p101, N(1, 0), col, m);
    this.quad(p010, p000, p001, p011, N(-1, 0), col, m);
    this.quad(p110, p010, p011, p111, N(0, 1), col, m);
    this.quad(p000, p100, p101, p001, N(0, -1), col, m);
    this.quad(p001, p101, p111, p011, [0, 0, 1], topCol ?? col, topM ?? m);
    if (bottom) this.quad(p000, p010, p110, p100, [0, 0, -1], col, m);
  }
  // Vertical prism (approximate cylinder) with n sides.
  prism(cx: number, cy: number, z0: number, r: number, h: number, n: number, col: RGB, m = M_PLAIN) {
    for (let i = 0; i < n; i++) {
      const a0 = (i / n) * Math.PI * 2, a1 = ((i + 1) / n) * Math.PI * 2, am = (a0 + a1) / 2;
      const x0 = cx + Math.cos(a0) * r, y0 = cy + Math.sin(a0) * r;
      const x1 = cx + Math.cos(a1) * r, y1 = cy + Math.sin(a1) * r;
      const nn = [Math.cos(am), Math.sin(am), 0];
      this.quad([x0, y0, z0], [x1, y1, z0], [x1, y1, z0 + h], [x0, y0, z0 + h], nn, col, m);
      this.tri([cx, cy, z0 + h], [x0, y0, z0 + h], [x1, y1, z0 + h], [0, 0, 1], col, m);
    }
  }
  // Flat ring lying on the ground.
  ring(cx: number, cy: number, z: number, r0: number, r1: number, n: number, col: RGB, m = M_GLOW) {
    for (let i = 0; i < n; i++) {
      const a0 = (i / n) * Math.PI * 2, a1 = ((i + 1) / n) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      this.quad([cx + c0 * r0, cy + s0 * r0, z], [cx + c1 * r0, cy + s1 * r0, z], [cx + c1 * r1, cy + s1 * r1, z], [cx + c0 * r1, cy + s0 * r1, z], [0, 0, 1], col, m);
    }
  }

  /** A flat polygon (drawn as a fan); its normal is worked out, and turned to point away from `away`. */
  poly(pts: number[][], col: RGB, m: number, away?: number[]) {
    let nx = 0, ny = 0, nz = 0, cx = 0, cy = 0, cz = 0;
    for (let i = 0; i < pts.length; i++) {
      const a = pts[i], b = pts[(i + 1) % pts.length];
      nx += (a[1] - b[1]) * (a[2] + b[2]);
      ny += (a[2] - b[2]) * (a[0] + b[0]);
      nz += (a[0] - b[0]) * (a[1] + b[1]);
      cx += a[0]; cy += a[1]; cz += a[2];
    }
    const l = Math.hypot(nx, ny, nz);
    if (l < 1e-9) return;
    nx /= l; ny /= l; nz /= l;
    if (away) {
      const k = pts.length;
      if ((cx / k - away[0]) * nx + (cy / k - away[1]) * ny + (cz / k - away[2]) * nz < 0) { nx = -nx; ny = -ny; nz = -nz; }
    }
    const n = [nx, ny, nz];
    for (let i = 1; i + 1 < pts.length; i++) this.tri(pts[0], pts[i], pts[i + 1], n, col, m);
  }
  /** Axis-aligned box centred at (cx, cy, cz). */
  xbox(cx: number, cy: number, cz: number, lx: number, ly: number, lz: number, col: RGB, m = M_PLAIN) {
    const x0 = cx - lx / 2, x1 = cx + lx / 2, y0 = cy - ly / 2, y1 = cy + ly / 2, z0 = cz - lz / 2, z1 = cz + lz / 2;
    this.quad([x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1], [1, 0, 0], col, m);
    this.quad([x0, y0, z0], [x0, y1, z0], [x0, y1, z1], [x0, y0, z1], [-1, 0, 0], col, m);
    this.quad([x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1], [0, 1, 0], col, m);
    this.quad([x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1], [0, -1, 0], col, m);
    this.quad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], [0, 0, 1], col, m);
    this.quad([x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [0, 0, -1], col, m);
  }
  /** A box that tapers from one rectangle (at z0) to another (at z1). */
  taper(z0: number, a: { x: number; y: number; lx: number; ly: number }, z1: number, b: { x: number; y: number; lx: number; ly: number }, col: RGB, m = M_PLAIN) {
    const R = (r: { x: number; y: number; lx: number; ly: number }, z: number) => [
      [r.x - r.lx / 2, r.y - r.ly / 2, z], [r.x + r.lx / 2, r.y - r.ly / 2, z], [r.x + r.lx / 2, r.y + r.ly / 2, z], [r.x - r.lx / 2, r.y + r.ly / 2, z],
    ];
    const p = R(a, z0), q = R(b, z1);
    const mid = [(a.x + b.x) / 2, (a.y + b.y) / 2, (z0 + z1) / 2];
    for (let i = 0; i < 4; i++) this.poly([p[i], p[(i + 1) % 4], q[(i + 1) % 4], q[i]], col, m, mid);
    this.poly(p, col, m, mid);
    this.poly(q, col, m, mid);
  }
  /** A straight bar from p0 to p1 with a w x h cross-section. */
  beam(p0: number[], p1: number[], w: number, h: number, col: RGB, m = M_PLAIN) {
    let dx = p1[0] - p0[0], dy = p1[1] - p0[1], dz = p1[2] - p0[2];
    const l = Math.hypot(dx, dy, dz) || 1;
    dx /= l; dy /= l; dz /= l;
    // side = d x up
    let sx = dy, sy = -dx, sz = 0;
    let sl = Math.hypot(sx, sy, sz);
    if (sl < 1e-6) { sx = 0; sy = 1; sz = 0; sl = 1; }
    sx /= sl; sy /= sl;
    const ux = sy * dz - sz * dy, uy = sz * dx - sx * dz, uz = sx * dy - sy * dx;
    const C = (p: number[], a: number, b: number) => [p[0] + sx * a * w / 2 + ux * b * h / 2, p[1] + sy * a * w / 2 + uy * b * h / 2, p[2] + sz * a * w / 2 + uz * b * h / 2];
    const A = [C(p0, -1, -1), C(p0, 1, -1), C(p0, 1, 1), C(p0, -1, 1)];
    const B = [C(p1, -1, -1), C(p1, 1, -1), C(p1, 1, 1), C(p1, -1, 1)];
    const mid = [(p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2];
    for (let i = 0; i < 4; i++) this.poly([A[i], A[(i + 1) % 4], B[(i + 1) % 4], B[i]], col, m, mid);
    this.poly(A, col, m, mid);
    this.poly(B, col, m, mid);
  }
  /** Skins a row of rings (each the same number of points) and optionally caps the ends. */
  loft(rings: number[][][], mat: (i: number, j: number) => Mat | null, capA?: Mat | null, capB?: Mat | null) {
    const cen = (r: number[][]) => {
      const c = [0, 0, 0];
      for (const p of r) { c[0] += p[0] / r.length; c[1] += p[1] / r.length; c[2] += p[2] / r.length; }
      return c;
    };
    for (let i = 0; i + 1 < rings.length; i++) {
      const a = rings[i], b = rings[i + 1];
      const ca = cen(a), cb = cen(b);
      const mid = [(ca[0] + cb[0]) / 2, (ca[1] + cb[1]) / 2, (ca[2] + cb[2]) / 2];
      for (let j = 0; j < a.length; j++) {
        const mt = mat(i, j);
        if (!mt) continue;
        const k = (j + 1) % a.length;
        this.poly([a[j], a[k], b[k], b[j]], mt[0], mt[1], mid);
      }
    }
    if (capA) this.poly(rings[0], capA[0], capA[1], cen(rings[1]));
    if (capB) this.poly(rings[rings.length - 1], capB[0], capB[1], cen(rings[rings.length - 2]));
  }
  /** A cylinder whose axis runs along y, with smooth sides; `cap` draws each end. */
  cylY(cx: number, cy: number, cz: number, r: number, w: number, n: number, col: RGB, m: number, capCol?: RGB, capM?: number) {
    const y0 = cy - w / 2, y1 = cy + w / 2;
    for (let i = 0; i < n; i++) {
      const a0 = (i / n) * Math.PI * 2, a1 = ((i + 1) / n) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      const n0 = [c0, 0, s0], n1 = [c1, 0, s1];
      const p00 = [cx + c0 * r, y0, cz + s0 * r], p01 = [cx + c0 * r, y1, cz + s0 * r];
      const p10 = [cx + c1 * r, y0, cz + s1 * r], p11 = [cx + c1 * r, y1, cz + s1 * r];
      this.v(p00, n0, col, m); this.v(p10, n1, col, m); this.v(p11, n1, col, m);
      this.v(p00, n0, col, m); this.v(p11, n1, col, m); this.v(p01, n0, col, m);
      if (capCol) {
        this.tri([cx, y0, cz], p00, p10, [0, -1, 0], capCol, capM ?? m);
        this.tri([cx, y1, cz], p01, p11, [0, 1, 0], capCol, capM ?? m);
      }
    }
  }
  /** An ellipsoid with smooth normals; `mat` picks the colour from the surface direction. */
  ellipsoid(cx: number, cy: number, cz: number, rx: number, ry: number, rz: number, seg: number, stack: number, mat: (nx: number, ny: number, nz: number) => Mat) {
    const P = (i: number, j: number) => {
      const th = (i / seg) * Math.PI * 2, ph = (j / stack) * Math.PI;
      const d = [Math.cos(th) * Math.sin(ph), Math.sin(th) * Math.sin(ph), Math.cos(ph)];
      const nn = [d[0] / rx, d[1] / ry, d[2] / rz];
      const l = Math.hypot(nn[0], nn[1], nn[2]);
      return { p: [cx + d[0] * rx, cy + d[1] * ry, cz + d[2] * rz], n: [nn[0] / l, nn[1] / l, nn[2] / l], d };
    };
    for (let i = 0; i < seg; i++)
      for (let j = 0; j < stack; j++) {
        const a = P(i, j), b = P(i + 1, j), c = P(i + 1, j + 1), d = P(i, j + 1);
        const mt = mat((a.d[0] + b.d[0] + c.d[0] + d.d[0]) / 4, (a.d[1] + b.d[1] + c.d[1] + d.d[1]) / 4, (a.d[2] + b.d[2] + c.d[2] + d.d[2]) / 4);
        if (j > 0) { this.v(a.p, a.n, mt[0], mt[1]); this.v(b.p, b.n, mt[0], mt[1]); this.v(c.p, c.n, mt[0], mt[1]); }
        if (j < stack - 1) { this.v(a.p, a.n, mt[0], mt[1]); this.v(c.p, c.n, mt[0], mt[1]); this.v(d.p, d.n, mt[0], mt[1]); }
      }
  }
  /** A flat shape in the x-z plane (points [x, z]) pushed out from y0 to y1. */
  extrudeY(shape: number[][], y0: number, y1: number, col: RGB, m = M_PLAIN) {
    const a = shape.map((p) => [p[0], y0, p[1]]), b = shape.map((p) => [p[0], y1, p[1]]);
    let cx = 0, cz = 0;
    for (const p of shape) { cx += p[0] / shape.length; cz += p[1] / shape.length; }
    const mid = [cx, (y0 + y1) / 2, cz];
    this.poly(a, col, m, mid);
    this.poly(b, col, m, mid);
    for (let i = 0; i < shape.length; i++) {
      const k = (i + 1) % shape.length;
      this.poly([a[i], a[k], b[k], b[i]], col, m, mid);
    }
  }
}

// ---- 4x4 matrices, column-major ----
export type M4 = Float32Array;

export function mMul(a: M4, b: M4): M4 {
  const o = new Float32Array(16);
  for (let c = 0; c < 4; c++)
    for (let r = 0; r < 4; r++) o[c * 4 + r] = a[r] * b[c * 4] + a[4 + r] * b[c * 4 + 1] + a[8 + r] * b[c * 4 + 2] + a[12 + r] * b[c * 4 + 3];
  return o;
}
export function mIdent(): M4 {
  return new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}
export function mTrans(x: number, y: number, z: number): M4 {
  return new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]);
}
/** Translation to (x, y, z) followed by a turn of `a` around z: an upright thing facing `a`. */
export function mPose(x: number, y: number, z: number, a: number): M4 {
  const c = Math.cos(a), s = Math.sin(a);
  return new Float32Array([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, x, y, z, 1]);
}
export function mRotZ(a: number): M4 {
  return mPose(0, 0, 0, a);
}
/** Turn around y: a point on +x moves towards -z. */
export function mRotY(a: number): M4 {
  const c = Math.cos(a), s = Math.sin(a);
  return new Float32Array([c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]);
}
export function mRotX(a: number): M4 {
  const c = Math.cos(a), s = Math.sin(a);
  return new Float32Array([1, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, 0, 0, 0, 1]);
}
/** a * T(x, y, z) * Ry(ry): a part hinged at (x, y, z) in a's frame, swung around the sideways axis. */
export function mJoint(a: M4, x: number, y: number, z: number, ry: number): M4 {
  return mMul(a, mMul(mTrans(x, y, z), mRotY(ry)));
}
