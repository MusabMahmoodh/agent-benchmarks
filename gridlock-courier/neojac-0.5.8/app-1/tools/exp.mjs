// fps with on-the-fly source replacements: node exp.mjs name 'from=>to' ...   (applied to render.mjs)
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const [name, ...reps] = process.argv.slice(2);
const w = Number(process.env.W || 1280), h = Number(process.env.H || 900);
const b = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const p = await b.newPage({ viewport: { width: w, height: h } });
p.on("pageerror", (e) => console.log("pageerror:", e.message));
p.on("console", (m) => { if (m.type() === "error") console.log("console:", m.text()); });
await p.route(/game\/(render|view)\.mjs$/, async (route) => {
  const r = await route.fetch(); let body = await r.text();
  for (const rep of reps) { const [a, bb] = rep.split("=>"); if (!body.includes(a)) { if (route.request().url().includes("render")) console.log("NOT FOUND:", a); continue; } body = body.split(a).join(bb); }
  await route.fulfill({ response: r, body });
});
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game && typeof window.game.state === "function", null, { timeout: 60000 });
await p.evaluate(() => window.game.start());
const run = async (ms) => p.evaluate((ms) => new Promise((res) => { let n = 0; const t0 = performance.now(); const f = () => { n++; if (performance.now() - t0 < ms) requestAnimationFrame(f); else res(n / ((performance.now() - t0) / 1000)); }; requestAnimationFrame(f); }), ms);
p.evaluate(() => window.game.press("ArrowUp", 3500));
await p.waitForTimeout(300);
const a = await run(3000);
await p.waitForTimeout(500);
await p.evaluate(() => window.game.press("c", 100)); await p.waitForTimeout(300);
const c = await run(2000);
console.log(name.padEnd(28), "driving", a.toFixed(1), "first", c.toFixed(1), "canvas", await p.evaluate(() => { const c = document.querySelector("[data-testid=game-canvas]"); return c.width + "x" + c.height; }));
await b.close();
