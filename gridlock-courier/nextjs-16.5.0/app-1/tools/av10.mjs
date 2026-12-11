import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
import fs from "node:fs"; const out = "/work/tools/s10"; fs.mkdirSync(out, { recursive: true });
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
const sr = fs.readFileSync("/tmp/sr.js", "utf8");
for (const seed of [1, 2, 3, 42, 43, 1001, 99, 12345]) {
  await p.goto("http://127.0.0.1:8080/?seed=" + seed, { waitUntil: "load" });
  await p.waitForFunction(() => window.game);
  await p.evaluate(() => window.game.start());
  console.log(seed, await p.evaluate(sr));
}
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => window.game.start());
const shot = (n) => p.locator('[data-testid="game-canvas"]').screenshot({ path: `${out}/${n}.png` });
await p.evaluate(() => window.game.debugTeleport(40, 640, 0)); await p.waitForTimeout(800); await shot("av-start");
await p.evaluate(() => window.game.press("ArrowUp", 3000)); await shot("av-fast");
await p.evaluate(() => window.game.debugView("city")); await p.waitForTimeout(600); await shot("av-city");
await p.evaluate(() => window.game.debugView(null));
// find a bridge on the avenue
const br = await p.evaluate(() => { for (let x = 20; x < 2400; x += 40) if (window.game.terrain(x, 620) === "bridge") return x; return null; });
console.log("bridge at", br);
if (br) { await p.evaluate((x) => window.game.debugTeleport(x - 90, 640, 0), br); await p.waitForTimeout(800); await shot("av-bridge"); }
await p.evaluate(() => window.game.debugWanted(4)); await p.waitForTimeout(6000); await shot("heli");
const h = []; for (let i = 0; i < 8; i++) { await p.waitForTimeout(250); const s = await p.evaluate(() => window.game.state()); h.push(s.helicopters.map((q) => [Math.round(q.x - s.x), Math.round(q.y - s.y)].join(",")).join(" | ")); }
console.log(h.join("\n"));
await b.close();
