// Frame rate and JS time per frame while driving: node fps.mjs [url] [w] [h]
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const url = process.argv[2] || "http://127.0.0.1:8080/?seed=7";
const w = Number(process.argv[3] || 1280), h = Number(process.argv[4] || 900);
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await b.newPage({ viewport: { width: w, height: h } });
p.on("console", (m) => console.log("console:", m.type(), m.text()));
p.on("pageerror", (e) => console.log("pageerror:", e.message));
await p.addInitScript(() => {
  const raf = window.requestAnimationFrame.bind(window);
  window.__js = { n: 0, t: 0 };
  window.requestAnimationFrame = (f) => raf((ts) => { const t0 = performance.now(); f(ts); window.__js.t += performance.now() - t0; window.__js.n++; });
});
const t0 = Date.now();
await p.goto(url, { waitUntil: "load" });
await p.waitForFunction(() => window.game && typeof window.game.state === "function");
console.log("ready after ms", Date.now() - t0);
await p.waitForTimeout(500);
await p.evaluate(() => window.game.start());
const run = async (label, ms) => {
  const r = await p.evaluate((ms) => new Promise((res) => { const j0 = { ...window.__js }; let n = 0; const t0 = performance.now(); const f = (t) => { n++; if (performance.now() - t0 < ms) requestAnimationFrame(f); else res({ fps: n / ((performance.now() - t0) / 1000), js: (window.__js.t - j0.t) / (window.__js.n - j0.n) }); }; requestAnimationFrame(f); }), ms);
  const q = await p.evaluate(() => (window.game.sceneStats ? window.game.sceneStats().triangles : -1));
  console.log(label, "fps", r.fps.toFixed(1), "js ms/frame", r.js.toFixed(2), "tris", q);
};
p.evaluate(() => window.game.press("ArrowUp", 4000));
await p.waitForTimeout(300);
await run("driving", 3000);
await p.waitForTimeout(900);
if (await p.evaluate(() => typeof window.game.debugView === "function")) {
  await p.evaluate(() => window.game.debugView("city")); await run("city view", 2000);
  await p.evaluate(() => window.game.debugView(null));
}
await p.evaluate(() => window.game.press("c", 100)); await p.waitForTimeout(300);
await run("first person", 2000);
await b.close();
