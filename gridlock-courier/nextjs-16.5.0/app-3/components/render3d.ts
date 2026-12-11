// Gridlock Courier 3D renderer: plain WebGL, every shape, colour and texture is generated here.
// Scene axes: X = map x, Z = map y, Y = up. One scene unit = one map unit (canvas pixel of the 2D map).

import type { Game } from "./engine";

const W = 960, H = 640, TILE = 32, COLS = 30, ROWS = 20; // same as the engine's map

type V3 = [number, number, number];
type Mat = Float32Array;

const STRIDE = 11; // pos3 normal3 color3 uv2

// ---------- tiny matrix helpers (column-major) ----------
function ident(): Mat { const m = new Float32Array(16); m[0] = m[5] = m[10] = m[15] = 1; return m; }
function mul(a: Mat, b: Mat): Mat {
  const o = new Float32Array(16);
  for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) {
    let s = 0;
    for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k];
    o[c * 4 + r] = s;
  }
  return o;
}
function perspective(fovy: number, aspect: number, near: number, far: number): Mat {
  const f = 1 / Math.tan(fovy / 2), m = new Float32Array(16);
  m[0] = f / aspect; m[5] = f; m[10] = (far + near) / (near - far); m[11] = -1; m[14] = (2 * far * near) / (near - far);
  return m;
}
function lookAt(e: V3, t: V3, up: V3): Mat {
  let zx = e[0] - t[0], zy = e[1] - t[1], zz = e[2] - t[2];
  let l = Math.hypot(zx, zy, zz) || 1; zx /= l; zy /= l; zz /= l;
  let xx = up[1] * zz - up[2] * zy, xy = up[2] * zx - up[0] * zz, xz = up[0] * zy - up[1] * zx;
  l = Math.hypot(xx, xy, xz) || 1; xx /= l; xy /= l; xz /= l;
  const yx = zy * xz - zz * xy, yy = zz * xx - zx * xz, yz = zx * xy - zy * xx;
  const m = ident();
  m[0] = xx; m[4] = xy; m[8] = xz;
  m[1] = yx; m[5] = yy; m[9] = yz;
  m[2] = zx; m[6] = zy; m[10] = zz;
  m[12] = -(xx * e[0] + xy * e[1] + xz * e[2]);
  m[13] = -(yx * e[0] + yy * e[1] + yz * e[2]);
  m[14] = -(zx * e[0] + zy * e[1] + zz * e[2]);
  return m;
}
// translate(x,y,z) * rotateY(theta) * scale(s)
function model(x: number, y: number, z: number, theta: number, s = 1, sy = s): Mat {
  const c = Math.cos(theta), n = Math.sin(theta), m = ident();
  m[0] = c * s; m[2] = -n * s; m[8] = n * s; m[10] = c * s; m[5] = sy;
  m[12] = x; m[13] = y; m[14] = z;
  return m;
}

function hex(c: string): V3 {
  const v = parseInt(c.slice(1), 16);
  return [((v >> 16) & 255) / 255, ((v >> 8) & 255) / 255, (v & 255) / 255];
}

// ---------- mesh builder ----------
class MeshBuilder {
  d: number[] = [];
  private v(p: V3, n: V3, c: V3, u: number, w: number) { this.d.push(p[0], p[1], p[2], n[0], n[1], n[2], c[0], c[1], c[2], u, w); }
  quad(a: V3, b: V3, c: V3, dd: V3, n: V3, col: V3, uv?: [number, number, number, number]) {
    const [u0, v0, u1, v1] = uv || [-1, -1, -1, -1];
    this.v(a, n, col, u0, v0); this.v(b, n, col, u1, v0); this.v(c, n, col, u1, v1);
    this.v(a, n, col, u0, v0); this.v(c, n, col, u1, v1); this.v(dd, n, col, u0, v1);
  }
  tri(a: V3, b: V3, c: V3, col: V3) {
    const ux = b[0] - a[0], uy = b[1] - a[1], uz = b[2] - a[2];
    const vx = c[0] - a[0], vy = c[1] - a[1], vz = c[2] - a[2];
    let nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
    const l = Math.hypot(nx, ny, nz) || 1; nx /= l; ny /= l; nz /= l;
    const n: V3 = [nx, ny, nz];
    this.v(a, n, col, -1, -1); this.v(b, n, col, -1, -1); this.v(c, n, col, -1, -1);
  }
  // flat rectangle on the ground at height y (map coords x,z)
  flat(x0: number, z0: number, x1: number, z1: number, y: number, col: V3) {
    this.quad([x0, y, z0], [x0, y, z1], [x1, y, z1], [x1, y, z0], [0, 1, 0], col);
  }
  // axis aligned box; windows=true gives walls a window-grid uv
  box(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, col: V3, windows = false, top?: V3) {
    const t = top || col;
    const wu = (a: number, b: number): [number, number, number, number] | undefined => windows ? [a, y0 + 4096, b, y1 + 4096] : undefined;
    // the +4096 offset tells the shader this wall wants windows (v > 2048), keeping u in world units
    this.quad([x0, y1, z0], [x0, y1, z1], [x1, y1, z1], [x1, y1, z0], [0, 1, 0], t); // top
    this.quad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], [0, 0, 1], col, wu(x0, x1)); // +z
    this.quad([x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [0, 0, -1], col, wu(x1, x0)); // -z
    this.quad([x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [1, 0, 0], col, wu(z1, z0)); // +x
    this.quad([x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0], [-1, 0, 0], col, wu(z0, z1)); // -x
  }
  cyl(cx: number, cz: number, y0: number, y1: number, r0: number, r1: number, col: V3, seg = 10, cap = true) {
    for (let i = 0; i < seg; i++) {
      const a0 = (i / seg) * Math.PI * 2, a1 = ((i + 1) / seg) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      const p0: V3 = [cx + c0 * r0, y0, cz + s0 * r0], p1: V3 = [cx + c1 * r0, y0, cz + s1 * r0];
      const q0: V3 = [cx + c0 * r1, y1, cz + s0 * r1], q1: V3 = [cx + c1 * r1, y1, cz + s1 * r1];
      const am = (a0 + a1) / 2, slope = (r0 - r1) / Math.max(0.001, y1 - y0);
      const nl = Math.hypot(1, slope);
      const n: V3 = [Math.cos(am) / nl, slope / nl, Math.sin(am) / nl];
      if (r1 > 0.001) this.quad(p1, p0, q0, q1, n, col);
      else { this.v(p1, n, col, -1, -1); this.v(p0, n, col, -1, -1); this.v(q0, n, col, -1, -1); }
      if (cap && r1 > 0.001) this.tri([cx, y1, cz], q1, q0, col);
    }
  }
  ring(cx: number, cz: number, y: number, rIn: number, rOut: number, h: number, col: V3, seg = 28) {
    for (let i = 0; i < seg; i++) {
      const a0 = (i / seg) * Math.PI * 2, a1 = ((i + 1) / seg) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      const o0: V3 = [cx + c0 * rOut, y + h, cz + s0 * rOut], o1: V3 = [cx + c1 * rOut, y + h, cz + s1 * rOut];
      const i0: V3 = [cx + c0 * rIn, y + h, cz + s0 * rIn], i1: V3 = [cx + c1 * rIn, y + h, cz + s1 * rIn];
      this.quad(i0, i1, o1, o0, [0, 1, 0], col);
      const b0: V3 = [o0[0], y, o0[2]], b1: V3 = [o1[0], y, o1[2]];
      const am = (a0 + a1) / 2;
      this.quad(b1, b0, o0, o1, [Math.cos(am), 0, Math.sin(am)], col);
      const ib0: V3 = [i0[0], y, i0[2]], ib1: V3 = [i1[0], y, i1[2]];
      this.quad(ib0, ib1, i1, i0, [-Math.cos(am), 0, -Math.sin(am)], col);
    }
  }
}

interface Mesh { buf: WebGLBuffer; count: number }

const VS = `
attribute vec3 aPos; attribute vec3 aNor; attribute vec3 aCol; attribute vec2 aUv;
uniform mat4 uViewProj; uniform mat4 uModel; uniform vec3 uLight; uniform vec3 uEye;
varying vec3 vCol; varying vec2 vUv; varying float vShade; varying float vFog; varying float vWall;
void main() {
  vec4 w = uModel * vec4(aPos, 1.0);
  vec3 n = normalize(mat3(uModel) * aNor);
  float diff = max(dot(n, uLight), 0.0);
  vShade = 0.30 + 0.22 * (0.5 + 0.5 * n.y) + 0.62 * diff;
  vFog = smoothstep(380.0, 1100.0, length(w.xyz - uEye));
  vWall = n.x * 7.3 + n.z * 3.1;
  vCol = aCol; vUv = aUv;
  gl_Position = uViewProj * w;
}`;

const FS = `
precision mediump float;
varying vec3 vCol; varying vec2 vUv; varying float vShade; varying float vFog; varying float vWall;
uniform vec3 uFog; uniform vec4 uOverride; uniform float uEmissive; uniform float uAlpha;
void main() {
  vec3 base = uOverride.w > 0.5 ? uOverride.rgb : vCol;
  float emis = uEmissive;
  // procedural window texture on building walls
  if (vUv.y > 2048.0) {
    float v = vUv.y - 4096.0;
    vec2 cell = vec2(vUv.x * 0.11111, v * 0.08333);
    vec2 f = fract(cell);
    if (v > 5.0 && f.x > 0.22 && f.x < 0.78 && f.y > 0.28 && f.y < 0.78) {
      vec2 id = floor(cell) + vec2(vWall, vWall * 0.37);
      float lit = fract(52.9829 * fract(dot(id, vec2(0.06711, 0.00583)) + 0.1));
      base = lit > 0.72 ? vec3(0.98, 0.86, 0.52) : mix(vec3(0.16, 0.22, 0.32), vec3(0.32, 0.42, 0.55), lit);
      emis = lit > 0.72 ? 0.85 : emis;
    }
  }
  vec3 col = mix(base * vShade, base, emis);
  gl_FragColor = vec4(mix(col, uFog, vFog), uAlpha);
}`;

const OVERLAY_VS = `
attribute vec2 aP; varying vec2 vT;
void main() { vT = vec2(aP.x * 0.5 + 0.5, 0.5 - aP.y * 0.5); gl_Position = vec4(aP, 0.0, 1.0); }`;
const OVERLAY_FS = `
precision mediump float; varying vec2 vT; uniform sampler2D uTex;
void main() { gl_FragColor = texture2D(uTex, vT); }`;

const C = {
  ground: hex("#3b3f47"), outside: hex("#262a31"), road: hex("#2a2d33"), lane: hex("#c9b458"),
  cross: hex("#7d8088"), curb: hex("#6a6e77"), grass: hex("#355e3b"), path: hex("#7a6a4a"),
  trunk: hex("#5a4330"), leaf: hex("#4c8a52"), leafDark: hex("#2f6a3a"), wall: hex("#1d2028"),
  roofDark: hex("#2b2f38"), tank: hex("#8a9099"),
};

export class Renderer3D {
  private gl: WebGLRenderingContext;
  private prog: WebGLProgram;
  private oprog: WebGLProgram;
  private loc: Record<string, number> = {};
  private u: Record<string, WebGLUniformLocation | null> = {};
  private city!: Mesh;
  private cityTall!: Mesh;
  private chunks: { x: number; z: number; first: number; count: number }[] = [];
  private restFirst = 0;
  private carRed!: Mesh; private carGold!: Mesh; private carPolice!: Mesh;
  private lightBar!: Mesh; private shadow!: Mesh;
  private pkg!: Mesh; private disc!: Mesh; private ringM!: Mesh; private beacon!: Mesh; private arrow!: Mesh;
  private quadBuf: WebGLBuffer;
  private hudTex: WebGLTexture;
  readonly hud: HTMLCanvasElement;
  readonly hudCtx: CanvasRenderingContext2D;
  private hudKey = "";

  static create(canvas: HTMLCanvasElement, game: Game): Renderer3D | null {
    const opts: WebGLContextAttributes = { antialias: false, preserveDrawingBuffer: false, alpha: false };
    const gl = (canvas.getContext("webgl", opts) || canvas.getContext("experimental-webgl", opts)) as WebGLRenderingContext | null;
    if (!gl) return null;
    try { return new Renderer3D(gl, game); } catch (e) { console.error(e); return null; }
  }

  private constructor(gl: WebGLRenderingContext, game: Game) {
    this.gl = gl;
    this.prog = this.program(VS, FS);
    this.oprog = this.program(OVERLAY_VS, OVERLAY_FS);
    for (const a of ["aPos", "aNor", "aCol", "aUv"]) this.loc[a] = gl.getAttribLocation(this.prog, a);
    for (const n of ["uViewProj", "uModel", "uLight", "uEye", "uFog", "uOverride", "uEmissive", "uAlpha"]) this.u[n] = gl.getUniformLocation(this.prog, n);
    this.quadBuf = gl.createBuffer()!;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.quadBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(24), gl.DYNAMIC_DRAW);
    this.hudTex = gl.createTexture()!;
    gl.bindTexture(gl.TEXTURE_2D, this.hudTex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    this.hud = document.createElement("canvas");
    this.hud.width = W; this.hud.height = H;
    this.hudCtx = this.hud.getContext("2d")!;
    this.buildCity(game);
    this.buildModels();
  }

  private program(vs: string, fs: string): WebGLProgram {
    const gl = this.gl;
    const sh = (type: number, src: string) => {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src); gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || "shader error");
      return s;
    };
    const p = gl.createProgram()!;
    gl.attachShader(p, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) || "link error");
    return p;
  }

  private upload(b: MeshBuilder): Mesh {
    const gl = this.gl, buf = gl.createBuffer()!;
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(b.d), gl.STATIC_DRAW);
    return { buf, count: b.d.length / STRIDE };
  }

  // ---------- static city ----------
  private buildCity(g: Game) {
    const b = new MeshBuilder();
    const isRoadCell = (c: number, r: number) => c >= 0 && r >= 0 && c < COLS && r < ROWS && g.grid[r * COLS + c] === 1;
    // land beyond the city and the city ground (sidewalks)
    // land beyond the city: a frame around it, not under it (less overdraw)
    const F = 2000;
    b.flat(-F, -F, W + F, 0, -0.6, C.outside);
    b.flat(-F, H, W + F, H + F, -0.6, C.outside);
    b.flat(-F, 0, 0, H, -0.6, C.outside);
    b.flat(W, 0, W + F, H, -0.6, C.outside);
    // sidewalk ground, only where there is no road (less overdraw)
    for (let r = 0; r < ROWS; r++) {
      let c = 0;
      while (c < COLS) {
        if (isRoadCell(c, r)) { c++; continue; }
        const c0 = c;
        while (c < COLS && !isRoadCell(c, r)) c++;
        b.flat(c0 * TILE, r * TILE, c * TILE, (r + 1) * TILE, 0, C.ground);
      }
    }
    const t = new MeshBuilder(); // everything that stands up; drawn first so hidden ground is skipped
    // roads: merge runs of road cells per row
    for (let r = 0; r < ROWS; r++) {
      let c = 0;
      while (c < COLS) {
        if (!isRoadCell(c, r)) { c++; continue; }
        const c0 = c;
        while (c < COLS && isRoadCell(c, r)) c++;
        b.flat(c0 * TILE, r * TILE, c * TILE, (r + 1) * TILE, 0.12, C.road);
      }
    }
    // curbs along road edges
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
      if (isRoadCell(c, r)) continue;
      const x0 = c * TILE, z0 = r * TILE, x1 = x0 + TILE, z1 = z0 + TILE;
      if (isRoadCell(c, r - 1)) t.box(x0, 0, z0, x1, 1.6, z0 + 2, C.curb);
      if (isRoadCell(c, r + 1)) t.box(x0, 0, z1 - 2, x1, 1.6, z1, C.curb);
      if (isRoadCell(c - 1, r)) t.box(x0, 0, z0, x0 + 2, 1.6, z1, C.curb);
      if (isRoadCell(c + 1, r)) t.box(x1 - 2, 0, z0, x1, 1.6, z1, C.curb);
    }
    // lane markings (dashed centre lines)
    const inCol = (c: number) => g.roadCols.some((rc) => c === rc || c === rc + 1);
    const inRow = (r: number) => g.roadRows.some((rr) => r === rr || r === rr + 1);
    for (const r of g.roadRows) {
      const z = (r + 1) * TILE;
      for (let c = 0; c < COLS; c++) {
        if (!isRoadCell(c, r) || inCol(c)) continue;
        for (let k = 0; k < 2; k++) b.flat(c * TILE + 3 + k * 16, z - 1, c * TILE + 13 + k * 16, z + 1, 0.25, C.lane);
      }
    }
    for (const cc of g.roadCols) {
      const x = (cc + 1) * TILE;
      for (let r = 0; r < ROWS; r++) {
        if (!isRoadCell(cc, r) || inRow(r)) continue;
        for (let k = 0; k < 2; k++) b.flat(x - 1, r * TILE + 3 + k * 16, x + 1, r * TILE + 13 + k * 16, 0.25, C.lane);
      }
    }
    // crosswalks next to intersections
    for (const r of g.roadRows) for (const c of g.roadCols) {
      if (!isRoadCell(c, r)) continue;
      const x = c * TILE, z = r * TILE;
      for (let k = 0; k < 6; k++) {
        if (isRoadCell(c - 1, r)) b.flat(x - 7, z + 4 + k * 10, x - 2, z + 10 + k * 10, 0.22, C.cross);
        if (isRoadCell(c + 2, r)) b.flat(x + 2 * TILE + 2, z + 4 + k * 10, x + 2 * TILE + 7, z + 10 + k * 10, 0.22, C.cross);
        if (isRoadCell(c, r - 1)) b.flat(x + 4 + k * 10, z - 7, x + 10 + k * 10, z - 2, 0.22, C.cross);
        if (isRoadCell(c, r + 2)) b.flat(x + 4 + k * 10, z + 2 * TILE + 2, x + 10 + k * 10, z + 2 * TILE + 7, 0.22, C.cross);
      }
    }
    // parks with trees
    for (const p of g.parks) {
      b.flat(p.x + 4, p.y + 4, p.x + p.w - 4, p.y + p.h - 4, 0.3, C.grass);
      b.flat(p.x + p.w / 2 - 3, p.y + 4, p.x + p.w / 2 + 3, p.y + p.h - 4, 0.4, C.path);
      p.trees.forEach((tr, i) => {
        t.cyl(tr.x, tr.y, 0, 9, 1.6, 1.3, C.trunk, 6);
        t.cyl(tr.x, tr.y, 6, 26 + (i % 3) * 4, 9, 0, i % 2 ? C.leaf : C.leafDark, 9, false);
      });
    }
    // buildings with height (heights come from the engine's own seeded generator)
    // Buildings are grouped into chunks of the map, each a separate vertex range, so they can be
    // drawn nearest first; then the depth test skips walls hidden behind them.
    const CH = 128;
    const byChunk = new Map<string, number[]>();
    g.buildings.forEach((bd, bi) => {
      const key = `${Math.floor((bd.x + bd.w / 2) / CH)},${Math.floor((bd.y + bd.h / 2) / CH)}`;
      if (!byChunk.has(key)) byChunk.set(key, []);
      byChunk.get(key)!.push(bi);
    });
    for (const [key, list] of byChunk) {
      const [kx, kz] = key.split(",").map(Number);
      const first = t.d.length / STRIDE;
      for (const bi of list) {
        const bd = g.buildings[bi];
        const col = hex(bd.color), roof = hex(bd.roof);
        const h = g.buildingHeights[bi];
        const x0 = bd.x, z0 = bd.y, x1 = bd.x + bd.w, z1 = bd.y + bd.h;
        t.box(x0, 0, z0, x1, h, z1, col, true, roof);
        // roof parapet
        if (bd.w > 16 && bd.h > 16) {
          const e = 2.5, ph = 3;
          t.box(x0, h, z0, x1, h + ph, z0 + e, roof);
          t.box(x0, h, z1 - e, x1, h + ph, z1, roof);
          t.box(x0, h, z0 + e, x0 + e, h + ph, z1 - e, roof);
          t.box(x1 - e, h, z0 + e, x1, h + ph, z1 - e, roof);
        }
        const cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
        if (bd.kind === 0 && bd.w > 24 && bd.h > 24) {
          t.box(cx - 6, h, cz - 6, cx + 6, h + 7, cz + 6, C.roofDark); // stair housing
        } else if (bd.kind === 2 && bd.w > 20 && bd.h > 20) {
          const tx = x1 - 10, tz = z0 + 10;
          for (const [dx, dz] of [[-3, -3], [3, -3], [-3, 3], [3, 3]]) t.box(tx + dx - 0.6, h, tz + dz - 0.6, tx + dx + 0.6, h + 6, tz + dz + 0.6, C.roofDark);
          t.cyl(tx, tz, h + 6, h + 13, 5, 5, C.tank, 10);
          t.cyl(tx, tz, h + 13, h + 16, 5, 0, C.tank, 10, false);
        } else if (bd.kind === 1) {
          // antenna
          t.box(cx - 0.7, h, cz - 0.7, cx + 0.7, h + 14, cz + 0.7, C.tank);
        }
      }
      this.chunks.push({ x: (kx + 0.5) * CH, z: (kz + 0.5) * CH, first, count: t.d.length / STRIDE - first });
    }
    this.restFirst = t.d.length / STRIDE;
    // city edge walls
    const eh = 10, et = 4;
    t.box(-et, 0, -et, W + et, eh, 0, C.wall);
    t.box(-et, 0, H, W + et, eh, H + et, C.wall);
    t.box(-et, 0, 0, 0, eh, H, C.wall);
    t.box(W, 0, 0, W + et, eh, H, C.wall);
    this.city = this.upload(b);
    this.cityTall = this.upload(t);
  }

  // ---------- models (local: forward = +x, up = +y) ----------
  private carMesh(body: V3, police: boolean): Mesh {
    const b = new MeshBuilder();
    const dark = hex("#14171d"), glass = hex(police ? "#9fb4d0" : "#2b3a4a"), white = hex("#e8ecf2");
    const bodyTop = police ? white : body;
    // wheels
    for (const [wx, wz] of [[-7, -7.2], [7, -7.2], [-7, 5.2], [7, 5.2]]) b.box(wx - 3, 0, wz, wx + 3, 5, wz + 2, dark);
    // lower body
    b.box(-12, 2, -6.5, 12, 7.5, 6.5, body);
    // cabin
    b.box(-6, 7.5, -5.5, 5, 12.5, 5.5, bodyTop);
    // windows
    b.quad([5.05, 8.2, -4.8], [5.05, 8.2, 4.8], [5.05, 12, 4.8], [5.05, 12, -4.8], [1, 0, 0], glass); // windshield
    b.quad([-6.05, 8.2, 4.8], [-6.05, 8.2, -4.8], [-6.05, 12, -4.8], [-6.05, 12, 4.8], [-1, 0, 0], glass); // rear
    b.quad([-5, 8.4, 5.55], [4, 8.4, 5.55], [4, 11.8, 5.55], [-5, 11.8, 5.55], [0, 0, 1], glass);
    b.quad([4, 8.4, -5.55], [-5, 8.4, -5.55], [-5, 11.8, -5.55], [4, 11.8, -5.55], [0, 0, -1], glass);
    // lights
    const head = hex("#fff6c0"), tail = hex("#c22a2a");
    b.box(12, 4.5, -5.5, 12.4, 6.5, -3, head); b.box(12, 4.5, 3, 12.4, 6.5, 5.5, head);
    b.box(-12.4, 4.5, -5.5, -12, 6.5, -3, tail); b.box(-12.4, 4.5, 3, -12, 6.5, 5.5, tail);
    if (police) b.box(-12, 4, -6.6, 12, 5, 6.6, white); // stripe
    return this.upload(b);
  }

  private buildModels() {
    this.carRed = this.carMesh(hex("#d6453b"), false);
    this.carGold = this.carMesh(hex("#e0a020"), false);
    this.carPolice = this.carMesh(hex("#1c2a6b"), true);
    let b = new MeshBuilder();
    b.box(-2.5, 12.5, -4.5, 1.5, 14.5, -0.3, [1, 1, 1]);
    this.lightBar = this.upload(b);
    b = new MeshBuilder();
    b.flat(-14, -9, 14, 9, 0.5, hex("#15171b"));
    this.shadow = this.upload(b);
    // package: cardboard box with tape
    b = new MeshBuilder();
    const card = hex("#c98a2b"), tape = hex("#f7e2a8");
    b.box(-7, -7, -7, 7, 7, 7, card);
    b.box(-1.5, -7.2, -7.2, 1.5, 7.2, 7.2, tape);
    b.box(-7.2, 5.5, -1.5, 7.2, 7.25, 1.5, tape);
    this.pkg = this.upload(b);
    b = new MeshBuilder();
    b.cyl(0, 0, 0.6, 1.1, 20, 20, [1, 1, 1], 28);
    this.disc = this.upload(b);
    b = new MeshBuilder();
    b.ring(0, 0, 0, 12.5, 16, 3, [1, 1, 1], 32);
    b.cyl(0, 0, 0, 2, 6, 6, [1, 1, 1], 16);
    this.ringM = this.upload(b);
    b = new MeshBuilder();
    b.cyl(0, 0, 0, 160, 3, 3, [1, 1, 1], 10, false);
    this.beacon = this.upload(b);
    b = new MeshBuilder();
    const ac: V3 = [1, 1, 1];
    // flat arrow prism pointing +x
    const pts: [number, number][] = [[9, 0], [-1, -6], [-1, -2.5], [-7, -2.5], [-7, 2.5], [-1, 2.5], [-1, 6]];
    const y0 = 0, y1 = 2;
    b.tri([9, y1, 0], [-1, y1, 6], [-1, y1, -6], ac);
    b.tri([-1, y1, -2.5], [-1, y1, 2.5], [-7, y1, 2.5], ac);
    b.tri([-1, y1, -2.5], [-7, y1, 2.5], [-7, y1, -2.5], ac);
    for (let i = 0; i < pts.length; i++) {
      const [ax, az] = pts[i], [bx, bz] = pts[(i + 1) % pts.length];
      b.tri([ax, y0, az], [bx, y0, bz], [bx, y1, bz], ac);
      b.tri([ax, y0, az], [bx, y1, bz], [ax, y1, az], ac);
    }
    this.arrow = this.upload(b);
  }

  private draw(m: Mesh, mat: Mat, override?: V3, emissive = 0, alpha = 1, ranges?: [number, number][]) {
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    const F = 4;
    gl.vertexAttribPointer(this.loc.aPos, 3, gl.FLOAT, false, STRIDE * F, 0);
    gl.vertexAttribPointer(this.loc.aNor, 3, gl.FLOAT, false, STRIDE * F, 3 * F);
    gl.vertexAttribPointer(this.loc.aCol, 3, gl.FLOAT, false, STRIDE * F, 6 * F);
    gl.vertexAttribPointer(this.loc.aUv, 2, gl.FLOAT, false, STRIDE * F, 9 * F);
    gl.uniformMatrix4fv(this.u.uModel, false, mat);
    gl.uniform4f(this.u.uOverride, override ? override[0] : 0, override ? override[1] : 0, override ? override[2] : 0, override ? 1 : 0);
    gl.uniform1f(this.u.uEmissive, emissive);
    gl.uniform1f(this.u.uAlpha, alpha);
    if (ranges) { for (const [f, n] of ranges) if (n > 0) gl.drawArrays(gl.TRIANGLES, f, n); }
    else gl.drawArrays(gl.TRIANGLES, 0, m.count);
  }

  render(g: Game, cam: { x: number; y: number; z: number }, look: V3, wall: number, hudKey: string, drawHud: (ctx: CanvasRenderingContext2D) => void) {
    const gl = this.gl;
    const fog = hex("#8fa6bf");
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight);
    gl.clearColor(fog[0], fog[1], fog[2], 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.disable(gl.CULL_FACE);
    gl.disable(gl.BLEND);
    gl.useProgram(this.prog);
    for (const a of ["aPos", "aNor", "aCol", "aUv"]) gl.enableVertexAttribArray(this.loc[a]);

    const proj = perspective((55 * Math.PI) / 180, W / H, 4, 3000);
    const view = lookAt([cam.x, cam.y, cam.z], look, [0, 1, 0]);
    gl.uniformMatrix4fv(this.u.uViewProj, false, mul(proj, view));
    gl.uniform3f(this.u.uLight, -0.447, 0.845, -0.298); // normalised
    gl.uniform3f(this.u.uEye, cam.x, cam.y, cam.z);
    gl.uniform3f(this.u.uFog, fog[0], fog[1], fog[2]);

    // buildings nearest first, then the rest of the standing scenery, then the ground
    const fx = look[0] - cam.x, fz = look[2] - cam.z, fl = Math.hypot(fx, fz) || 1;
    const ranges: [number, number, number][] = [];
    for (const ch of this.chunks) {
      const dx = ch.x - cam.x, dz = ch.z - cam.z;
      if ((dx * fx + dz * fz) / fl < -140) continue; // well behind the camera
      ranges.push([ch.first, ch.count, dx * dx + dz * dz]);
    }
    ranges.sort((a, b) => a[2] - b[2]);
    const rs: [number, number][] = ranges.map((r) => [r[0], r[1]]);
    rs.push([this.restFirst, this.cityTall.count - this.restFirst]);
    // anything built before the buildings (curbs, trees) goes last
    rs.push([0, this.chunks.length ? this.chunks[0].first : this.restFirst]);
    this.draw(this.cityTall, ident(), undefined, 0, 1, rs);
    this.draw(this.city, ident());

    // pickup: a spinning, bobbing package
    if (g.pickup) {
      const p = g.pickup;
      this.draw(this.pkg, model(p.x, 14 + Math.sin(wall * 3) * 2.5, p.y, wall * 1.6));
    }
    if (g.target) {
      const t = g.target;
      const pulse = 1 + 0.12 * Math.sin(wall * 5);
      this.draw(this.ringM, model(t.x, 0.3, t.y, wall * 0.5, pulse, 1), hex("#5fe08a"), 0.55);
    }
    // police cars
    const on = Math.floor(wall * 8) % 2 === 0;
    for (const p of g.police) {
      this.draw(this.shadow, model(p.x, 0, p.y, -p.angle));
      const m = model(p.x, 0, p.y, -p.angle);
      this.draw(this.carPolice, m);
      this.draw(this.lightBar, m, on ? [1, 0.2, 0.2] : [0.25, 0.45, 1], 1);
      this.draw(this.lightBar, mul(m, model(0, 0, 4.8, 0)), on ? [0.25, 0.45, 1] : [1, 0.2, 0.2], 1);
    }
    // player car
    this.draw(this.shadow, model(g.x, 0, g.y, -g.angle));
    this.draw(g.target ? this.carGold : this.carRed, model(g.x, 0, g.y, -g.angle));

    // guidance arrow above the car, pointing at the current goal
    const goal = g.pickup || g.target;
    if (goal && g.started && !g.over) {
      const dx = goal.x - g.x, dy = goal.y - g.y;
      if (Math.hypot(dx, dy) > 60) {
        const a = Math.atan2(dy, dx);
        this.draw(this.arrow, model(g.x, 24 + Math.sin(wall * 4) * 1.5, g.y, -a), hex(g.pickup ? "#f5b942" : "#5fe08a"), 0.6);
      }
    }

    // translucent effects
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(false);
    if (g.pickup) {
      const pulse = 1 + 0.15 * Math.sin(wall * 6);
      this.draw(this.disc, model(g.pickup.x, 0, g.pickup.y, 0, pulse, 1), hex("#f5b942"), 1, 0.35);
      this.draw(this.beacon, model(g.pickup.x, 0, g.pickup.y, 0), hex("#f5b942"), 1, 0.25);
    }
    if (g.target) {
      this.draw(this.disc, model(g.target.x, 0, g.target.y, 0, 0.8, 1), hex("#5fe08a"), 1, 0.25);
      this.draw(this.beacon, model(g.target.x, 0, g.target.y, 0), hex("#5fe08a"), 1, 0.25);
    }
    gl.depthMask(true);
    for (const a of ["aPos", "aNor", "aCol", "aUv"]) gl.disableVertexAttribArray(this.loc[a]);

    // HUD overlay (drawn into a 2D canvas, shown as a texture)
    gl.disable(gl.DEPTH_TEST);
    gl.bindTexture(gl.TEXTURE_2D, this.hudTex);
    if (hudKey !== this.hudKey) {
      this.hudKey = hudKey;
      this.hudCtx.clearRect(0, 0, W, H);
      drawHud(this.hudCtx);
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, this.hud);
    }
    gl.useProgram(this.oprog);
    const ap = gl.getAttribLocation(this.oprog, "aP");
    gl.bindBuffer(gl.ARRAY_BUFFER, this.quadBuf);
    // only the screen bands that can hold HUD text are composited (cheap on software GL)
    const bands: [number, number][] = [[0, 104]];
    if (!g.started || g.over) bands.push([H / 2 - 72, H / 2 + 72]);
    const qd = new Float32Array(24);
    bands.forEach(([y0, y1], i) => {
      const a = 1 - (2 * y0) / H, b = 1 - (2 * y1) / H;
      qd.set([-1, b, 1, b, 1, a, -1, b, 1, a, -1, a], i * 12);
    });
    gl.bufferSubData(gl.ARRAY_BUFFER, 0, qd);
    gl.enableVertexAttribArray(ap);
    gl.vertexAttribPointer(ap, 2, gl.FLOAT, false, 0, 0);
    gl.uniform1i(gl.getUniformLocation(this.oprog, "uTex"), 0);
    gl.drawArrays(gl.TRIANGLES, 0, bands.length * 6);
    gl.disableVertexAttribArray(ap);
    gl.disable(gl.BLEND);
  }
}
