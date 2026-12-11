import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
for (const flags of (process.argv[2] || "{}").split(";")) {
  const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
  await p.addInitScript((f) => { window.__r = JSON.parse(f); }, flags);
  await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
  await p.waitForFunction(() => window.game);
  await p.evaluate(() => { window.game.start(); });
  await p.evaluate(() => window.game.press("ArrowUp", 800));
  const fps = await p.evaluate(() => new Promise((r) => { let n = 0; const t0 = performance.now(); function f(t) { n++; if (t - t0 < 3000) requestAnimationFrame(f); else r(n / 3); } requestAnimationFrame(f); }));
  console.log(flags, "fps", fps, await p.evaluate(() => { const c = document.querySelector('[data-testid="game-canvas"]'); return [c.width, c.height, 0]; }));
  await p.close();
}
await b.close();
