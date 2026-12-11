import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => window.game.start());
await p.evaluate(() => window.game.debugWanted(3));
for (let i = 0; i < 20; i++) { await p.waitForTimeout(500); const n = await p.evaluate(() => window.game.state().helicopters.length); if (n) { console.log("heli after", (i + 1) * 0.5); break; } }
await p.evaluate(() => window.game.debugView("helicopter")); await p.waitForTimeout(800);
await p.locator('[data-testid="game-canvas"]').screenshot({ path: process.argv[2] + "/heli.png" });
await p.evaluate(() => window.game.debugView("police")); await p.waitForTimeout(500);
await p.locator('[data-testid="game-canvas"]').screenshot({ path: process.argv[2] + "/police.png" });
await p.setViewportSize({ width: 1920, height: 1080 }); await p.evaluate(() => window.game.debugView(null)); await p.waitForTimeout(1200);
await p.screenshot({ path: process.argv[2] + "/wide.png" });
await b.close();
