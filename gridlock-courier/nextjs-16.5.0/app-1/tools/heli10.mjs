import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => { window.game.start(); window.game.debugWanted(3); });
for (let i = 0; i < 28; i++) { await p.waitForTimeout(250); const s = await p.evaluate(() => window.game.state()); console.log(i, s.arrests, s.helicopters.map((q) => [Math.round(q.x - s.x), Math.round(q.y - s.y), Math.round(Math.hypot(q.x - s.x, q.y - s.y))].join(",")).join(" | ")); }
await p.locator('[data-testid="game-canvas"]').screenshot({ path: "/work/tools/s10/heli.png" });
await b.close();
