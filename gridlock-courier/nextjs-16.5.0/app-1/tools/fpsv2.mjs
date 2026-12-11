import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await (await b.newContext({ viewport: { width: Number(process.argv[3]||1280), height: Number(process.argv[4]||900) } })).newPage();
await p.addInitScript((f) => { window.__r = JSON.parse(f); }, process.argv[2] || "{}");
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => { window.game.start(); });
const fps = () => p.evaluate(() => new Promise((r) => { let n = 0; const t0 = performance.now(); function f(t) { n++; if (t - t0 < 2500) requestAnimationFrame(f); else r(n / 2.5); } requestAnimationFrame(f); }));
console.log("chase", await fps());
await p.evaluate(() => window.game.press("c", 50));
console.log("first", await fps());
for (const k of ["city", "car", "person"]) { await p.evaluate((k) => window.game.debugView(k), k); console.log(k, await fps(), await p.evaluate(() => window.game.sceneStats().triangles)); }
await b.close();
