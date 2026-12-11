import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
for (const [w, h] of [[1024, 700], [1920, 1080]]) {
  const p = await (await b.newContext({ viewport: { width: w, height: h } })).newPage();
  await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
  await p.waitForFunction(() => window.game);
  await p.waitForTimeout(500);
  await p.screenshot({ path: `/tmp/s_${w}_menu.png` });
  await p.click('[data-testid="menu-toggle"]');
  await p.evaluate(() => { window.game.start(); window.game.debugWanted(3); });
  await p.evaluate(() => window.game.press("ArrowUp", 2500));
  await p.screenshot({ path: `/tmp/s_${w}_play.png` });
  const fps = await p.evaluate(() => new Promise((r) => { let n = 0; const t0 = performance.now(); function f(t) { n++; if (t - t0 < 2000) requestAnimationFrame(f); else r(n / 2); } requestAnimationFrame(f); }));
  console.log(w, h, "fps", fps, await p.evaluate(() => { const c = document.querySelector('[data-testid="game-canvas"]'); return [c.width, c.height, c.clientWidth, c.clientHeight]; }));
  await p.evaluate(() => window.game.finish());
  await p.waitForTimeout(300);
  await p.screenshot({ path: `/tmp/s_${w}_over.png` });
}
await b.close();
