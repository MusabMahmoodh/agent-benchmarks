// WebGL renderer for Gridlock Courier: a lit 3D city built from boxes, rings and columns
// generated in code. Scene axes: X = map x, Z = map y, Y = height (all in map units).
import { Game, W, H } from "./game";

type M4 = Float32Array;

function m4(): M4 { const m = new Float32Array(16); m[0] = m[5] = m[10] = m[15] = 1; return m; }
function mul(a: M4, b: M4): M4 {
  const o = new Float32Array(16);
  for (let c = 0; c < 4; c++)
    for (let r = 0; r < 4; r++) {
      let s = 0;
      for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k];
      o[c * 4 + r] = s;
    }
  return o;
}
function perspective(fovy: number, aspect: number, near: number, far: number): M4 {
  const f = 1 / Math.tan(fovy / 2), nf = 1 / (near - far);
  const m = new Float32Array(16);
  m[0] = f / aspect; m[5] = f; m[10] = (far + near) * nf; m[11] = -1; m[14] = 2 * far * near * nf;
  return m;
}
function lookAt(ex: number, ey: number, ez: number, tx: number, ty: number, tz: number): M4 {
  let zx = ex - tx, zy = ey - ty, zz = ez - tz;
  let l = Math.hypot(zx, zy, zz) || 1; zx /= l; zy /= l; zz /= l;
  // x = up(0,1,0) x z
  let xx = zz, xy = 0, xz = -zx;
  l = Math.hypot(xx, xy, xz) || 1; xx /= l; xy /= l; xz /= l;
  const yx = zy * xz - zz * xy, yy = zz * xx - zx * xz, yz = zx * xy - zy * xx;
  const m = new Float32Array(16);
  m[0] = xx; m[1] = yx; m[2] = zx;
  m[4] = xy; m[5] = yy; m[6] = zy;
  m[8] = xz; m[9] = yz; m[10] = zz;
  m[12] = -(xx * ex + xy * ey + xz * ez);
  m[13] = -(yx * ex + yy * ey + yz * ez);
  m[14] = -(zx * ex + zy * ey + zz * ez);
  m[15] = 1;
  return m;
}
// translate(x,y,z) * rotateY(ry) * scale(s)
function trs(x: number, y: number, z: number, ry = 0, sx = 1, sy = 1, sz = 1): M4 {
  const c = Math.cos(ry), s = Math.sin(ry);
  const m = new Float32Array(16);
  m[0] = c * sx; m[2] = -s * sx;
  m[5] = sy;
  m[8] = s * sz; m[10] = c * sz;
  m[12] = x; m[13] = y; m[14] = z; m[15] = 1;
  return m;
}

function hex(c: string): [number, number, number] {
  const n = parseInt(c.slice(1, 7), 16);
  return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
}
type RGB = [number, number, number];

// Vertex layout: position(3) normal(3) colour(3)
class MeshBuilder {
  d: number[] = [];
  private v(x: number, y: number, z: number, n: number[], c: RGB) { this.d.push(x, y, z, n[0], n[1], n[2], c[0], c[1], c[2]); }
  quad(p: number[][], n: number[], c: RGB) {
    this.v(p[0][0], p[0][1], p[0][2], n, c); this.v(p[1][0], p[1][1], p[1][2], n, c); this.v(p[2][0], p[2][1], p[2][2], n, c);
    this.v(p[0][0], p[0][1], p[0][2], n, c); this.v(p[2][0], p[2][1], p[2][2], n, c); this.v(p[3][0], p[3][1], p[3][2], n, c);
  }
  box(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, c: RGB, top: RGB = c, bottom = false) {
    this.quad([[x0, y1, z0], [x0, y1, z1], [x1, y1, z1], [x1, y1, z0]], [0, 1, 0], top);
    if (bottom) this.quad([[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]], [0, -1, 0], c);
    this.quad([[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]], [1, 0, 0], c);
    this.quad([[x0, y0, z1], [x0, y1, z1], [x0, y1, z0], [x0, y0, z0]], [-1, 0, 0], c);
    this.quad([[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], [0, 0, 1], c);
    this.quad([[x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0]], [0, 0, -1], c);
  }
  // flat horizontal ring (annulus) at height y
  ring(rIn: number, rOut: number, y: number, segs: number, c: RGB) {
    for (let i = 0; i < segs; i++) {
      const a0 = (i / segs) * Math.PI * 2, a1 = ((i + 1) / segs) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      this.quad([[c0 * rIn, y, s0 * rIn], [c1 * rIn, y, s1 * rIn], [c1 * rOut, y, s1 * rOut], [c0 * rOut, y, s0 * rOut]], [0, 1, 0], c);
    }
  }
  // open cylinder wall
  tube(r: number, y0: number, y1: number, segs: number, c: RGB) {
    for (let i = 0; i < segs; i++) {
      const a0 = (i / segs) * Math.PI * 2, a1 = ((i + 1) / segs) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0), c1 = Math.cos(a1), s1 = Math.sin(a1);
      const am = (a0 + a1) / 2;
      this.quad([[c0 * r, y0, s0 * r], [c0 * r, y1, s0 * r], [c1 * r, y1, s1 * r], [c1 * r, y0, s1 * r]], [Math.cos(am), 0, Math.sin(am)], c);
    }
  }
  disc(r: number, y: number, segs: number, c: RGB) { this.ring(0, r, y, segs, c); }
}

type Mesh = { buf: WebGLBuffer; count: number };

// Lighting is computed per vertex (flat faces make that look the same as per pixel) so the
// fragment shader stays cheap; software WebGL renderers are limited by per-pixel work.
const VS = `
attribute vec3 aPos; attribute vec3 aNormal; attribute vec3 aColor;
uniform mat4 uViewProj; uniform mat4 uModel;
uniform vec3 uLightDir; uniform vec3 uCamPos; uniform vec4 uTint; uniform vec3 uEmissive; uniform float uUnlit;
varying vec4 vColor; varying float vDist;
void main() {
  vec4 w = uModel * vec4(aPos, 1.0);
  vec3 n = normalize((uModel * vec4(aNormal, 0.0)).xyz);
  float diff = max(dot(n, uLightDir), 0.0);
  float hemi = 0.5 + 0.5 * n.y;
  vec3 base = aColor * uTint.rgb;
  vec3 lit = base * (0.32 + 0.22 * hemi + 0.62 * diff);
  vec3 v = normalize(uCamPos - w.xyz);
  vec3 h = normalize(uLightDir + v);
  lit += vec3(0.16) * pow(max(dot(n, h), 0.0), 16.0) * step(0.001, diff);
  vColor = vec4(mix(lit, base, uUnlit) + uEmissive, uTint.a);
  gl_Position = uViewProj * w;
  vDist = gl_Position.w;
}`;
const FS = `
precision mediump float;
varying vec4 vColor; varying float vDist;
uniform vec3 uFogColor;
void main() {
  float fog = clamp((vDist - 420.0) / 900.0, 0.0, 0.85);
  gl_FragColor = vec4(mix(vColor.rgb, uFogColor, fog), vColor.a);
}`;
const HUD_VS = `
attribute vec2 aPos; varying vec2 vUv;
void main() { vUv = vec2(aPos.x * 0.5 + 0.5, 0.5 - aPos.y * 0.5); gl_Position = vec4(aPos, 0.0, 1.0); }`;
const HUD_FS = `
precision mediump float;
varying vec2 vUv; uniform sampler2D uTex; uniform vec4 uOverlay;
void main() {
  vec4 t = texture2D(uTex, vUv);
  // premultiplied result: HUD over the red flash overlay
  gl_FragColor = vec4(t.rgb * t.a + uOverlay.rgb * uOverlay.a * (1.0 - t.a), t.a + uOverlay.a * (1.0 - t.a));
}`;

const SKY: RGB = [0.53, 0.68, 0.84];

export class Renderer {
  private gl: WebGLRenderingContext;
  private prog: WebGLProgram;
  private hudProg: WebGLProgram;
  private u: Record<string, WebGLUniformLocation | null> = {};
  private hu: Record<string, WebGLUniformLocation | null> = {};
  private aPos: number; private aNormal: number; private aColor: number; private hPos: number;
  private city: Mesh;
  private player: Mesh; private playerFlash: Mesh; private police: Mesh; private lightRed: Mesh; private lightBlue: Mesh;
  private pkg: Mesh; private shadow: Mesh; private pickRing: Mesh; private beam: Mesh; private targetRing: Mesh; private arrow: Mesh;
  private hudBuf: WebGLBuffer; private hudTex: WebGLTexture;
  private hudKey = "";
  private hudCanvas: HTMLCanvasElement; private hudCtx: CanvasRenderingContext2D;

  static create(canvas: HTMLCanvasElement, game: Game): Renderer | null {
    const opts: WebGLContextAttributes = { antialias: false, alpha: false, preserveDrawingBuffer: false, premultipliedAlpha: false };
    const gl = (canvas.getContext("webgl", opts) || canvas.getContext("experimental-webgl", opts)) as WebGLRenderingContext | null;
    if (!gl) return null;
    return new Renderer(gl, game);
  }

  private constructor(gl: WebGLRenderingContext, private game: Game) {
    this.gl = gl;
    this.prog = this.program(VS, FS);
    this.hudProg = this.program(HUD_VS, HUD_FS);
    for (const n of ["uViewProj", "uModel", "uLightDir", "uCamPos", "uTint", "uEmissive", "uUnlit", "uFogColor"]) this.u[n] = gl.getUniformLocation(this.prog, n);
    for (const n of ["uTex", "uOverlay"]) this.hu[n] = gl.getUniformLocation(this.hudProg, n);
    this.aPos = gl.getAttribLocation(this.prog, "aPos");
    this.aNormal = gl.getAttribLocation(this.prog, "aNormal");
    this.aColor = gl.getAttribLocation(this.prog, "aColor");
    this.hPos = gl.getAttribLocation(this.hudProg, "aPos");

    this.city = this.upload(this.buildCity());
    this.player = this.upload(this.buildCar([0.91, 0.27, 0.17]));
    this.playerFlash = this.upload(this.buildCar([1, 1, 1]));
    this.police = this.upload(this.buildPolice());
    const lr = new MeshBuilder(); lr.box(-2, 0, -6, 2, 3, -1, [1, 0.2, 0.2]); this.lightRed = this.upload(lr);
    const lb = new MeshBuilder(); lb.box(-2, 0, 1, 2, 3, 6, [0.25, 0.4, 1]); this.lightBlue = this.upload(lb);
    const pk = new MeshBuilder();
    pk.box(-6, 0, -6, 6, 10, 6, [0.76, 0.48, 0.1], [0.8, 0.52, 0.12]);
    pk.box(-6.3, 0, -1.2, 6.3, 10.3, 1.2, [0.96, 0.84, 0.6]);
    pk.box(-1.2, 0, -6.3, 1.2, 10.3, 6.3, [0.96, 0.84, 0.6]);
    this.pkg = this.upload(pk);
    const sh = new MeshBuilder(); sh.disc(1, 0, 20, [0, 0, 0]); this.shadow = this.upload(sh);
    const pr = new MeshBuilder(); pr.ring(0.78, 1, 0, 40, [1, 0.67, 0.16]); this.pickRing = this.upload(pr);
    const bm = new MeshBuilder(); bm.tube(1, 0, 1, 24, [1, 1, 1]); this.beam = this.upload(bm);
    const tr = new MeshBuilder();
    tr.ring(0.8, 1, 0, 40, [0.23, 0.89, 0.48]); tr.ring(0.25, 0.4, 0, 24, [0.23, 0.89, 0.48]);
    this.targetRing = this.upload(tr);
    const ar = new MeshBuilder();
    const ac: RGB = [1, 1, 1];
    ar.quad([[12, 0, 0], [-4, 0, -8], [-1, 0, 0], [-4, 0, 8]], [0, 1, 0], ac);
    ar.quad([[-4, 0, 8], [-1, 0, 0], [-4, 0, -8], [12, 0, 0]], [0, -1, 0], ac);
    this.arrow = this.upload(ar);

    this.hudBuf = gl.createBuffer()!;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.hudBuf);
    // HUD quads in pixels: whole screen, top bar, bottom message strip, centre panel
    const rects = [[0, 0, W, H], [0, 0, W, 46], [0, H - 56, W, H], [W / 2 - 270, H / 2 - 90, W / 2 + 270, H / 2 + 90]];
    const hv: number[] = [];
    for (const [x0, y0, x1, y1] of rects) {
      const a = (x0 / W) * 2 - 1, bq = (x1 / W) * 2 - 1, c = 1 - (y1 / H) * 2, d = 1 - (y0 / H) * 2;
      hv.push(a, c, bq, c, bq, d, a, c, bq, d, a, d);
    }
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(hv), gl.STATIC_DRAW);
    this.hudTex = gl.createTexture()!;
    gl.bindTexture(gl.TEXTURE_2D, this.hudTex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    this.hudCanvas = document.createElement("canvas");
    this.hudCanvas.width = W; this.hudCanvas.height = H;
    this.hudCtx = this.hudCanvas.getContext("2d")!;
  }

  private program(vs: string, fs: string): WebGLProgram {
    const gl = this.gl;
    const sh = (type: number, src: string) => {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src); gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error("shader: " + gl.getShaderInfoLog(s));
      return s;
    };
    const p = gl.createProgram()!;
    gl.attachShader(p, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error("program: " + gl.getProgramInfoLog(p));
    return p;
  }

  private upload(b: MeshBuilder): Mesh {
    const gl = this.gl;
    const buf = gl.createBuffer()!;
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(b.d), gl.STATIC_DRAW);
    return { buf, count: b.d.length / 9 };
  }

  private buildCity(): MeshBuilder {
    const g = this.game, b = new MeshBuilder();
    // countryside around the city, then the asphalt of the whole city (everything not built on is road)
    b.quad([[-3000, -0.5, -3000], [-3000, -0.5, 3000], [3000, -0.5, 3000], [3000, -0.5, -3000]], [0, 1, 0], [0.33, 0.47, 0.3]);
    b.quad([[-20, 0, -20], [-20, 0, H + 20], [W + 20, 0, H + 20], [W + 20, 0, -20]], [0, 1, 0], [0.24, 0.25, 0.28]);
    // lane markings: dashed centre lines, skipping the intersections
    const yellow: RGB = [0.85, 0.79, 0.35];
    const nearAny = (v: number, list: number[]) => list.some((r) => Math.abs(v - r) < 36);
    for (const vx of g.vRoads)
      for (let z = 4; z < H - 4; z += 26) if (!nearAny(z + 7, g.hRoads)) b.quad([[vx - 1.2, 0.15, z], [vx - 1.2, 0.15, z + 14], [vx + 1.2, 0.15, z + 14], [vx + 1.2, 0.15, z]], [0, 1, 0], yellow);
    for (const hz of g.hRoads)
      for (let x = 4; x < W - 4; x += 26) if (!nearAny(x + 7, g.vRoads)) b.quad([[x, 0.15, hz - 1.2], [x, 0.15, hz + 1.2], [x + 14, 0.15, hz + 1.2], [x + 14, 0.15, hz - 1.2]], [0, 1, 0], yellow);
    // zebra crossings at the intersections
    const white: RGB = [0.86, 0.86, 0.84];
    for (const vx of g.vRoads)
      for (const hz of g.hRoads) {
        for (const side of [-1, 1]) {
          const zc = hz + side * 38;
          for (let k = -24; k <= 20; k += 9) b.quad([[vx + k, 0.12, zc - 4], [vx + k, 0.12, zc + 4], [vx + k + 5, 0.12, zc + 4], [vx + k + 5, 0.12, zc - 4]], [0, 1, 0], white);
          const xc = vx + side * 38;
          for (let k = -24; k <= 20; k += 9) b.quad([[xc - 4, 0.12, hz + k], [xc - 4, 0.12, hz + k + 5], [xc + 4, 0.12, hz + k + 5], [xc + 4, 0.12, hz + k]], [0, 1, 0], white);
        }
      }
    // city edge: a low concrete barrier with stripes
    const wallC: RGB = [0.62, 0.6, 0.56], stripe: RGB = [0.85, 0.3, 0.2];
    b.box(-8, 0, -8, W + 8, 8, 0, wallC); b.box(-8, 0, H, W + 8, 8, H + 8, wallC);
    b.box(-8, 0, 0, 0, 8, H, wallC); b.box(W, 0, 0, W + 8, 8, H, wallC);
    for (let x = 10; x < W; x += 40) { b.box(x, 8, -8, x + 16, 8.6, 0, stripe, stripe); b.box(x, 8, H, x + 16, 8.6, H + 8, stripe, stripe); }
    for (let z = 10; z < H; z += 40) { b.box(-8, 8, z, 0, 8.6, z + 16, stripe, stripe); b.box(W, 8, z, W + 8, 8.6, z + 16, stripe, stripe); }
    // blocks: sidewalk slab, building, roof details and windows
    const walk: RGB = [0.6, 0.6, 0.57], glassDark: RGB = [0.16, 0.2, 0.26], glassLit: RGB = [0.95, 0.85, 0.55];
    let wseed = 1;
    const wr = () => { wseed = (wseed * 16807) % 2147483647; return wseed / 2147483647; };
    for (const bd of g.buildings) {
      const x0 = bd.x, z0 = bd.y, x1 = bd.x + bd.w, z1 = bd.y + bd.h;
      b.box(x0, 0, z0, x1, 1.5, z1, walk);
      const bx0 = x0 + 5, bz0 = z0 + 5, bx1 = x1 - 5, bz1 = z1 - 5, hh = bd.height;
      if (bx1 - bx0 < 4 || bz1 - bz0 < 4) continue;
      const wallCol = hex(bd.color), roofCol = hex(bd.roof);
      b.box(bx0, 1.5, bz0, bx1, hh, bz1, wallCol, roofCol);
      // roof parapet and a rooftop unit
      const par: RGB = [wallCol[0] * 0.8, wallCol[1] * 0.8, wallCol[2] * 0.8];
      b.box(bx0, hh, bz0, bx1, hh + 3, bz0 + 2, par); b.box(bx0, hh, bz1 - 2, bx1, hh + 3, bz1, par);
      b.box(bx0, hh, bz0, bx0 + 2, hh + 3, bz1, par); b.box(bx1 - 2, hh, bz0, bx1, hh + 3, bz1, par);
      const cx = (bx0 + bx1) / 2, cz = (bz0 + bz1) / 2;
      b.box(cx - 8, hh, cz - 6, cx + 8, hh + 9, cz + 6, [0.55, 0.57, 0.6]);
      // windows: a glass band per floor on each side, with some lit windows in front of it
      const off = 0.4, off2 = 0.8;
      const lit = (x: number, y: number, z: number, side: number) => {
        if (side === 0) b.quad([[x, y, bz1 + off2], [x + 7, y, bz1 + off2], [x + 7, y + 7, bz1 + off2], [x, y + 7, bz1 + off2]], [0, 0, 1], glassLit);
        else if (side === 1) b.quad([[x + 7, y, bz0 - off2], [x, y, bz0 - off2], [x, y + 7, bz0 - off2], [x + 7, y + 7, bz0 - off2]], [0, 0, -1], glassLit);
        else if (side === 2) b.quad([[bx1 + off2, y, z + 7], [bx1 + off2, y, z], [bx1 + off2, y + 7, z], [bx1 + off2, y + 7, z + 7]], [1, 0, 0], glassLit);
        else b.quad([[bx0 - off2, y, z], [bx0 - off2, y, z + 7], [bx0 - off2, y + 7, z + 7], [bx0 - off2, y + 7, z]], [-1, 0, 0], glassLit);
      };
      const ex0 = bx0 + 5, ex1 = bx1 - 5, ez0 = bz0 + 5, ez1 = bz1 - 5;
      for (let y = 10; y + 8 < hh - 4; y += 14) {
        const y1 = y + 8;
        if (ex1 > ex0) {
          b.quad([[ex0, y, bz1 + off], [ex1, y, bz1 + off], [ex1, y1, bz1 + off], [ex0, y1, bz1 + off]], [0, 0, 1], glassDark);
          b.quad([[ex1, y, bz0 - off], [ex0, y, bz0 - off], [ex0, y1, bz0 - off], [ex1, y1, bz0 - off]], [0, 0, -1], glassDark);
          for (let x = ex0 + 2; x + 7 < ex1; x += 12) {
            if (wr() < 0.18) lit(x, y + 0.5, 0, 0);
            if (wr() < 0.18) lit(x, y + 0.5, 0, 1);
          }
        }
        if (ez1 > ez0) {
          b.quad([[bx1 + off, y, ez1], [bx1 + off, y, ez0], [bx1 + off, y1, ez0], [bx1 + off, y1, ez1]], [1, 0, 0], glassDark);
          b.quad([[bx0 - off, y, ez0], [bx0 - off, y, ez1], [bx0 - off, y1, ez1], [bx0 - off, y1, ez0]], [-1, 0, 0], glassDark);
          for (let z = ez0 + 2; z + 7 < ez1; z += 12) {
            if (wr() < 0.18) lit(0, y + 0.5, z, 2);
            if (wr() < 0.18) lit(0, y + 0.5, z, 3);
          }
        }
      }
    }
    return b;
  }

  // car facing +X, centred on the origin, sitting on y = 0
  private wheels(b: MeshBuilder) {
    const tyre: RGB = [0.08, 0.08, 0.09];
    for (const wx of [-8, 7]) for (const s of [-1, 1]) b.box(wx - 3, 0, s * 7.6 - 1.6, wx + 3, 6, s * 7.6 + 1.6, tyre);
  }
  private buildCar(body: RGB): MeshBuilder {
    const b = new MeshBuilder();
    const glass: RGB = [0.16, 0.21, 0.26];
    this.wheels(b);
    b.box(-13, 2.5, -7, 13, 8, 7, body);
    b.box(-8, 8, -6, 5, 13, 6, glass, [body[0] * 0.85, body[1] * 0.85, body[2] * 0.85]);
    b.box(12.6, 4.5, -6, 13.3, 6.5, -3, [1, 0.96, 0.63]); b.box(12.6, 4.5, 3, 13.3, 6.5, 6, [1, 0.96, 0.63]);
    b.box(-13.3, 4.5, -6, -12.6, 6.5, -3, [0.8, 0.1, 0.1]); b.box(-13.3, 4.5, 3, -12.6, 6.5, 6, [0.8, 0.1, 0.1]);
    return b;
  }
  private buildPolice(): MeshBuilder {
    const b = new MeshBuilder();
    const white: RGB = [0.95, 0.95, 0.95], navy: RGB = [0.11, 0.16, 0.29], glass: RGB = [0.16, 0.21, 0.26];
    this.wheels(b);
    b.box(-13, 2.5, -7, -5, 8, 7, white); b.box(-5, 2.5, -7.05, 5, 8, 7.05, navy); b.box(5, 2.5, -7, 13, 8, 7, white);
    b.box(-8, 8, -6, 5, 13, 6, glass, white);
    b.box(-2.5, 13, -6.5, 2.5, 13.5, 6.5, [0.2, 0.2, 0.22]);
    b.box(12.6, 4.5, -6, 13.3, 6.5, -3, [1, 0.96, 0.63]); b.box(12.6, 4.5, 3, 13.3, 6.5, 6, [1, 0.96, 0.63]);
    return b;
  }

  private bind(m: Mesh) {
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, m.buf);
    gl.vertexAttribPointer(this.aPos, 3, gl.FLOAT, false, 36, 0);
    gl.vertexAttribPointer(this.aNormal, 3, gl.FLOAT, false, 36, 12);
    gl.vertexAttribPointer(this.aColor, 3, gl.FLOAT, false, 36, 24);
  }
  private draw(m: Mesh, model: M4, tint: number[] = [1, 1, 1, 1], emissive: number[] = [0, 0, 0], unlit = 0) {
    const gl = this.gl;
    this.bind(m);
    gl.uniformMatrix4fv(this.u.uModel, false, model);
    gl.uniform4fv(this.u.uTint, tint);
    gl.uniform3fv(this.u.uEmissive, emissive);
    gl.uniform1f(this.u.uUnlit, unlit);
    gl.drawArrays(gl.TRIANGLES, 0, m.count);
  }

  render(now: number) {
    const gl = this.gl, g = this.game;
    if (gl.isContextLost()) return;
    gl.viewport(0, 0, W, H);
    gl.clearColor(SKY[0], SKY[1], SKY[2], 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.enable(gl.CULL_FACE);
    gl.cullFace(gl.BACK);
    gl.frontFace(gl.CCW);
    gl.disable(gl.BLEND);

    gl.useProgram(this.prog);
    gl.enableVertexAttribArray(this.aPos);
    gl.enableVertexAttribArray(this.aNormal);
    gl.enableVertexAttribArray(this.aColor);
    const cam = g.cam, look = g.camLook;
    const vp = mul(perspective((58 * Math.PI) / 180, W / H, 2, 4000), lookAt(cam.x, cam.y, cam.z, look.x, look.y, look.z));
    gl.uniformMatrix4fv(this.u.uViewProj, false, vp);
    const L = [-0.45, 0.8, -0.35], ll = Math.hypot(L[0], L[1], L[2]);
    gl.uniform3f(this.u.uLightDir, L[0] / ll, L[1] / ll, L[2] / ll);
    gl.uniform3f(this.u.uCamPos, cam.x, cam.y, cam.z);
    gl.uniform3fv(this.u.uFogColor, SKY);

    // opaque scene
    this.draw(this.city, m4());
    gl.disable(gl.CULL_FACE); // car parts and markers are simple enough to draw both sides
    const chasing = g.chaseTimer > 0;
    const blink = Math.floor(now / 150) % 2 === 0;
    for (const p of g.police) {
      const model = trs(p.x, 0, p.y, -p.a);
      this.draw(this.police, model);
      const lightM = mul(model, trs(0, 13.5, 0));
      this.draw(this.lightRed, lightM, chasing && blink ? [1, 1, 1, 1] : [0.45, 0.4, 0.4, 1], chasing && blink ? [0.6, 0.1, 0.1] : [0, 0, 0], chasing && blink ? 1 : 0);
      this.draw(this.lightBlue, lightM, chasing && !blink ? [1, 1, 1, 1] : [0.4, 0.4, 0.5, 1], chasing && !blink ? [0.1, 0.15, 0.6] : [0, 0, 0], chasing && !blink ? 1 : 0);
    }
    const carM = trs(g.x, 0, g.y, -g.a);
    this.draw(g.flash > 0 ? this.playerFlash : this.player, carM, [1, 1, 1, 1], g.flash > 0 ? [0.25, 0.25, 0.25] : [0, 0, 0]);
    if (!g.pickup && g.target) this.draw(this.pkg, mul(carM, trs(-4, 13, 0, 0, 0.6, 0.6, 0.6)));
    const spin = now / 600;
    const bob = Math.sin(now / 250) * 2;
    if (g.pickup) this.draw(this.pkg, trs(g.pickup.x, 10 + bob, g.pickup.y, spin));

    // translucent: shadows, marker rings and beams
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(false);
    const sh = (x: number, z: number, a: number) => this.draw(this.shadow, trs(x, 0.3, z, -a, 16, 1, 10), [1, 1, 1, 0.35], [0, 0, 0], 1);
    sh(g.x + 2, g.y + 2, g.a);
    for (const p of g.police) sh(p.x + 2, p.y + 2, p.a);
    const pulse = 1 + Math.sin(now / 180) * 0.15;
    if (g.pickup) {
      this.draw(this.shadow, trs(g.pickup.x, 0.3, g.pickup.y, 0, 7, 1, 7), [1, 1, 1, 0.3], [0, 0, 0], 1);
      this.draw(this.pickRing, trs(g.pickup.x, 0.4, g.pickup.y, 0, 20 * pulse, 1, 20 * pulse), [1, 1, 1, 0.9], [0.2, 0.1, 0], 1);
      this.draw(this.beam, trs(g.pickup.x, 0, g.pickup.y, 0, 18, 140, 18), [1, 0.67, 0.16, 0.22], [0, 0, 0], 1);
    }
    if (g.target) {
      this.draw(this.targetRing, trs(g.target.x, 0.4, g.target.y, now / 900, 20 * pulse, 1, 20 * pulse), [1, 1, 1, 0.95], [0, 0.1, 0.05], 1);
      this.draw(this.beam, trs(g.target.x, 0, g.target.y, 0, 18, 160, 18), [0.23, 0.89, 0.48, 0.25], [0, 0, 0], 1);
    }
    gl.depthMask(true);
    // arrow toward the current objective, floating above the car
    const goal = g.pickup || g.target;
    if (goal && g.started && !g.over) {
      const ang = Math.atan2(goal.y - g.y, goal.x - g.x);
      const col = g.pickup ? [1, 0.7, 0.28, 1] : [0.23, 0.89, 0.48, 1];
      gl.disable(gl.DEPTH_TEST);
      this.draw(this.arrow, trs(g.x, 26, g.y, -ang, 1.1, 1, 1.1), col, [0, 0, 0], 1);
      gl.enable(gl.DEPTH_TEST);
    }
    gl.disableVertexAttribArray(this.aNormal);
    gl.disableVertexAttribArray(this.aColor);

    // HUD overlay
    gl.disable(gl.DEPTH_TEST);
    gl.useProgram(this.hudProg);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, this.hudTex);
    const key = g.hudKey();
    if (key !== this.hudKey) {
      this.hudKey = key;
      g.drawHud(this.hudCtx);
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, this.hudCanvas);
    }
    gl.uniform1i(this.hu.uTex, 0);
    const fa = g.flash > 0.2 ? (g.flash - 0.2) * 0.5 : 0;
    gl.uniform4f(this.hu.uOverlay, 1, 0.16, 0.16, fa);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.hudBuf);
    gl.vertexAttribPointer(this.hPos, 2, gl.FLOAT, false, 8, 0);
    gl.enableVertexAttribArray(this.hPos);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    // only shade the parts of the screen the HUD covers (per-pixel work is costly on software WebGL)
    if (fa > 0) gl.drawArrays(gl.TRIANGLES, 0, 6);
    else {
      gl.drawArrays(gl.TRIANGLES, 6, 12);
      if (!g.started || g.over) gl.drawArrays(gl.TRIANGLES, 18, 6);
    }
    gl.disableVertexAttribArray(this.hPos);
    gl.disable(gl.BLEND);
    gl.enable(gl.DEPTH_TEST);
  }
}

