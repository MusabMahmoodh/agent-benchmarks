// screenshots at chosen kinds of place: node spots.mjs outdir
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const out = process.argv[2];
import fs from "node:fs"; fs.mkdirSync(out, { recursive: true });
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => window.game.start());
const shot = (n) => p.locator('[data-testid="game-canvas"]').screenshot({ path: `${out}/${n}.png` });
// find road tiles next to water / park
const spots = await p.evaluate(() => {
  const g = window.game, T = 40, res = {};
  for (let r = 1; r < 39; r++) for (let c = 1; c < 59; c++) {
    const k = (rr, cc) => g.terrain(cc * T + 20, rr * T + 20);
    const me = k(r, c);
    if (me !== "road" && me !== "bridge") continue;
    for (const [dc, dr, h] of [[1, 0, 0], [0, 1, Math.PI / 2], [-1, 0, Math.PI], [0, -1, -Math.PI / 2]]) {
      const a = k(r + dr, c + dc), a2 = k(r + 2 * dr, c + 2 * dc), back = k(r - dr, c - dc);
      if (back !== "road") continue;
      const key = me === "road" && a === "bridge" ? "bridge" : me === "road" && a === "road" && (k(r + dc, c + dr) === "park" || k(r - dc, c - dr) === "park") ? "park" : null;
      if (key && !res[key]) res[key] = { x: c * T + 20, y: r * T + 20, h };
    }
  }
  return [res, g.terrain(100, 100)];
});
console.log(JSON.stringify(spots));
for (const [k, s] of Object.entries(spots[0])) {
  await p.evaluate(([x, y, h]) => window.game.debugTeleport(x, y, h), [s.x, s.y, s.h]);
  await p.waitForTimeout(900);
  await shot(k);
  await p.evaluate(() => window.game.press("c", 100)); await p.waitForTimeout(700);
  await shot(k + "_first");
  await p.evaluate(() => window.game.press("c", 100)); await p.waitForTimeout(300);
}
await b.close();
