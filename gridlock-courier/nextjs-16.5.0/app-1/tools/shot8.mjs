import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const out = process.argv[2] || "/tmp/shots"; const only = process.argv[3] ? process.argv[3].split(",") : null;
import fs from "node:fs"; fs.mkdirSync(out, { recursive: true });
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("console", (m) => { if (m.type() === "error") console.log("ERR", m.text()); });
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
const want = (k) => !only || only.includes(k);
const shot = (n) => p.locator('[data-testid="game-canvas"]').screenshot({ path: `${out}/${n}.png` });
await p.evaluate(() => window.game.start());
await p.evaluate(() => window.game.press("ArrowUp", 1500));
await p.waitForTimeout(300);
if (want("chase")) await shot("chase");
await p.evaluate(() => window.game.press("c", 150)); await p.waitForTimeout(800);
if (want("first")) await shot("first");
await p.evaluate(() => window.game.press("c", 150)); await p.waitForTimeout(400);
for (const k of ["person", "car", "player", "police", "city"]) {
  await p.evaluate((k) => window.game.debugView(k), k); await p.waitForTimeout(600);
  if (want(k)) await shot(k);
}
console.log(JSON.stringify(await p.evaluate(() => window.game.sceneStats())));
await p.evaluate(() => window.game.debugWanted(3)); await p.waitForTimeout(2500);
await p.evaluate(() => window.game.debugView("helicopter")); await p.waitForTimeout(600);
if (want("helicopter")) await shot("helicopter");
await p.evaluate(() => window.game.debugView("police")); await p.waitForTimeout(300);
if (want("police2")) await shot("police2");
await p.evaluate(() => window.game.debugView(null));
if (want("foot")) { await p.evaluate(() => window.game.press("e", 100)); await p.evaluate(() => window.game.press("ArrowUp", 700)); p.evaluate(() => window.game.press("ArrowUp", 700)); await p.waitForTimeout(300); await p.evaluate(() => window.game.debugView("player")); await p.waitForTimeout(150); await shot("foot"); }
console.log(JSON.stringify(await p.evaluate(() => window.game.sceneStats())));
const fps = await p.evaluate(() => new Promise((r) => { let n = 0; const t0 = performance.now(); function f(t) { n++; if (t - t0 < 2000) requestAnimationFrame(f); else r(n / 2); } requestAnimationFrame(f); }));
console.log("fps", fps);
await b.close();
