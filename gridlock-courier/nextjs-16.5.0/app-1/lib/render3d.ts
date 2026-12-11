// WebGL renderer for Gridlock Courier. All geometry, colours and textures are generated here.
// Scene coordinates: x and y are the map's units (x right, y down the map), z is height above the street.
import {
  MeshBuilder, hexRgb, type RGB, type M4, FLOATS, M_PLAIN, M_WALL, M_ROAD, M_GLOW, M_GROUND, M_WATER, M_BRICK, M_SHOP, M_PAVE, M_SIGN, M_ROOF,
  mMul, mTrans, mPose, mRotZ, mRotY, mRotX, mJoint,
} from "./mesh";
import { buildCity, sign, WATER_Z, SHOP_Z, SHOP_H, STOREY } from "./city";
import {
  officeTexture, brickTexture, shopTexture, asphaltTexture, pavingTexture, grassTexture, roofTexture, waterTexture, skyTexture, signTexture, shadowMap,
  SKY_EL0, SKY_EL1, SIGN_POLICE, type TexSource,
} from "./textures";
import { buildCar, buildWheel, buildSteeringWheel, buildLens, buildParcel, buildPerson, buildHelicopter, PERSON, type CarKind, type CarModel, type HeliModel } from "./models";

export type Vec3 = { x: number; y: number; z: number };

export type SceneStatic = {
  cols: number;
  rows: number;
  tile: number;
  kind: number[][]; // 0 block, 1 road, 2 bridge, 3 water, 4 park
  colors: string[][];
  heights: number[][];
};

export type SceneCar = { x: number; y: number; angle: number; color: string; kind: CarKind; spin: number; steer?: number };

export type SceneDynamic = {
  camera: Vec3;
  look: Vec3;
  time: number;
  near?: number;
  /** The car the player sits in (absent on foot). */
  car: (SceneCar & { visible: boolean; carrying: boolean; firstPerson: boolean }) | null;
  walker?: { x: number; y: number; z: number; angle: number; phase: number; stride: number; visible: boolean; carrying: boolean } | null;
  cars: SceneCar[];
  police: { x: number; y: number; angle: number; spin: number; flashing: boolean; disabled?: boolean }[];
  pickup: { x: number; y: number } | null;
  target: { x: number; y: number } | null;
  people: { x: number; y: number; angle: number; phase: number; color: string; id: number }[];
  officers?: { x: number; y: number; angle: number; phase: number }[];
  helicopters: { x: number; y: number; z: number; angle: number; rotor: number }[];
  stores?: { x: number; y: number; face: number; open: boolean }[];
  station?: { x: number; y: number; face: number } | null;
  /** A shot just fired: a short bright streak from the muzzle. */
  tracer?: { x1: number; y1: number; x2: number; y2: number; hit: boolean } | null;
};

/** What the last frame drew. */
export type DrawStats = {
  people: { count: number; minParts: number };
  cars: { count: number; minWheels: number; minHeadlights: number; minTaillights: number };
  police: { count: number; lightbars: number };
  helicopters: { count: number; rotors: number };
  lights: number;
  shadows: boolean;
  textures: number;
  sky: boolean;
  triangles: number;
};

const CHUNK = 10; // tiles per side of a static geometry chunk
const VIEW_DIST = 1250; // chunks further than this from the camera are not drawn (fully fogged)
const DETAIL_DIST = 500; // lamps, signs and other small things are not drawn further away than this
const SHADOW_DIST = 330; // models further than this from the camera cast no shadow (too small to see)
const FAR_CAR = 330; // further than this, a car is drawn as one mesh
const FAR_PERSON = 700; // further than this, a person is smaller than a pixel or two and is not drawn
const SUN = [0.45, -0.35, 0.82];
const HORIZON: RGB = [0.76, 0.85, 0.94];

const SKIN: RGB[] = [[0.93, 0.76, 0.62], [0.8, 0.6, 0.45], [0.55, 0.38, 0.27], [0.98, 0.84, 0.72], [0.4, 0.27, 0.2], [0.87, 0.68, 0.5]];
const HAIR: RGB[] = [[0.1, 0.08, 0.07], [0.32, 0.2, 0.1], [0.75, 0.6, 0.3], [0.2, 0.2, 0.22], [0.5, 0.25, 0.12], [0.62, 0.62, 0.62]];
const TROUSERS: RGB[] = [[0.16, 0.2, 0.34], [0.2, 0.2, 0.22], [0.42, 0.36, 0.26], [0.25, 0.32, 0.45], [0.33, 0.33, 0.36]];
const SHOES: RGB[] = [[0.1, 0.1, 0.11], [0.3, 0.2, 0.12], [0.85, 0.85, 0.85]];
const WHITE: RGB = [1, 1, 1];

// The city is drawn by a few small programs, one per kind of surface, so that every pixel only pays for the
// shading it needs (this matters a great deal where there is no graphics card). The city's surfaces are flat,
// so the light on them and the haze in front of them are worked out at the corners, not at every pixel.
const VS_HEAD = `
attribute vec3 aPos;
attribute vec3 aNor;
attribute vec3 aCol;
attribute float aMat;
uniform mat4 uVP;
uniform vec3 uLight;
uniform vec3 uEye;
varying float vFog;
vec3 lightOn(vec3 n) {
  return vec3(0.30, 0.32, 0.38) * (0.9 + 0.3 * n.z) + vec3(1.0, 0.95, 0.85) * (max(dot(n, uLight), 0.0) * 0.75);
}
float haze(vec3 p) { return clamp((distance(uEye, p) - 450.0) / 750.0, 0.0, 1.0); }
`;
const FS_HEAD = `
precision mediump float;
uniform vec3 uSky;
varying float vFog;
`;
type ProgSrc = { vs: string; fs: string };
const WORLD_SRC: Record<string, ProgSrc> = {
  // plain and glowing surfaces
  solid: {
    vs: `varying vec3 vC;
void main() {
  float glow = step(2.5, aMat) * step(aMat, 3.5);
  vC = aCol * mix(lightOn(normalize(aNor)), vec3(1.0), glow);
  vFog = haze(aPos);
  gl_Position = uVP * vec4(aPos, 1.0);
}`,
    fs: `varying vec3 vC;
void main() { gl_FragColor = vec4(mix(vC, uSky, vFog), 1.0); }`,
  },
  // walls and roofs: a texture laid along the wall (or flat on a roof); its alpha says where the building's own colour shows
  wall: {
    vs: `uniform vec4 uUV;
varying vec2 vUV;
varying vec3 vCol;
varying vec3 vLit;
void main() {
  float along = abs(aNor.x) > 0.5 ? aPos.y : aPos.x;
  vUV = aNor.z > 0.5 ? aPos.xy * 0.0625 : vec2((along - 4.0) * uUV.x, (aPos.z - uUV.y) * uUV.z);
  vCol = aCol;
  vLit = lightOn(aNor);
  vFog = haze(aPos);
  gl_Position = uVP * vec4(aPos, 1.0);
}`,
    fs: `uniform sampler2D uTex;
varying vec2 vUV;
varying vec3 vCol;
varying vec3 vLit;
void main() {
  vec4 t = texture2D(uTex, vUV);
  gl_FragColor = vec4(mix(t.rgb * mix(vec3(1.0), vCol, t.a) * vLit, uSky, vFog), 1.0);
}`,
  },
  // the ground: a grain texture, and the sun's shadows from the shadow map
  ground: {
    vs: `uniform vec4 uUV;
uniform vec4 uMap;
varying vec2 vUV;
varying vec2 vLM;
varying vec3 vC;
void main() {
  vUV = aPos.xy * uUV.x;
  vLM = (aPos.xy + uMap.xy) * uMap.zw;
  vC = aCol * lightOn(aNor) * 1.18;
  vFog = haze(aPos);
  gl_Position = uVP * vec4(aPos, 1.0);
}`,
    fs: `uniform sampler2D uTex;
uniform sampler2D uShadow;
varying vec2 vUV;
varying vec2 vLM;
varying vec3 vC;
void main() {
  vec3 c = vC * texture2D(uTex, vUV).g * mix(vec3(0.45, 0.49, 0.60), vec3(1.0), texture2D(uShadow, vLM).g);
  gl_FragColor = vec4(mix(c, uSky, vFog), 1.0);
}`,
  },
  // water: two layers of ripples sliding over each other, the sky's reflection and the sun's glitter
  water: {
    vs: `uniform float uTime;
varying vec2 vA;
varying vec2 vB;
varying vec3 vDeep;
varying vec3 vRef;
void main() {
  vA = aPos.xy * 0.021 + uTime * vec2(0.021, 0.008);
  vB = aPos.yx * 0.034 + uTime * vec2(-0.017, 0.024);
  vec3 v = normalize(uEye - aPos);
  float fres = 1.0 - v.z;
  fres = 0.12 + 0.75 * fres * fres * fres;
  vDeep = aCol * lightOn(vec3(0.0, 0.0, 1.0));
  vRef = mix(vDeep, vec3(0.58, 0.72, 0.88), fres);
  vFog = haze(aPos);
  gl_Position = uVP * vec4(aPos, 1.0);
}`,
    fs: `uniform sampler2D uTex;
varying vec2 vA;
varying vec2 vB;
varying vec3 vDeep;
varying vec3 vRef;
void main() {
  vec4 a = texture2D(uTex, vA);
  vec4 b = texture2D(uTex, vB);
  float w = a.r + b.g;
  vec3 c = mix(vDeep, vRef, clamp(w * 1.1 - 0.66, 0.0, 1.0)) + vec3(1.0, 0.97, 0.9) * (a.b * b.b * 0.6 + max(w - 1.45, 0.0) * 0.6);
  gl_FragColor = vec4(mix(c, uSky, vFog), 1.0);
}`,
  },
  // signs: a rectangle from the sheet of signs
  sign: {
    vs: `varying vec2 vUV;
varying vec3 vLit;
void main() {
  vUV = aCol.xy;
  vLit = lightOn(aNor) * 1.1;
  vFog = haze(aPos);
  gl_Position = uVP * vec4(aPos, 1.0);
}`,
    fs: `uniform sampler2D uTex;
varying vec2 vUV;
varying vec3 vLit;
void main() { gl_FragColor = vec4(mix(texture2D(uTex, vUV).rgb * vLit, uSky, vFog), 1.0); }`,
  },
};
// What is drawn with which program and texture, in drawing order: tall things first, the ground and the water
// (mostly hidden behind them) last.
const BUCKETS: { prog: string; tex: string; uv: number[]; mats: number[] }[] = [
  { prog: "solid", tex: "", uv: [0, 0, 0, 0], mats: [M_PLAIN, M_GLOW] },
  { prog: "wall", tex: "office", uv: [1 / 32, SHOP_Z + SHOP_H, 1 / (4 * STOREY), 0], mats: [M_WALL] },
  { prog: "wall", tex: "brick", uv: [1 / 32, SHOP_Z + SHOP_H, 1 / (4 * STOREY), 0], mats: [M_BRICK] },
  { prog: "wall", tex: "shop", uv: [1 / 32, SHOP_Z, 1 / SHOP_H, 0], mats: [M_SHOP] },
  { prog: "wall", tex: "roof", uv: [1 / 16, 0, 1 / 16, 0], mats: [M_ROOF] },
  { prog: "sign", tex: "signs", uv: [0, 0, 0, 0], mats: [M_SIGN] },
  { prog: "ground", tex: "paving", uv: [1 / 8, 0, 0, 0], mats: [M_PAVE] },
  { prog: "ground", tex: "asphalt", uv: [1 / 32, 0, 0, 0], mats: [M_ROAD] },
  { prog: "ground", tex: "grass", uv: [1 / 24, 0, 0, 0], mats: [M_GROUND] },
  { prog: "water", tex: "water", uv: [0, 0, 0, 0], mats: [M_WATER] },
];
const BUCKET_OF: number[] = [];
BUCKETS.forEach((b, i) => b.mats.forEach((m) => (BUCKET_OF[m] = i)));
const SHADOW_MARGIN = 100; // the shadow map reaches this far beyond the city's edge

// Models (cars, people, helicopters): every part is placed by its own matrix and coloured by up to two tints.
const MODEL_VS = `
attribute vec3 aPos;
attribute vec3 aNor;
attribute vec3 aCol;
attribute float aMat;
uniform mat4 uVP;
uniform mat4 uModel;
varying vec3 vPos;
varying vec3 vNor;
varying vec3 vCol;
varying float vMat;
void main() {
  vec4 w = uModel * vec4(aPos, 1.0);
  vPos = w.xyz; vNor = (uModel * vec4(aNor, 0.0)).xyz; vCol = aCol; vMat = aMat;
  gl_Position = uVP * w;
}`;

const MODEL_FS = `
precision mediump float;
varying vec3 vPos;
varying vec3 vNor;
varying vec3 vCol;
varying float vMat;
uniform vec3 uLight;
uniform vec3 uEye;
uniform vec3 uSky;
uniform vec3 uTint;
uniform vec3 uTint2;
uniform float uSun;
void main() {
  float m = vMat;
  // materials: 0 plain, 3 glow, 5 glass, 7 paint (tinted, glossy), 8 tinted, 9 second tint, 10 tinted glow
  float tint1 = step(6.5, m) * step(m, 8.5) + step(9.5, m);
  float tint2 = step(8.5, m) * step(m, 9.5);
  float glow = step(2.5, m) * step(m, 3.5) + step(9.5, m);
  float gloss = step(4.5, m) * step(m, 7.5);
  float glass = step(4.5, m) * step(m, 5.5);
  vec3 col = vCol * mix(vec3(1.0), uTint, tint1) * mix(vec3(1.0), uTint2, tint2);
  vec3 n = normalize(vNor);
  vec3 v = normalize(uEye - vPos);
  float diff = max(dot(n, uLight), 0.0);
  float hemi = 0.5 + 0.5 * n.z;
  vec3 lit = col * (vec3(0.30, 0.32, 0.38) * (0.6 + 0.6 * hemi) + vec3(1.0, 0.95, 0.85) * diff * 0.75 * uSun);
  // clear coat and glass pick up the sky at shallow angles, and the sun's highlight
  float fres = 1.0 - max(dot(n, v), 0.0);
  fres = fres * fres * fres;
  lit = mix(lit, mix(uSky, vec3(0.62, 0.76, 0.9), glass), gloss * (mix(0.08, 0.12, glass) + mix(0.3, 0.55, glass) * fres));
  float sp = max(dot(reflect(-uLight, n), v), 0.0);
  sp *= sp; sp *= sp; sp *= sp; sp *= sp; sp *= sp;
  lit += gloss * mix(0.5, 0.75, glass) * sp * uSun;
  col = mix(lit, col, glow);
  float f = clamp((distance(uEye, vPos) - 450.0) / 750.0, 0.0, 1.0);
  gl_FragColor = vec4(mix(col, uSky, f), 1.0);
}`;

// Shadows: the same parts, flattened onto the street, darkening what is under them.
const SHADOW_FS = `
precision mediump float;
varying vec3 vPos;
uniform vec3 uEye;
uniform float uSun;
void main() {
  float f = clamp((distance(uEye, vPos) - 450.0) / 750.0, 0.0, 1.0);
  gl_FragColor = vec4(0.02, 0.03, 0.07, 0.5 * uSun * (1.0 - f));
}`;

// The sky: a dome around the camera with the sky's panorama on it, drawn behind everything.
const SKY_VS = `
attribute vec3 aPos;
attribute vec3 aCol;
uniform mat4 uVP;
uniform vec3 uEye;
varying vec2 vUV;
void main() {
  vUV = aCol.xy;
  vec4 p = uVP * vec4(uEye + aPos * 900.0, 1.0);
  gl_Position = vec4(p.xy, p.w * 0.99999, p.w);
}`;

const SKY_FS = `
precision mediump float;
uniform sampler2D uTex;
varying vec2 vUV;
void main() { gl_FragColor = vec4(texture2D(uTex, vUV).rgb, 1.0); }`;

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

function camBasis(e: Vec3, t: Vec3) {
  let zx = e.x - t.x, zy = e.y - t.y, zz = e.z - t.z;
  let l = Math.hypot(zx, zy, zz) || 1;
  zx /= l; zy /= l; zz /= l;
  // x = up x z, with up = (0, 0, 1)
  let xx = -zy, xy = zx;
  l = Math.hypot(xx, xy) || 1;
  xx /= l; xy /= l;
  const yx = zy * 0 - zz * xy, yy = zz * xx - zx * 0, yz = zx * xy - zy * xx;
  return { r: [xx, xy, 0], u: [yx, yy, yz], f: [-zx, -zy, -zz] };
}

type UL = WebGLUniformLocation | null;
type WorldLoc = { vp: UL; light: UL; eye: UL; sky: UL; time: UL; uv: UL; map: UL; tex: UL; shadow: UL };
type Gpu = { buf: WebGLBuffer; count: number };
type Draw = { mesh: Gpu; m: M4; tint: RGB; tint2: RGB; shadow: boolean; ground?: number; sun?: number };
type CarGpu = { lower: Gpu; upper: Gpu; interior: Gpu; far: Gpu; model: CarModel };

export class Renderer3D {
  private gl: WebGLRenderingContext;
  private world: Record<string, { prog: WebGLProgram; loc: WorldLoc }> = {};
  private tex: Record<string, WebGLTexture> = {};
  private skyProg: WebGLProgram;
  private skyDome: Gpu;
  private skyLoc: { vp: UL; eye: UL; tex: UL };
  /** The shadow map as numbers, for asking whether a car or a person stands in the sun. */
  private sunMap: { w: number; h: number; data: Uint8Array; sx: number; sy: number } | null = null;
  private mapRect = [0, 0, 1, 1];
  private staticParts: Gpu[] = [];
  private chunks: { parts: Gpu[]; detail: Gpu[]; x0: number; y0: number; x1: number; y1: number; zTop: number }[] = [];
  private dynBuf: WebGLBuffer;
  private dynSignBuf: WebGLBuffer;
  private modelProg: WebGLProgram;
  private mloc: { vp: UL; model: UL; light: UL; eye: UL; sky: UL; tint: UL; tint2: UL; sun: UL };
  private shadowProg: WebGLProgram;
  private sloc: { vp: UL; model: UL; eye: UL; sun: UL };
  private sky: RGB = HORIZON;
  private hasStencil = false;
  private carGpu: Record<CarKind, CarGpu>;
  private wheel: Gpu;
  private steering: Gpu;
  private lens: Gpu;
  private parcel: Gpu;
  private person: { torso: Gpu; head: Gpu; upperArm: Gpu; forearm: Gpu; thigh: Gpu; shin: Gpu; parts: number };
  private heli: { body: Gpu; rotor: Gpu; tailRotor: Gpu; model: HeliModel };
  stats: DrawStats = {
    people: { count: 0, minParts: 0 }, cars: { count: 0, minWheels: 0, minHeadlights: 0, minTaillights: 0 }, police: { count: 0, lightbars: 0 },
    helicopters: { count: 0, rotors: 0 }, lights: 2, shadows: false, textures: 0, sky: true, triangles: 0,
  };

  static create(canvas: HTMLCanvasElement, scene: SceneStatic): Renderer3D | null {
    const opts: WebGLContextAttributes = { antialias: false, preserveDrawingBuffer: true, alpha: false, stencil: true };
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
    const link = (vs: string, fs: string) => {
      const p = gl.createProgram()!;
      gl.attachShader(p, sh(gl.VERTEX_SHADER, vs));
      gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs));
      // the same attribute slots in every program, so one buffer layout serves them all
      ["aPos", "aNor", "aCol", "aMat"].forEach((n, i) => gl.bindAttribLocation(p, i, n));
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) || "link");
      return p;
    };
    for (const name of Object.keys(WORLD_SRC)) {
      const p = link(VS_HEAD + WORLD_SRC[name].vs, FS_HEAD + WORLD_SRC[name].fs);
      const U = (n: string) => gl.getUniformLocation(p, n);
      this.world[name] = { prog: p, loc: { vp: U("uVP"), light: U("uLight"), eye: U("uEye"), sky: U("uSky"), time: U("uTime"), uv: U("uUV"), map: U("uMap"), tex: U("uTex"), shadow: U("uShadow") } };
    }
    const mp = link(MODEL_VS, MODEL_FS);
    this.modelProg = mp;
    const MU = (n: string) => gl.getUniformLocation(mp, n);
    this.mloc = { vp: MU("uVP"), model: MU("uModel"), light: MU("uLight"), eye: MU("uEye"), sky: MU("uSky"), tint: MU("uTint"), tint2: MU("uTint2"), sun: MU("uSun") };
    const shp = link(MODEL_VS, SHADOW_FS);
    this.shadowProg = shp;
    this.sloc = { vp: gl.getUniformLocation(shp, "uVP"), model: gl.getUniformLocation(shp, "uModel"), eye: gl.getUniformLocation(shp, "uEye"), sun: gl.getUniformLocation(shp, "uSun") };
    const sp = link(SKY_VS, SKY_FS);
    this.skyProg = sp;
    this.skyLoc = { vp: gl.getUniformLocation(sp, "uVP"), eye: gl.getUniformLocation(sp, "uEye"), tex: gl.getUniformLocation(sp, "uTex") };
    this.hasStencil = !!gl.getContextAttributes()?.stencil;

    this.dynBuf = gl.createBuffer()!;
    this.dynSignBuf = gl.createBuffer()!;
    const upload = (mb: MeshBuilder): Gpu => {
      const buf = gl.createBuffer()!;
      gl.bindBuffer(gl.ARRAY_BUFFER, buf);
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(mb.data), gl.STATIC_DRAW);
      return { buf, count: mb.count };
    };
    // splits a mesh by the program and texture that draw each triangle
    const split = (mb: MeshBuilder): Gpu[] => {
      const parts = BUCKETS.map(() => new MeshBuilder());
      const T3 = FLOATS * 3;
      for (let i = 0; i < mb.data.length; i += T3) {
        const dst = parts[BUCKET_OF[mb.data[i + 9]] ?? 0].data;
        for (let k = 0; k < T3; k++) dst.push(mb.data[i + k]);
      }
      return parts.map(upload);
    };
    const city = buildCity(scene, CHUNK);
    this.staticParts = split(city.global);
    for (const ch of city.chunks) {
      let zTop = 20;
      for (let i = 2; i < ch.mesh.data.length; i += FLOATS) if (ch.mesh.data[i] > zTop) zTop = ch.mesh.data[i];
      this.chunks.push({ parts: split(ch.mesh), detail: split(ch.detail), x0: ch.x0, y0: ch.y0, x1: ch.x1, y1: ch.y1, zTop });
    }

    // ---- textures: all painted in code ----
    const texture = (src: TexSource, o: { mip?: boolean; clampS?: boolean; clampT?: boolean; lum?: boolean; grain?: boolean } = {}): WebGLTexture => {
      const t = gl.createTexture()!;
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      const fmt = o.lum ? gl.LUMINANCE : gl.RGBA;
      if (src instanceof HTMLCanvasElement) gl.texImage2D(gl.TEXTURE_2D, 0, fmt, fmt, gl.UNSIGNED_BYTE, src);
      else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, src.w, src.h, 0, gl.RGBA, gl.UNSIGNED_BYTE, src.data);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, o.clampS ? gl.CLAMP_TO_EDGE : gl.REPEAT);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, o.clampT ? gl.CLAMP_TO_EDGE : gl.REPEAT);
      // Smoothing between texels is what costs most where there is no graphics card, so it is only used where its
      // absence would show: on walls and shadows seen close up. Far away, the nearest texel of the right mip level is taken.
      const grain = !!o.grain;
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, grain ? gl.NEAREST : gl.LINEAR);
      if (o.mip === false) gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      else {
        gl.generateMipmap(gl.TEXTURE_2D);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST_MIPMAP_NEAREST);
      }
      return t;
    };
    const W = scene.cols * scene.tile, H = scene.rows * scene.tile;
    this.tex = {
      office: texture(officeTexture()),
      brick: texture(brickTexture()),
      shop: texture(shopTexture(), { clampT: true }),
      roof: texture(roofTexture(), { grain: true }),
      signs: texture(signTexture(), { clampS: true, clampT: true }),
      paving: texture(pavingTexture(), { grain: true }),
      asphalt: texture(asphaltTexture(), { grain: true }),
      grass: texture(grassTexture(), { grain: true }),
      water: texture(waterTexture()),
      sky: texture(skyTexture(SUN, HORIZON), { mip: false, clampT: true }),
    };
    // the sun's shadows on the ground, drawn once from above (the sun and the city do not move)
    const maxTex = gl.getParameter(gl.MAX_TEXTURE_SIZE) as number;
    const mw = maxTex >= 4096 ? 4096 : 2048, mh = mw / 2;
    const MW = W + 2 * SHADOW_MARGIN, MH = H + 2 * SHADOW_MARGIN;
    const moved = city.casters.map((c) => (c.t === 0 ? { ...c, x0: c.x0 + SHADOW_MARGIN, x1: c.x1 + SHADOW_MARGIN, y0: c.y0 + SHADOW_MARGIN, y1: c.y1 + SHADOW_MARGIN } : { ...c, x: c.x + SHADOW_MARGIN, y: c.y + SHADOW_MARGIN }));
    const sm = shadowMap(moved, MW, MH, mw, mh, SUN);
    this.tex.shadow = texture(sm, { clampS: true, clampT: true, lum: true });
    this.mapRect = [SHADOW_MARGIN, SHADOW_MARGIN, 1 / MW, 1 / MH];
    {
      // a small copy to read from
      const small = document.createElement("canvas");
      small.width = 1024; small.height = 512;
      const g2 = small.getContext("2d");
      if (g2) {
        g2.drawImage(sm, 0, 0, small.width, small.height);
        const px = g2.getImageData(0, 0, small.width, small.height).data;
        const data = new Uint8Array(small.width * small.height);
        for (let i = 0; i < data.length; i++) data[i] = px[i * 4];
        this.sunMap = { w: small.width, h: small.height, data, sx: small.width / MW, sy: small.height / MH };
      }
    }
    this.stats.textures = Object.keys(this.tex).length;
    this.stats.shadows = true;
    this.stats.sky = true;
    this.stats.lights = 2; // the sun, and the sky's light from above

    // the sky's dome: directions from the camera, with their place on the panorama
    {
      const dome = new MeshBuilder();
      const SEG = 32, ST = 10;
      const P = (i: number, j: number) => {
        const az = (i / SEG) * Math.PI * 2, t = j / ST;
        // more rings near the horizon, where the picture has its detail
        const el = SKY_EL0 + (SKY_EL1 - SKY_EL0) * t * t * (0.35 + 0.65 * t) / 1.0;
        return { p: [Math.cos(az) * Math.cos(el), Math.sin(az) * Math.cos(el), Math.sin(el)], uv: [i / SEG, (el - SKY_EL0) / (SKY_EL1 - SKY_EL0), 0] as RGB };
      };
      for (let i = 0; i < SEG; i++)
        for (let j = 0; j < ST; j++) {
          const a = P(i, j), b = P(i + 1, j), c = P(i + 1, j + 1), d = P(i, j + 1);
          for (const q of [a, b, c, a, c, d]) dome.v(q.p, [0, 0, 1], q.uv, 0);
        }
      this.skyDome = upload(dome);
    }
    // the models
    const wheelMesh = buildWheel();
    const car = (k: CarKind): CarGpu => {
      const model = buildCar(k);
      // far away, a car is one mesh: body, cabin and its wheels at rest
      const whole = new MeshBuilder();
      whole.add(model.lower);
      whole.add(model.upper);
      for (const w of model.wheels) {
        whole.place(w.x, w.y, w.z);
        whole.add(wheelMesh);
      }
      whole.unplace();
      return { lower: upload(model.lower), upper: upload(model.upper), interior: upload(model.interior), far: upload(whole), model };
    };
    this.carGpu = { sedan: car("sedan"), wagon: car("wagon"), police: car("police") };
    this.wheel = upload(wheelMesh);
    this.steering = upload(buildSteeringWheel());
    this.lens = upload(buildLens());
    this.parcel = upload(buildParcel());
    const pm = buildPerson();
    this.person = { torso: upload(pm.torso), head: upload(pm.head), upperArm: upload(pm.upperArm), forearm: upload(pm.forearm), thigh: upload(pm.thigh), shin: upload(pm.shin), parts: pm.parts };
    const hm = buildHelicopter();
    this.heli = { body: upload(hm.body), rotor: upload(hm.rotor), tailRotor: upload(hm.tailRotor), model: hm };
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    gl.disable(gl.CULL_FACE);
  }

  /** How much of the sun reaches the ground at (x, y): 0 in a building's shadow, 1 in the open. */
  private sunAt(x: number, y: number): number {
    const m = this.sunMap;
    if (!m) return 1;
    const px = Math.floor((x + SHADOW_MARGIN) * m.sx), py = Math.floor((y + SHADOW_MARGIN) * m.sy);
    if (px < 0 || py < 0 || px >= m.w || py >= m.h) return 1;
    return m.data[py * m.w + px] / 255;
  }

  // ---- models: each is a list of parts, every part placed by its own matrix ----

  /**
   * A car: body, cabin (or the driver's view of it), four turning wheels. `dist` is its distance from the
   * camera, or -1 when it is out of sight (then nothing is drawn). Returns its wheel count.
   */
  private addCar(out: Draw[], kind: CarKind, c: { x: number; y: number; angle: number; spin: number; steer?: number }, tint: RGB, firstPerson: boolean, dist: number): number {
    const g = this.carGpu[kind];
    if (dist < 0) return g.model.wheels.length;
    const base = mPose(c.x, c.y, 0, c.angle);
    const shadow = dist < SHADOW_DIST;
    const sun = this.sunAt(c.x, c.y);
    const put = (mesh: Gpu, m: M4) => out.push({ mesh, m, tint, tint2: WHITE, shadow, sun });
    if (dist > FAR_CAR) {
      put(g.far, base);
      return g.model.wheels.length;
    }
    put(g.lower, base);
    if (firstPerson) {
      put(g.interior, base);
      const hub = mMul(base, mMul(mTrans(1.5, -2, g.model.beltZ - 0.05), mMul(mRotY(-0.45), mRotX(-(c.steer || 0) * 1.4))));
      put(this.steering, hub);
    } else put(g.upper, base);
    for (const w of g.model.wheels) {
      let m = mMul(base, mTrans(w.x, w.y, w.z));
      if (w.front && c.steer) m = mMul(m, mRotZ(c.steer * 0.45));
      put(this.wheel, mMul(m, mRotY(c.spin)));
    }
    return g.model.wheels.length;
  }

  /** A person: head, torso, two arms and two legs (each in two parts), swinging with the walk's phase. */
  private addPerson(out: Draw[], p: { x: number; y: number; z?: number; angle: number; phase: number }, stride: number, shirt: RGB, id: number, carrying: boolean, dist: number): number {
    const P = PERSON, g = this.person;
    if (dist < 0 || dist > FAR_PERSON) return g.parts;
    const shadow = dist < SHADOW_DIST;
    const skin = SKIN[id % SKIN.length], hair = HAIR[(id * 7 + 3) % HAIR.length], trousers = TROUSERS[(id * 5 + 1) % TROUSERS.length], shoes = SHOES[(id * 3) % SHOES.length];
    const s = Math.sin(p.phase), c = Math.cos(p.phase);
    const root = mPose(p.x, p.y, (p.z || 0) + 0.1 * stride * Math.abs(c), p.angle);
    const sun = this.sunAt(p.x, p.y);
    const put = (mesh: Gpu, m: M4, t: RGB, t2: RGB) => out.push({ mesh, m, tint: t, tint2: t2, shadow, ground: p.z || 0, sun });
    put(g.torso, root, shirt, trousers);
    put(g.head, mMul(root, mTrans(0, 0, P.neckZ)), skin, hair);
    for (const side of [1, -1]) {
      // legs: the thigh swings from the hip, the knee bends as the leg comes forward
      const leg = side * s * 0.55 * stride;
      const knee = (0.08 + 0.8 * Math.max(0, side * c)) * stride;
      const hip = mJoint(root, 0, side * P.hipY, P.hipZ, -leg);
      put(g.thigh, hip, trousers, WHITE);
      put(g.shin, mJoint(hip, 0, 0, -P.thigh, knee), trousers, shoes);
      // arms: opposite to the legs, elbows a little bent
      const arm = carrying ? 0.75 : -side * s * 0.5 * stride;
      const elbow = carrying ? 0.9 : 0.12 + (0.25 + 0.3 * Math.max(0, -side * s)) * stride;
      const sh = mJoint(root, 0, side * P.shoulderY, P.shoulderZ, -arm);
      put(g.upperArm, sh, shirt, WHITE);
      put(g.forearm, mJoint(sh, 0, 0, -P.upperArm, -elbow), WHITE, skin);
    }
    if (carrying) put(this.parcel, mMul(root, mTrans(2.35, 0, 5.75)), WHITE, WHITE);
    return g.parts;
  }

  private buildDraws(d: SceneDynamic, aspect: number, fov: number): Draw[] {
    const out: Draw[] = [];
    const t = d.time;
    const st = this.stats;
    // Models outside the camera's view are not sent to the graphics card (they are still part of the scene and
    // of the counts below). `see` gives a model's distance from the camera, or -1 when it is out of sight.
    const e = d.camera, f = camBasis(d.camera, d.look).f;
    const tv = Math.tan(fov / 2), tanD = Math.hypot(tv, tv * aspect);
    const see = (x: number, y: number, z: number, r: number): number => {
      const vx = x - e.x, vy = y - e.y, vz = z - e.z;
      const depth = vx * f[0] + vy * f[1] + vz * f[2];
      if (depth < -r) return -1;
      const dist = Math.hypot(vx, vy, vz);
      if (Math.sqrt(Math.max(0, dist * dist - depth * depth)) > Math.max(depth, 0) * tanD + 2.5 * r) return -1;
      return dist > VIEW_DIST + 100 ? -1 : dist;
    };
    let minWheels = Infinity, minHead = Infinity, minTail = Infinity, cars = 0;
    const count = (kind: CarKind, wheels: number) => {
      const m = this.carGpu[kind].model;
      cars++;
      minWheels = Math.min(minWheels, wheels);
      minHead = Math.min(minHead, m.headlights);
      minTail = Math.min(minTail, m.taillights);
    };
    // the player's car
    const c = d.car;
    if (c && c.visible) {
      count(c.kind, this.addCar(out, c.kind, c, hexRgb(c.color), c.firstPerson, Math.min(see(c.x, c.y, 4, 16), FAR_CAR)));
      if (c.carrying && !c.firstPerson) {
        const roof = this.carGpu[c.kind].model.roofZ;
        out.push({ mesh: this.parcel, m: mMul(mPose(c.x, c.y, 0, c.angle), mTrans(-2.2, 0, roof + 1.1)), tint: WHITE, tint2: WHITE, shadow: true, sun: this.sunAt(c.x, c.y) });
      }
    }
    // other cars (parked, driving, or the car the player left)
    for (const o of d.cars) count(o.kind, this.addCar(out, o.kind, o, hexRgb(o.color), false, see(o.x, o.y, 4, 16)));
    // police cars: the same car in police colours, with a light bar that flashes while they hunt
    let bars = 0;
    const phase = Math.floor(t * 12) % 6;
    for (const p of d.police) {
      const dist = see(p.x, p.y, 4, 16);
      count("police", this.addCar(out, "police", p, p.disabled ? [0.45, 0.45, 0.47] : WHITE, false, dist));
      const lenses = this.carGpu.police.model.lightbar;
      if (p.flashing && lenses.length) bars++;
      if (dist < 0) continue;
      const base = mPose(p.x, p.y, 0, p.angle);
      for (const l of lenses) {
        // red and blue take turns, each with a double flash
        const on = p.flashing && (l.side > 0 ? phase === 0 || phase === 2 : phase === 3 || phase === 5);
        const col: RGB = l.side > 0 ? (on ? [1, 0.12, 0.1] : [0.38, 0.03, 0.03]) : on ? [0.25, 0.5, 1] : [0.04, 0.1, 0.42];
        out.push({ mesh: this.lens, m: mMul(base, mTrans(l.x, l.y, l.z)), tint: col, tint2: WHITE, shadow: false });
      }
    }
    st.cars = { count: cars, minWheels: cars ? minWheels : 0, minHeadlights: cars ? minHead : 0, minTaillights: cars ? minTail : 0 };
    st.police = { count: d.police.length, lightbars: bars };
    // people
    let minParts = Infinity;
    for (const p of d.people) minParts = Math.min(minParts, this.addPerson(out, p, 1, hexRgb(p.color), p.id, false, see(p.x, p.y, 5, 7)));
    st.people = { count: d.people.length, minParts: d.people.length ? minParts : 0 };
    // police officers on foot, in dark blue uniforms
    (d.officers || []).forEach((o, i) => this.addPerson(out, o, 0.7, [0.09, 0.13, 0.36], 5 + i * 5, false, see(o.x, o.y, 5, 7)));
    // the player on foot
    const w = d.walker;
    if (w && w.visible) this.addPerson(out, w, w.stride, [0.96, 0.74, 0.12], 0, w.carrying, Math.min(see(w.x, w.y, 5, 7), FAR_PERSON));
    // helicopters
    let rotors = 0;
    for (const h of d.helicopters) {
      rotors++;
      if (see(h.x, h.y, h.z, 30) < 0 && see(h.x, h.y, 0, 60) < 0) continue; // neither it nor its shadow is in view
      const g = this.heli;
      const base = mPose(h.x, h.y, h.z, h.angle);
      const put = (mesh: Gpu, m: M4, tint: RGB = WHITE) => out.push({ mesh, m, tint, tint2: WHITE, shadow: true });
      put(g.body, base);
      put(g.rotor, mMul(base, mMul(mTrans(0, 0, g.model.rotorZ), mRotZ(h.rotor))));
      const tr = g.model.tailRotorAt;
      put(g.tailRotor, mMul(base, mMul(mTrans(tr[0], tr[1], tr[2]), mRotY(h.rotor * 1.7))));
    }
    st.helicopters = { count: d.helicopters.length, rotors };
    return out;
  }

  // Small moving things that are simplest to rebuild every frame: markers, signs, lights.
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
    if (d.tracer) {
      const s = d.tracer;
      const len = Math.hypot(s.x2 - s.x1, s.y2 - s.y1), a = Math.atan2(s.y2 - s.y1, s.x2 - s.x1);
      mb.box((s.x1 + s.x2) / 2, (s.y1 + s.y2) / 2, 5.2, len, 0.35, 0.35, a, [1, 0.9, 0.5], M_GLOW);
      mb.box(s.x1, s.y1, 4.6, 2.2, 2.2, 1.6, a + 0.8, [1, 0.8, 0.3], M_GLOW);
      if (s.hit) mb.box(s.x2, s.y2, 4.2, 3, 3, 2.4, a + 0.8, [1, 0.95, 0.7], M_GLOW);
    }
    const blinkH = Math.floor(t * 5) % 2 === 0;
    for (const h of d.helicopters) {
      // the searchlight's pool on the street, and the beacon on the tail
      mb.ring(h.x, h.y, 0.4, 0, 13, 20, [0.95, 0.92, 0.6]);
      const b = this.heli.model.beaconAt, ca = Math.cos(h.angle), sa = Math.sin(h.angle);
      mb.box(h.x + b[0] * ca, h.y + b[0] * sa, h.z + b[2], 0.8, 0.8, 0.6, h.angle, blinkH ? [1, 0.2, 0.2] : [0.3, 0.05, 0.05], blinkH ? M_GLOW : M_PLAIN);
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
      const [qx, qy] = at(1.25, -11);
      sign(mb, SIGN_POLICE, [qx, qy, 15.25], [-sa * 22, ca * 22, 0], [0, 0, 5.5], [ca, sa, 0]);
      const blink = Math.floor(t * 3) % 2 === 0;
      for (const side of [-12, 12]) {
        const [lx, ly] = at(1.5, side);
        mb.box(lx, ly, 1.2, 1.2, 1.2, 12, a, [0.3, 0.3, 0.32]);
        mb.box(lx, ly, 13.2, 2.6, 2.6, 2.6, a, (side < 0) === blink ? [0.3, 0.5, 1] : [1, 0.25, 0.25], M_GLOW);
      }
    }
    return mb;
  }

  render(d: SceneDynamic) {
    const gl = this.gl;
    const w = gl.drawingBufferWidth, h = gl.drawingBufferHeight;
    gl.viewport(0, 0, w, h);
    gl.clearColor(this.sky[0], this.sky[1], this.sky[2], 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT | gl.STENCIL_BUFFER_BIT);
    const fov = (58 * Math.PI) / 180;
    const proj = perspective(fov, w / h, d.near || 2, 4000);
    const view = lookAt(d.camera, d.look, [0, 0, 1]);
    const vp = mMul(proj, view);
    const ll = Math.hypot(SUN[0], SUN[1], SUN[2]);
    const L = [SUN[0] / ll, SUN[1] / ll, SUN[2] / ll];
    let tris = 0;
    // the models, part by part
    const draws = this.buildDraws(d, w / h, fov);
    gl.useProgram(this.modelProg);
    gl.uniformMatrix4fv(this.mloc.vp, false, vp);
    gl.uniform3f(this.mloc.light, L[0], L[1], L[2]);
    gl.uniform3f(this.mloc.eye, d.camera.x, d.camera.y, d.camera.z);
    gl.uniform3f(this.mloc.sky, this.sky[0], this.sky[1], this.sky[2]);
    let sunNow = -1;
    for (const q of draws) {
      const sun = q.sun ?? 1;
      if (sun !== sunNow) gl.uniform1f(this.mloc.sun, (sunNow = sun));
      gl.uniformMatrix4fv(this.mloc.model, false, q.m);
      gl.uniform3f(this.mloc.tint, q.tint[0], q.tint[1], q.tint[2]);
      gl.uniform3f(this.mloc.tint2, q.tint2[0], q.tint2[1], q.tint2[2]);
      this.drawBuffer(q.mesh.buf, q.mesh.count);
      tris += q.mesh.count / 3;
    }
    // the city and the markers: nearest chunks first, so that what they hide is not shaded
    const ex = d.camera.x, ey = d.camera.y;
    const near = (ch: { x0: number; y0: number; x1: number; y1: number }) => Math.hypot(Math.max(ch.x0 - ex, 0, ex - ch.x1), Math.max(ch.y0 - ey, 0, ey - ch.y1));
    // chunks wholly outside the camera's view are skipped: all eight corners of a chunk's box beyond one side of the view
    const outside = (ch: { x0: number; y0: number; x1: number; y1: number; zTop: number }) => {
      let l = 0, r = 0, b = 0, t = 0, n = 0;
      for (let i = 0; i < 8; i++) {
        const x = i & 1 ? ch.x1 : ch.x0, y = i & 2 ? ch.y1 : ch.y0, z = i & 4 ? ch.zTop : WATER_Z - 1;
        const cx = vp[0] * x + vp[4] * y + vp[8] * z + vp[12], cy = vp[1] * x + vp[5] * y + vp[9] * z + vp[13], cw = vp[3] * x + vp[7] * y + vp[11] * z + vp[15];
        if (cx < -cw) l++;
        if (cx > cw) r++;
        if (cy < -cw) b++;
        if (cy > cw) t++;
        if (cw < 0) n++;
      }
      return l === 8 || r === 8 || b === 8 || t === 8 || n === 8;
    };
    const seen = this.chunks
      .map((ch) => ({ ch, d: near(ch) }))
      .filter(({ ch, d: dist }) => dist < VIEW_DIST && !outside(ch))
      .sort((a, b) => a.d - b.d);
    // the markers' mesh: plain parts first, then its signs
    const dynAll = this.buildDynamic(d);
    const dynData: number[] = [], dynSign: number[] = [];
    for (let i = 0; i < dynAll.data.length; i += FLOATS) {
      const dst = dynAll.data[i + 9] === M_SIGN ? dynSign : dynData;
      for (let k = 0; k < FLOATS; k++) dst.push(dynAll.data[i + k]);
    }
    const dyn = { count: dynData.length / FLOATS };
    gl.bindBuffer(gl.ARRAY_BUFFER, this.dynBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(dynData), gl.DYNAMIC_DRAW);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.dynSignBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(dynSign), gl.DYNAMIC_DRAW);
    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, this.tex.shadow);
    gl.activeTexture(gl.TEXTURE0);
    let progNow = "";
    for (let k = 0; k < BUCKETS.length; k++) {
      const bk = BUCKETS[k];
      const { prog, loc } = this.world[bk.prog];
      if (bk.prog !== progNow) {
        progNow = bk.prog;
        gl.useProgram(prog);
        gl.uniformMatrix4fv(loc.vp, false, vp);
        gl.uniform3f(loc.light, L[0], L[1], L[2]);
        gl.uniform3f(loc.eye, d.camera.x, d.camera.y, d.camera.z);
        gl.uniform3f(loc.sky, this.sky[0], this.sky[1], this.sky[2]);
        if (loc.time) gl.uniform1f(loc.time, d.time % 4000);
        if (loc.tex) gl.uniform1i(loc.tex, 0);
        if (loc.shadow) gl.uniform1i(loc.shadow, 1);
        if (loc.map) gl.uniform4f(loc.map, this.mapRect[0], this.mapRect[1], this.mapRect[2], this.mapRect[3]);
      }
      if (loc.uv) gl.uniform4f(loc.uv, bk.uv[0], bk.uv[1], bk.uv[2], bk.uv[3]);
      if (bk.tex) gl.bindTexture(gl.TEXTURE_2D, this.tex[bk.tex]);
      if (k === 0) {
        this.drawBuffer(this.dynBuf, dyn.count);
        tris += dyn.count / 3;
      } else if (bk.prog === "sign") {
        this.drawBuffer(this.dynSignBuf, dynSign.length / FLOATS);
        tris += dynSign.length / FLOATS / 3;
      }
      for (const { ch, d: dist } of seen) {
        this.drawBuffer(ch.parts[k].buf, ch.parts[k].count);
        tris += ch.parts[k].count / 3;
        // small things (lamps, signs, lane dashes) are only drawn near the camera
        if (dist < DETAIL_DIST && ch.detail[k].count) {
          this.drawBuffer(ch.detail[k].buf, ch.detail[k].count);
          tris += ch.detail[k].count / 3;
        }
      }
      this.drawBuffer(this.staticParts[k].buf, this.staticParts[k].count);
      tris += this.staticParts[k].count / 3;
    }

    // shadows: every model part again, flattened onto the street along the sun's rays. The stencil
    // buffer keeps overlapping parts from darkening the same pixel twice.
    // onto the plane z = g (the street, or the sidewalk a walker stands on)
    const flat = (g: number) => new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, -L[0] / L[2], -L[1] / L[2], 0, 0, (g * L[0]) / L[2], (g * L[1]) / L[2], g + 0.22, 1]);
    const S = flat(0);
    gl.useProgram(this.shadowProg);
    gl.uniformMatrix4fv(this.sloc.vp, false, vp);
    gl.uniform3f(this.sloc.eye, d.camera.x, d.camera.y, d.camera.z);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(false);
    if (this.hasStencil) {
      gl.enable(gl.STENCIL_TEST);
      gl.stencilFunc(gl.EQUAL, 0, 0xff);
      gl.stencilOp(gl.KEEP, gl.KEEP, gl.INCR);
    }
    sunNow = -1;
    for (const q of draws) {
      if (!q.shadow) continue;
      const sun = q.sun ?? 1;
      if (sun < 0.08) continue; // in a building's shadow there is no shadow of its own to see
      if (sun !== sunNow) gl.uniform1f(this.sloc.sun, (sunNow = sun));
      gl.uniformMatrix4fv(this.sloc.model, false, mMul(q.ground ? flat(q.ground) : S, q.m));
      this.drawBuffer(q.mesh.buf, q.mesh.count);
      tris += q.mesh.count / 3;
    }
    if (this.hasStencil) gl.disable(gl.STENCIL_TEST);
    gl.depthMask(true);
    gl.disable(gl.BLEND);

    // the sky, wherever nothing else was drawn
    gl.useProgram(this.skyProg);
    gl.uniformMatrix4fv(this.skyLoc.vp, false, vp);
    gl.uniform3f(this.skyLoc.eye, d.camera.x, d.camera.y, d.camera.z);
    gl.uniform1i(this.skyLoc.tex, 0);
    gl.bindTexture(gl.TEXTURE_2D, this.tex.sky);
    this.drawBuffer(this.skyDome.buf, this.skyDome.count);
    tris += this.skyDome.count / 3;
    this.stats.triangles = Math.round(tris);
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
    set(0, 3, 0);
    set(1, 3, 3);
    set(2, 3, 6);
    set(3, 1, 9);
    gl.drawArrays(gl.TRIANGLES, 0, count);
  }
}
