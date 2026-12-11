import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => window.game.start());
await p.waitForTimeout(1000);
await p.evaluate(() => window.game.debugCrash());
const t0 = Date.now(); let shot = false;
for (let i = 0; i < 200; i++) {
  await p.waitForTimeout(250);
  const s = await p.evaluate(() => window.game.state());
  const near = Math.min(...s.police.map((q) => Math.hypot(q.x - s.x, q.y - s.y)));
  if (i % 4 === 0 || s.officers.length) console.log(((Date.now() - t0) / 1000).toFixed(1), "police", near.toFixed(0), "officers", s.officers.map((o) => Math.hypot(o.x - s.x, o.y - s.y).toFixed(0)).join(","), JSON.stringify(s.pursuit), s.wanted, s.chasing, s.sound.siren);
  if (s.officers.length && !shot && Math.hypot(s.officers[0].x - s.x, s.officers[0].y - s.y) < 40) { shot = true; await p.screenshot({ path: "/work/tools/out/officers.png" }); }
  if (s.arrests) { console.log("ARRESTED", JSON.stringify({ lives: s.lives, damage: s.damage, onFoot: s.onFoot, carId: s.carId, wanted: s.wanted, pursuit: s.pursuit, officers: s.officers, x: s.x, y: s.y })); break; }
}
await p.waitForTimeout(1500);
await p.screenshot({ path: "/work/tools/out/after.png" });
await b.close();
