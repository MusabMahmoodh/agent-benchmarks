import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const url = process.argv[2];
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: 1280, height: 900 } });
p.on("request", r => { if (/leader|walker|rpc|api/.test(r.url())) console.log("req", Date.now()-t0, r.url().slice(-50)); });
p.on("response", r => { if (!/\.(js|css|png)/.test(r.url())) console.log("resp", Date.now()-t0, r.status(), r.url().slice(-50)); });
let t0 = Date.now();
await p.goto(url, { waitUntil: "load" });
for (let k = 0; k < 2; k++) {
  t0 = Date.now();
  await p.reload({ waitUntil: "load" });
  console.log("load", Date.now() - t0);
  await p.waitForFunction(() => window.game && typeof window.game.state === "function");
  const t1 = Date.now(); console.log("game", t1 - t0);
  for (let i = 0; i < 40; i++) {
    const n = await p.$$eval('[data-testid="leaderboard-row"]', r => r.length);
    if (n > 0) { console.log("rows", n, "poll", i, "after game ms", Date.now() - t1); break; }
    await p.waitForTimeout(50);
  }
}
await b.close();
