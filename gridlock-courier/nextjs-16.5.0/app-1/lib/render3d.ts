// WebGL renderer for Gridlock Courier. All geometry, colours and textures are generated here.
// Scene coordinates: x and y are the map's units (x right, y down the map), z is height above the street.

export type Vec3 = { x: number; y: number; z: number };

export type SceneStatic = {
  cols: number;
  rows: number;
  tile: number;
  kind: number[][]; // 0 block, 1 road, 2 bridge, 3 water, 4 park
  colors: string[][];
  heights: number[][];
};

export type SceneDynamic = {
  camera: Vec3;
  look: Vec3;
  time: number;
  car: { x: number; y: number; angle: number; visible: boolean; carrying: boolean; color?: string; firstPerson?: boolean };
  walker?: { x: number; y: number; angle: number; phase: number; moving: boolean; visible: boolean; carrying: boolean } | null;
  cars?: { x: number; y: number; angle: number; color: string }[];
  police: { x: number; y: number; angle: number }[];
  pickup: { x: number; y: number } | null;
  target: { x: number; y: number } | null;
  people?: { x: number; y: number; angle: number; phase: number; color: string }[];
  helicopters?: { x: number; y: number; z: number; angle: number; rotor: number }[];
  stores?: { x: number; y: number; face: number; open: boolean }[];
  station?: { x: number; y: number; face: number } | null;
};

const FLOATS = 10; // pos3 normal3 color3 material1
// materials
const M_PLAIN = 0;
const M_WALL = 1;
const M_ROAD = 2;
const M_GLOW = 3;
const M_GROUND = 4;
const M_GLASS = 5;
const M_WATER = 6;
const K_ROAD = 1, K_BRIDGE = 2, K_WATER = 3, K_PARK = 4;
const CHUNK = 10; // tiles per side of a static geometry chunk
const VIEW_DIST = 1250; // chunks further than this from the camera are not drawn (fully fogged)
const WATER_Z = -5;

type RGB = [number, number, number];

function hexRgb(h: string): RGB {
  const v = parseInt(h.slice(1), 16);
  return [((v >> 16) & 255) / 255, ((v >> 8) & 255) / 255, (v & 255) / 255];
}

class MeshBuilder {
  data: number[] = [];
  get count() {
    return this.data.length / FLOATS;
  }
  private v(p: number[], n: number[], c: RGB, m: number) {
    this.data.push(p[0], p[1], p[2], n[0], n[1], n[2], c[0], c[1], c[2], m);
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
}

const VS = `
attribute vec3 aPos;
attribute vec3 aNor;
attribute vec3 aCol;
attribute float aMat;
uniform mat4 uVP;
varying vec3 vPos;
varying vec3 vNor;
varying vec3 vCol;
varying float vMat;
void main() {
  vPos = aPos; vNor = aNor; vCol = aCol; vMat = aMat;
  gl_Position = uVP * vec4(aPos, 1.0);
}`;

const FS = `
precision mediump float;
varying vec3 vPos;
varying vec3 vNor;
varying vec3 vCol;
varying float vMat;
uniform vec3 uLight;
uniform vec3 uEye;
uniform vec3 uSky;
uniform float uTime;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void main() {
  vec3 n = normalize(vNor);
  vec3 col = vCol;
  float m = vMat;
  if (m > 2.5 && m < 3.5) {
    gl_FragColor = vec4(col, 1.0);
  } else {
    if (m > 0.5 && m < 1.5) {
      // building wall: a grid of windows
      float u = abs(n.x) > 0.5 ? vPos.y : vPos.x;
      vec2 g = vec2(fract(u / 7.0), fract((vPos.z - 3.0) / 8.0));
      float win = step(0.22, g.x) * step(g.x, 0.78) * step(0.3, g.y) * step(g.y, 0.8) * step(5.0, vPos.z);
      float lit = step(0.82, hash(floor(vec2(u / 7.0, (vPos.z - 3.0) / 8.0)) + floor(vPos.xy / 40.0)));
      vec3 glass = mix(vec3(0.18, 0.26, 0.36), vec3(1.0, 0.86, 0.5), lit);
      col = mix(col, glass, win);
    } else if (m > 1.5 && m < 2.5) {
      // asphalt grain
      float h = hash(floor(vPos.xy * 0.7));
      col *= 0.9 + 0.2 * h;
    } else if (m > 3.5 && m < 4.5) {
      float h = hash(floor(vPos.xy * 0.25));
      col *= 0.85 + 0.3 * h;
    } else if (m > 5.5) {
      // water: moving ripples
      float w = sin(vPos.x * 0.09 + uTime * 1.6) * sin(vPos.y * 0.07 - uTime * 1.2) + 0.5 * sin((vPos.x + vPos.y) * 0.16 + uTime * 2.3);
      col *= 0.9 + 0.12 * w;
      n = normalize(vec3(0.08 * w, 0.06 * w, 1.0));
    }
    float diff = max(dot(n, uLight), 0.0);
    float hemi = 0.5 + 0.5 * n.z;
    vec3 lightCol = vec3(0.30, 0.32, 0.38) * (0.6 + 0.6 * hemi) + vec3(1.0, 0.95, 0.85) * diff * 0.75;
    col = col * lightCol;
    if (m > 4.5) {
      vec3 v = normalize(uEye - vPos);
      vec3 r = reflect(-uLight, n);
      col += vec3(0.6) * pow(max(dot(r, v), 0.0), 24.0);
    }
    gl_FragColor = vec4(col, 1.0);
  }
  float d = distance(uEye, vPos);
  float f = clamp((d - 450.0) / 750.0, 0.0, 1.0);
  gl_FragColor.rgb = mix(gl_FragColor.rgb, uSky, f);
}`;

function perspective(fovy: number, aspect: number, near: number, far: number): Float32Array {
  const f = 1 / Math.tan(fovy / 2);
  const nf = 1 / (near - far);
  // Mirrored in x: the map's y axis points "down", so the scene is left-handed; mirroring keeps
  // left and right where a driver expects them.
  return new Float32Array([-f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, (far + near) * nf, -1, 0, 0, 2 * far * near * nf, 0]);
}

function lookAt(e: Vec3, t: Vec3, up: number[]): Float32Array {
  let zx = e.x - t.x, zy = e.y - t.y, zz = e.z - t.z;
  let l = Math.hypot(zx, zy, zz) || 1;
  zx /= l; zy /= l; zz /= l;
  let xx = up[1] * zz - up[2] * zy, xy = up[2] * zx - up[0] * zz, xz = up[0] * zy - up[1] * zx;
  l = Math.hypot(xx, xy, xz) || 1;
  xx /= l; xy /= l; xz /= l;
  const yx = zy * xz - zz * xy, yy = zz * xx - zx * xz, yz = zx * xy - zy * xx;
  return new Float32Array([
    xx, yx, zx, 0,
    xy, yy, zy, 0,
    xz, yz, zz, 0,
    -(xx * e.x + xy * e.y + xz * e.z), -(yx * e.x + yy * e.y + yz * e.z), -(zx * e.x + zy * e.y + zz * e.z), 1,
  ]);
}

function mul(a: Float32Array, b: Float32Array): Float32Array {
  const o = new Float32Array(16);
  for (let c = 0; c < 4; c++)
    for (let r = 0; r < 4; r++) {
      let s = 0;
      for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k];
      o[c * 4 + r] = s;
    }
  return o;
}

export class Renderer3D {
  private gl: WebGLRenderingContext;
  private prog: WebGLProgram;
  private staticBuf: WebGLBuffer;
  private staticCount = 0;
  private chunks: { buf: WebGLBuffer; count: number; x0: number; y0: number; x1: number; y1: number }[] = [];
  private dynBuf: WebGLBuffer;
  private loc: { pos: number; nor: number; col: number; mat: number; vp: WebGLUniformLocation | null; light: WebGLUniformLocation | null; eye: WebGLUniformLocation | null; sky: WebGLUniformLocation | null; time: WebGLUniformLocation | null };
  private sky: RGB = [0.55, 0.7, 0.86];

  static create(canvas: HTMLCanvasElement, scene: SceneStatic): Renderer3D | null {
    const opts: WebGLContextAttributes = { antialias: false, preserveDrawingBuffer: true, alpha: false };
    const gl = (canvas.getContext("webgl", opts) || canvas.getContext("experimental-webgl", opts)) as WebGLRenderingContext | null;
    if (!gl) return null;
    try {
      return new Renderer3D(gl, scene);
    } catch {
      return null;
    }
  }

  private constructor(gl: WebGLRenderingContext, scene: SceneStatic) {
    this.gl = gl;
    const sh = (type: number, src: string) => {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || "shader");
      return s;
    };
    const p = gl.createProgram()!;
    gl.attachShader(p, sh(gl.VERTEX_SHADER, VS));
    gl.attachShader(p, sh(gl.FRAGMENT_SHADER, FS));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) || "link");
    this.prog = p;
    this.loc = {
      pos: gl.getAttribLocation(p, "aPos"),
      nor: gl.getAttribLocation(p, "aNor"),
      col: gl.getAttribLocation(p, "aCol"),
      mat: gl.getAttribLocation(p, "aMat"),
      vp: gl.getUniformLocation(p, "uVP"),
      light: gl.getUniformLocation(p, "uLight"),
      eye: gl.getUniformLocation(p, "uEye"),
      sky: gl.getUniformLocation(p, "uSky"),
      time: gl.getUniformLocation(p, "uTime"),
    };
    this.staticBuf = gl.createBuffer()!;
    this.dynBuf = gl.createBuffer()!;
    const mb = this.buildGlobal(scene);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.staticBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(mb.data), gl.STATIC_DRAW);
    this.staticCount = mb.count;
    const T = scene.tile;
    for (let r0 = 0; r0 < scene.rows; r0 += CHUNK)
      for (let c0 = 0; c0 < scene.cols; c0 += CHUNK) {
        const c1 = Math.min(scene.cols, c0 + CHUNK), r1 = Math.min(scene.rows, r0 + CHUNK);
        const cm = this.buildChunk(scene, c0, r0, c1, r1);
        const buf = gl.createBuffer()!;
        gl.bindBuffer(gl.ARRAY_BUFFER, buf);
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(cm.data), gl.STATIC_DRAW);
        this.chunks.push({ buf, count: cm.count, x0: c0 * T, y0: r0 * T, x1: c1 * T, y1: r1 * T });
      }
    gl.enable(gl.DEPTH_TEST);
    gl.disable(gl.CULL_FACE);
  }

  // Things drawn whatever the camera sees: the city's edge wall and the land around the city.
  private buildGlobal(s: SceneStatic): MeshBuilder {
    const mb = new MeshBuilder();
    const T = s.tile, W = s.cols * T, H = s.rows * T;
    const wall: RGB = [0.55, 0.52, 0.48];
    mb.box(W / 2, -3, 0, W + 12, 6, 7, 0, wall);
    mb.box(W / 2, H + 3, 0, W + 12, 6, 7, 0, wall);
    mb.box(-3, H / 2, 0, 6, H, 7, 0, wall);
    mb.box(W + 3, H / 2, 0, 6, H, 7, 0, wall);
    const grass: RGB = [0.36, 0.5, 0.3];
    const ext = 1600;
    // a frame of land around the city (inside it, every tile draws its own ground, and rivers sit lower)
    const g = (x0: number, y0: number, x1: number, y1: number) =>
      mb.quad([x0, y0, -0.5], [x1, y0, -0.5], [x1, y1, -0.5], [x0, y1, -0.5], [0, 0, 1], grass, M_GROUND);
    g(-ext, -ext, W + ext, 0);
    g(-ext, H, W + ext, H + ext);
    g(-ext, 0, 0, H);
    g(W, 0, W + ext, H);
    return mb;
  }

  private buildChunk(s: SceneStatic, c0: number, r0: number, c1: number, r1: number): MeshBuilder {
    // Tall things first and the ground last, so the depth test skips hidden ground pixels.
    const mb = new MeshBuilder();
    const rb = new MeshBuilder();
    const T = s.tile;
    const K = (r: number, c: number) => (r < 0 || c < 0 || r >= s.rows || c >= s.cols ? -1 : s.kind[r][c]);
    const drive = (r: number, c: number) => K(r, c) === K_ROAD || K(r, c) === K_BRIDGE;
    const wet = (r: number, c: number) => K(r, c) === K_WATER || K(r, c) === K_BRIDGE;
    const asphalt: RGB = [0.27, 0.28, 0.31];
    const deck: RGB = [0.42, 0.41, 0.4];
    const walk: RGB = [0.74, 0.72, 0.66];
    const lane: RGB = [0.93, 0.82, 0.38];
    const stone: RGB = [0.5, 0.47, 0.42];
    const rail: RGB = [0.82, 0.8, 0.74];
    const water: RGB = [0.16, 0.38, 0.55];
    const parkCol: RGB = [0.33, 0.55, 0.3];
    for (let r = r0; r < r1; r++)
      for (let c = c0; c < c1; c++) {
        const x = c * T, y = r * T;
        const k = s.kind[r][c];
        if (k === K_WATER || k === K_BRIDGE) {
          rb.quad([x, y, WATER_Z], [x + T, y, WATER_Z], [x + T, y + T, WATER_Z], [x, y + T, WATER_Z], [0, 0, 1], water, M_WATER);
          // embankment walls where the water meets land
          const z0 = WATER_Z, z1 = 0;
          if (!wet(r - 1, c) && r > 0) mb.quad([x, y, z0], [x + T, y, z0], [x + T, y, z1], [x, y, z1], [0, 1, 0], stone, M_PLAIN);
          if (!wet(r + 1, c) && r < s.rows - 1) mb.quad([x, y + T, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x, y + T, z1], [0, -1, 0], stone, M_PLAIN);
          if (!wet(r, c - 1) && c > 0) mb.quad([x, y, z0], [x, y + T, z0], [x, y + T, z1], [x, y, z1], [1, 0, 0], stone, M_PLAIN);
          if (!wet(r, c + 1) && c < s.cols - 1) mb.quad([x + T, y, z0], [x + T, y + T, z0], [x + T, y + T, z1], [x + T, y, z1], [-1, 0, 0], stone, M_PLAIN);
        }
        if (k === K_BRIDGE) {
          // deck, slab, railings and a pier
          const along = drive(r, c - 1) || drive(r, c + 1) ? 0 : 1; // 0: crosses east-west, 1: north-south
          mb.box(x + T / 2, y + T / 2, -2.2, T, T, 2.2, 0, [0.55, 0.53, 0.5], M_PLAIN, deck, M_ROAD);
          mb.prism(x + T / 2, y + T / 2, WATER_Z - 1, 3.2, -WATER_Z - 1, 8, [0.5, 0.48, 0.45]);
          if (along === 0) {
            mb.box(x + T / 2, y + 1.2, 0, T, 2.4, 4, 0, rail);
            mb.box(x + T / 2, y + T - 1.2, 0, T, 2.4, 4, 0, rail);
            for (let k2 = 0; k2 < 2; k2++) rb.quad([x + 4 + k2 * 20, y + T / 2 - 1, 0.15], [x + 16 + k2 * 20, y + T / 2 - 1, 0.15], [x + 16 + k2 * 20, y + T / 2 + 1, 0.15], [x + 4 + k2 * 20, y + T / 2 + 1, 0.15], [0, 0, 1], lane, M_PLAIN);
          } else {
            mb.box(x + 1.2, y + T / 2, 0, 2.4, T, 4, 0, rail);
            mb.box(x + T - 1.2, y + T / 2, 0, 2.4, T, 4, 0, rail);
            for (let k2 = 0; k2 < 2; k2++) rb.quad([x + T / 2 - 1, y + 4 + k2 * 20, 0.15], [x + T / 2 + 1, y + 4 + k2 * 20, 0.15], [x + T / 2 + 1, y + 16 + k2 * 20, 0.15], [x + T / 2 - 1, y + 16 + k2 * 20, 0.15], [0, 0, 1], lane, M_PLAIN);
          }
          // lamp posts on the railings
          if ((r + c) % 2 === 0) {
            const lp = along === 0 ? [[x + T / 2, y + 1.2], [x + T / 2, y + T - 1.2]] : [[x + 1.2, y + T / 2], [x + T - 1.2, y + T / 2]];
            for (const [lx, ly] of lp) {
              mb.box(lx, ly, 4, 1.2, 1.2, 12, 0, [0.3, 0.3, 0.32]);
              mb.box(lx, ly, 16, 2.4, 2.4, 1.6, 0, [1, 0.92, 0.65], M_GLOW);
            }
          }
          continue;
        }
        if (k === K_WATER) continue;
        if (k === K_ROAD) {
          rb.quad([x, y, 0], [x + T, y, 0], [x + T, y + T, 0], [x, y + T, 0], [0, 0, 1], asphalt, M_ROAD);
          const L = drive(r, c - 1), R = drive(r, c + 1);
          const U = drive(r - 1, c), D = drive(r + 1, c);
          const z = 0.15;
          if ((L || R) && !(U || D)) {
            for (const o of [4, 24]) rb.quad([x + o, y + T / 2 - 1, z], [x + o + 12, y + T / 2 - 1, z], [x + o + 12, y + T / 2 + 1, z], [x + o, y + T / 2 + 1, z], [0, 0, 1], lane, M_PLAIN);
          } else if ((U || D) && !(L || R)) {
            for (const o of [4, 24]) rb.quad([x + T / 2 - 1, y + o, z], [x + T / 2 + 1, y + o, z], [x + T / 2 + 1, y + o + 12, z], [x + T / 2 - 1, y + o + 12, z], [0, 0, 1], lane, M_PLAIN);
          } else if (L || R || U || D) {
            // crossing: zebra stripes
            for (let k2 = 0; k2 < 4; k2++) {
              const o = 6 + k2 * 8;
              rb.quad([x + o, y + 3, z], [x + o + 4, y + 3, z], [x + o + 4, y + 7, z], [x + o, y + 7, z], [0, 0, 1], [0.85, 0.85, 0.85], M_PLAIN);
            }
          }
          // a low guard rail where the road ends at the water
          if (K(r - 1, c) === K_WATER) mb.box(x + T / 2, y + 1, 0, T, 2, 3, 0, [0.85, 0.3, 0.2]);
          if (K(r + 1, c) === K_WATER) mb.box(x + T / 2, y + T - 1, 0, T, 2, 3, 0, [0.85, 0.3, 0.2]);
          if (K(r, c - 1) === K_WATER) mb.box(x + 1, y + T / 2, 0, 2, T, 3, 0, [0.85, 0.3, 0.2]);
          if (K(r, c + 1) === K_WATER) mb.box(x + T - 1, y + T / 2, 0, 2, T, 3, 0, [0.85, 0.3, 0.2]);
          continue;
        }
        if (k === K_PARK) {
          mb.box(x + T / 2, y + T / 2, 0, T, T, 1, 0, parkCol, M_GROUND);
          const h = (r * 31 + c * 17) % 7;
          for (const [tx, ty] of [[10 + h, 12], [28, 26 - h], [14, 30]]) {
            if ((tx + ty + r + c) % 3 === 0) continue;
            mb.prism(x + tx, y + ty, 1, 1.2, 8, 5, [0.4, 0.28, 0.18]);
            mb.box(x + tx, y + ty, 8, 9, 9, 8, (r + c + tx) * 0.3, [0.18 + 0.03 * (h % 3), 0.46 + 0.02 * h, 0.22]);
          }
          continue;
        }
        // sidewalk slab and building
        mb.box(x + T / 2, y + T / 2, 0, T, T, 1.2, 0, walk);
        const h = s.heights[r][c];
        const col = hexRgb(s.colors[r][c]);
        const roof: RGB = [col[0] * 0.75, col[1] * 0.75, col[2] * 0.75];
        mb.box(x + T / 2, y + T / 2, 1.2, T - 8, T - 8, h, 0, col, M_WALL, roof, M_PLAIN);
        // roof details
        if (h > 50) mb.box(x + T / 2 + 4, y + T / 2 - 3, 1.2 + h, 10, 8, 5, 0, [0.6, 0.6, 0.62]);
        else mb.box(x + T / 2, y + T / 2, 1.2 + h, T - 6, T - 6, 1.5, 0, [col[0] * 0.6, col[1] * 0.6, col[2] * 0.6]);
        // a tree on some sidewalk corners
        if ((r * 7 + c * 13) % 5 === 0) {
          mb.prism(x + 3, y + 3, 1.2, 1, 7, 5, [0.4, 0.28, 0.18]);
          mb.box(x + 3, y + 3, 7, 6, 6, 6, 0.5, [0.2, 0.5, 0.25]);
        }
      }
    for (const v of rb.data) mb.data.push(v);
    return mb;
  }

  private buildDynamic(d: SceneDynamic): MeshBuilder {
    const mb = new MeshBuilder();
    const t = d.time;
    // pickup: a floating, turning parcel above a glowing pad
    if (d.pickup) {
      const { x, y } = d.pickup;
      const pulse = 0.5 + 0.5 * Math.sin(t * 5);
      mb.ring(x, y, 0.3, 11, 15, 24, [1, 0.6 + 0.2 * pulse, 0.15]);
      const bob = 8 + 3 * Math.sin(t * 3);
      mb.box(x, y, bob, 12, 12, 12, t * 1.5, [0.78, 0.48, 0.12], M_PLAIN, [0.85, 0.55, 0.16]);
      mb.box(x, y, bob + 12, 13, 3, 0.6, t * 1.5, [1, 0.95, 0.75]);
      mb.prism(x, y, 0.3, 1.2, 60, 6, [1, 0.75, 0.25], M_GLOW);
    }
    // target: a green beacon with rings
    if (d.target) {
      const { x, y } = d.target;
      const pulse = 0.5 + 0.5 * Math.sin(t * 5);
      mb.ring(x, y, 0.3, 12, 15, 28, [0.2, 0.9, 0.45]);
      mb.ring(x, y, 0.35, 5, 7, 20, [0.2, 0.9, 0.45]);
      mb.prism(x, y, 0.3, 2.2, 70, 8, [0.3 + 0.3 * pulse, 1, 0.55], M_GLOW);
      const rz = 10 + ((t * 20) % 40);
      mb.ring(x, y, rz, 7, 9, 20, [0.4, 1, 0.6]);
    }
    // police cars
    const blink = Math.floor(t * 6.5) % 2 === 0;
    for (const p of d.police) {
      const a = p.angle;
      const ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [p.x + fx * ca - fy * sa, p.y + fx * sa + fy * ca];
      this.wheels(mb, p.x, p.y, a);
      mb.box(p.x, p.y, 2, 22, 12, 5, a, [0.11, 0.16, 0.36]);
      mb.box(p.x, p.y, 2.2, 8, 12.2, 4.6, a, [0.95, 0.95, 0.95]);
      mb.box(p.x - 1 * ca, p.y - 1 * sa, 7, 11, 10, 4, a, [0.2, 0.3, 0.42], M_GLASS, [0.11, 0.16, 0.36], M_PLAIN);
      const [lx, ly] = at(-1, -2.5), [rx, ry] = at(-1, 2.5);
      mb.box(lx, ly, 11, 3, 4, 2, a, blink ? [1, 0.15, 0.15] : [0.4, 0.05, 0.05], blink ? M_GLOW : M_PLAIN);
      mb.box(rx, ry, 11, 3, 4, 2, a, blink ? [0.15, 0.3, 0.4] : [0.2, 0.4, 1], blink ? M_PLAIN : M_GLOW);
    }
    // other cars (parked, driving, or the player's car while on foot)
    for (const o of d.cars || []) {
      const a = o.angle, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [o.x + fx * ca - fy * sa, o.y + fx * sa + fy * ca];
      const col = hexRgb(o.color);
      this.wheels(mb, o.x, o.y, a);
      mb.box(o.x, o.y, 2, 22, 12, 5, a, col);
      const [kx, ky] = at(-1.5, 0);
      mb.box(kx, ky, 7, 11, 10, 4, a, [0.3, 0.45, 0.6], M_GLASS, [col[0] * 0.85, col[1] * 0.85, col[2] * 0.85], M_PLAIN);
      for (const side of [-3.5, 3.5]) {
        const [hx, hy] = at(11, side);
        mb.box(hx, hy, 4, 0.8, 3, 1.6, a, [0.95, 0.92, 0.75]);
        const [tx, ty] = at(-11, side);
        mb.box(tx, ty, 4, 0.8, 3, 1.4, a, [0.6, 0.08, 0.08]);
      }
    }
    // people walking around the city
    for (const p of d.people || []) {
      const a = p.angle, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [p.x + fx * ca - fy * sa, p.y + fx * sa + fy * ca];
      const swing = Math.sin(p.phase) * 1.8;
      const shirt = hexRgb(p.color);
      for (const [side, sw] of [[-1.1, swing], [1.1, -swing]]) {
        const [lx, ly] = at(sw, side);
        mb.box(lx, ly, 0, 1.6, 1.4, 4.6, a, [0.22, 0.2, 0.24]);
      }
      mb.box(p.x, p.y, 4.6, 2.4, 4.4, 4.6, a, shirt);
      for (const [side, sw] of [[-2.7, -swing], [2.7, swing]]) {
        const [ax, ay] = at(sw * 0.6, side);
        mb.box(ax, ay, 5, 1.2, 1.1, 3.8, a, shirt);
      }
      mb.box(p.x, p.y, 9.2, 2.5, 2.5, 2.5, a, [0.86, 0.68, 0.54]);
    }
    // weapons stores: a red awning and a glowing sign on the building's front
    for (const st of d.stores || []) {
      const a = st.face, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [st.x + fx * ca - fy * sa, st.y + fx * sa + fy * ca];
      const [wx, wy] = at(-0.5, 0);
      mb.box(wx, wy, 1.2, 1.2, 24, 13, a, [0.12, 0.1, 0.1]);
      const [awx, awy] = at(1.5, 0);
      mb.box(awx, awy, 13, 5, 28, 1.4, a, [0.75, 0.1, 0.1], M_PLAIN, [0.85, 0.15, 0.12]);
      const [sx, sy] = at(0.2, 0);
      mb.box(sx, sy, 15.5, 1.4, 24, 7, a, st.open ? [1, 0.2, 0.15] : [0.4, 0.1, 0.1], st.open ? M_GLOW : M_PLAIN);
      const [px, py] = at(0.6, 0);
      mb.box(px, py, 16.2, 1.4, 22, 5.6, a, [0.1, 0.1, 0.12]);
      // a pistol shape on the sign: barrel, slide and grip
      const gun: RGB = st.open ? [1, 0.85, 0.25] : [0.45, 0.4, 0.2];
      const gm = st.open ? M_GLOW : M_PLAIN;
      const [bx1, by1] = at(1.4, 1);
      mb.box(bx1, by1, 19.2, 0.6, 10, 1.8, a, gun, gm);
      const [gx1, gy1] = at(1.4, -2.6);
      mb.box(gx1, gy1, 16.6, 0.6, 2.2, 2.8, a, gun, gm);
      if (st.open) mb.ring(st.x + ca * 8, st.y + sa * 8, 0.35, 7, 9, 18, [1, 0.25, 0.2]);
    }
    // the police station: a blue sign and lights in front of its building
    if (d.station) {
      const st = d.station;
      const a = st.face, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [st.x + fx * ca - fy * sa, st.y + fx * sa + fy * ca];
      const [wx, wy] = at(-0.5, 0);
      mb.box(wx, wy, 1.2, 1.2, 14, 12, a, [0.15, 0.2, 0.3]);
      const [sx, sy] = at(0.4, 0);
      mb.box(sx, sy, 15, 1.6, 30, 6, a, [0.2, 0.4, 1], M_GLOW);
      const blink = Math.floor(t * 3) % 2 === 0;
      for (const side of [-12, 12]) {
        const [lx, ly] = at(1.5, side);
        mb.box(lx, ly, 1.2, 1.2, 1.2, 12, a, [0.3, 0.3, 0.32]);
        mb.box(lx, ly, 13.2, 2.6, 2.6, 2.6, a, (side < 0) === blink ? [0.3, 0.5, 1] : [1, 0.25, 0.25], M_GLOW);
      }
    }
    // police helicopters: body, tail, skids and a turning rotor, with a searchlight on the ground
    for (const h of d.helicopters || []) {
      const a = h.angle, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [h.x + fx * ca - fy * sa, h.y + fx * sa + fy * ca];
      const z = h.z;
      mb.box(h.x, h.y, z, 16, 9, 8, a, [0.11, 0.16, 0.36], M_PLAIN, [0.9, 0.9, 0.92]);
      const [gx, gy] = at(5, 0);
      mb.box(gx, gy, z + 2, 6, 8, 5, a, [0.3, 0.45, 0.6], M_GLASS);
      const [tx, ty] = at(-14, 0);
      mb.box(tx, ty, z + 4, 14, 2, 2.5, a, [0.11, 0.16, 0.36]);
      const [fx2, fy2] = at(-20, 0);
      mb.box(fx2, fy2, z + 4, 3, 1, 6, a, [0.9, 0.9, 0.92]);
      for (const side of [-4.5, 4.5]) {
        const [kx, ky] = at(0, side);
        mb.box(kx, ky, z - 3, 16, 1, 1, a, [0.15, 0.15, 0.16]);
      }
      mb.box(h.x, h.y, z + 8, 1.5, 1.5, 2, a, [0.2, 0.2, 0.2]);
      for (let k = 0; k < 2; k++) mb.box(h.x, h.y, z + 10, 38, 1.6, 0.4, h.rotor + (k * Math.PI) / 2, [0.12, 0.12, 0.13]);
      const blink = Math.floor(t * 5) % 2 === 0;
      const [bx, by] = at(-8, 0);
      mb.box(bx, by, z + 8, 1.6, 1.6, 1.6, a, blink ? [1, 0.2, 0.2] : [0.3, 0.4, 1], M_GLOW);
      mb.ring(h.x, h.y, 0.4, 0, 13, 20, [0.95, 0.92, 0.6]);
    }
    // the player on foot: legs, body, arms and head
    const w = d.walker;
    if (w && w.visible) {
      const a = w.angle, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [w.x + fx * ca - fy * sa, w.y + fx * sa + fy * ca];
      const swing = w.moving ? Math.sin(w.phase) * 2.2 : 0;
      const legs: RGB = [0.18, 0.22, 0.36];
      for (const [side, sw] of [[-1.3, swing], [1.3, -swing]]) {
        const [lx, ly] = at(sw, side);
        mb.box(lx, ly, 0, 1.8, 1.6, 5, a, legs);
      }
      const [bx, by] = at(0, 0);
      mb.box(bx, by, 5, 2.8, 5, 5, a, [0.98, 0.78, 0.16]);
      if (w.carrying) {
        const [px, py] = at(3, 0);
        mb.box(px, py, 6, 4, 5, 4, a, [0.78, 0.48, 0.12], M_PLAIN, [0.85, 0.55, 0.16]);
      } else {
        for (const [side, sw] of [[-3, -swing], [3, swing]]) {
          const [ax, ay] = at(sw * 0.7, side);
          mb.box(ax, ay, 5.5, 1.4, 1.2, 4.2, a, [0.98, 0.78, 0.16]);
        }
      }
      const [hx, hy] = at(0.2, 0);
      mb.box(hx, hy, 10, 2.8, 2.8, 2.8, a, [0.9, 0.72, 0.58]);
    }
    // player car
    const c = d.car;
    if (c.visible) {
      const a = c.angle, ca = Math.cos(a), sa = Math.sin(a);
      const at = (fx: number, fy: number) => [c.x + fx * ca - fy * sa, c.y + fx * sa + fy * ca];
      const body = c.color ? hexRgb(c.color) : ([0.86, 0.22, 0.14] as RGB);
      this.wheels(mb, c.x, c.y, a);
      mb.box(c.x, c.y, 2, 22, 12, 5, a, body);
      const [kx, ky] = at(-1.5, 0);
      // in first person the camera sits in the cabin: draw only the hood and body below it
      if (!c.firstPerson) mb.box(kx, ky, 7, 11, 10, 4, a, [0.35, 0.55, 0.75], M_GLASS, [body[0] * 0.9, body[1] * 0.9, body[2] * 0.9], M_PLAIN);
      for (const side of [-3.5, 3.5]) {
        const [hx, hy] = at(11, side);
        mb.box(hx, hy, 4, 0.8, 3, 1.6, a, [1, 0.95, 0.6], M_GLOW);
        const [tx, ty] = at(-11, side);
        mb.box(tx, ty, 4, 0.8, 3, 1.4, a, [0.9, 0.1, 0.1], M_GLOW);
      }
      if (c.carrying && !c.firstPerson) {
        const [px, py] = at(-7, 0);
        mb.box(px, py, 7, 6, 7, 5, a, [0.78, 0.48, 0.12], M_PLAIN, [0.85, 0.55, 0.16]);
      }
    }
    return mb;
  }

  private wheels(mb: MeshBuilder, x: number, y: number, a: number) {
    const ca = Math.cos(a), sa = Math.sin(a);
    for (const [fx, fy] of [[7, 6], [7, -6], [-7, 6], [-7, -6]]) {
      mb.box(x + fx * ca - fy * sa, y + fx * sa + fy * ca, 0, 5, 2, 4, a, [0.08, 0.08, 0.09]);
    }
  }

  render(d: SceneDynamic) {
    const gl = this.gl;
    const w = gl.drawingBufferWidth, h = gl.drawingBufferHeight;
    gl.viewport(0, 0, w, h);
    gl.clearColor(this.sky[0], this.sky[1], this.sky[2], 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(this.prog);
    const proj = perspective((58 * Math.PI) / 180, w / h, 2, 4000);
    const view = lookAt(d.camera, d.look, [0, 0, 1]);
    gl.uniformMatrix4fv(this.loc.vp, false, mul(proj, view));
    const L = [0.45, -0.35, 0.82];
    const ll = Math.hypot(L[0], L[1], L[2]);
    gl.uniform3f(this.loc.light, L[0] / ll, L[1] / ll, L[2] / ll);
    gl.uniform3f(this.loc.eye, d.camera.x, d.camera.y, d.camera.z);
    gl.uniform3f(this.loc.sky, this.sky[0], this.sky[1], this.sky[2]);
    gl.uniform1f(this.loc.time, d.time % 1000);
    const dyn = this.buildDynamic(d);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.dynBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(dyn.data), gl.DYNAMIC_DRAW);
    this.drawBuffer(this.dynBuf, dyn.count);
    const ex = d.camera.x, ey = d.camera.y;
    let fx = d.look.x - ex, fy = d.look.y - ey;
    const fl = Math.hypot(fx, fy) || 1;
    fx /= fl; fy /= fl;
    for (const ch of this.chunks) {
      const dx = Math.max(ch.x0 - ex, 0, ex - ch.x1), dy = Math.max(ch.y0 - ey, 0, ey - ch.y1);
      if (Math.hypot(dx, dy) >= VIEW_DIST) continue;
      // skip chunks entirely behind the camera
      let ahead = false;
      for (const [cx, cy] of [[ch.x0, ch.y0], [ch.x1, ch.y0], [ch.x0, ch.y1], [ch.x1, ch.y1]])
        if ((cx - ex) * fx + (cy - ey) * fy > -60) { ahead = true; break; }
      if (ahead) this.drawBuffer(ch.buf, ch.count);
    }
    this.drawBuffer(this.staticBuf, this.staticCount);
  }

  private drawBuffer(buf: WebGLBuffer, count: number) {
    if (!count) return;
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    const stride = FLOATS * 4;
    const set = (loc: number, size: number, off: number) => {
      if (loc < 0) return;
      gl.enableVertexAttribArray(loc);
      gl.vertexAttribPointer(loc, size, gl.FLOAT, false, stride, off * 4);
    };
    set(this.loc.pos, 3, 0);
    set(this.loc.nor, 3, 3);
    set(this.loc.col, 3, 6);
    set(this.loc.mat, 1, 9);
    gl.drawArrays(gl.TRIANGLES, 0, count);
  }
}
