// fps per view, averaged over a longer time; argv[2] = flags JSON, argv[3] = seconds per view
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
await p.addInitScript((f) => { window.__r = JSON.parse(f); }, process.argv[2] || "{}");
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => { window.game.start(); });
await p.waitForTimeout(1500);
const S = +(process.argv[3] || 3);
const fps = () => p.evaluate((S) => new Promise((r) => { let n = 0; const t0 = performance.now(); function f(t) { n++; if (t - t0 < S * 1000) requestAnimationFrame(f); else r((n / S).toFixed(1)); } requestAnimationFrame(f); }), S);
const out = [];
out.push("chase " + await fps());
for (const k of ["city", "car"]) { await p.evaluate((k) => window.game.debugView(k), k); out.push(k + " " + await fps()); }
console.log(out.join("  "));
await b.close();
