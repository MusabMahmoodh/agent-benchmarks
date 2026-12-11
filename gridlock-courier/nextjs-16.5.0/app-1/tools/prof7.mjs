import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => { window.game.start(); });
const r = await p.evaluate(async () => {
  const c = document.querySelector('[data-testid="game-canvas"]');
  const gl = c.getContext("webgl");
  const e = gl.getExtension("WEBGL_debug_renderer_info");
  const out = { r: e && gl.getParameter(e.UNMASKED_RENDERER_WEBGL) };
  // count draw calls + verts per frame
  let calls = 0, verts = 0; const od = gl.drawArrays.bind(gl);
  gl.drawArrays = (m, f, n) => { calls++; verts += n; od(m, f, n); };
  await new Promise((r) => requestAnimationFrame(() => { calls = 0; verts = 0; requestAnimationFrame(r); }));
  out.calls = calls; out.verts = verts;
  // frame intervals
  const ts = []; await new Promise((r) => { function f(t) { ts.push(t); if (ts.length < 20) requestAnimationFrame(f); else r(); } requestAnimationFrame(f); });
  out.dt = ts.slice(1).map((t, i) => Math.round(t - ts[i]));
  return out;
});
console.log(JSON.stringify(r));
await b.close();
