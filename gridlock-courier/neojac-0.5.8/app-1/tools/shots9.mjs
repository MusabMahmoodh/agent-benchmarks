// Screenshots of the views: node shots9.mjs [outdir] [url]
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const out = process.argv[2] || "/tmp/shots";
const url = process.argv[3] || "http://127.0.0.1:8080/?seed=7";
const only = process.argv[4] ? process.argv[4].split(",") : null;
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await b.newPage({ viewport: { width: 1280, height: 900 } });
p.on("console", (m) => { const t = m.text(); if (!t.includes("ReadPixels")) console.log("console:", m.type(), t); });
p.on("pageerror", (e) => console.log("pageerror:", e.message, e.stack));
const t0 = Date.now();
await p.goto(url, { waitUntil: "load" });
await p.waitForFunction(() => window.game && typeof window.game.state === "function", null, { timeout: 30000 });
console.log("ready ms", Date.now() - t0);
await p.click('[data-testid="menu-toggle"]').catch(() => {});
await p.evaluate(() => window.game.start());
const want = (k) => !only || only.includes(k);
const shot = async (name) => { if (want(name)) await p.locator('[data-testid="game-canvas"]').screenshot({ path: `${out}/${name}.png` }); };
await p.evaluate(() => window.game.press("ArrowUp", 1500));
await p.waitForTimeout(300);
await shot("chase");
await p.evaluate(() => window.game.press("c", 150)); await p.waitForTimeout(600);
await shot("first");
await p.evaluate(() => window.game.press("c", 150)); await p.waitForTimeout(300);
for (const k of ["person", "car", "player", "police", "city"]) {
  await p.evaluate((k) => window.game.debugView(k), k); await p.waitForTimeout(500);
  await shot(k);
}
await p.evaluate(() => window.game.debugWanted(3)); await p.waitForTimeout(2500);
await p.evaluate(() => window.game.debugView("helicopter")); await p.waitForTimeout(500);
await shot("helicopter");
await p.evaluate(() => window.game.debugView(null));
console.log(JSON.stringify(await p.evaluate(() => window.game.sceneStats())));
await b.close();
