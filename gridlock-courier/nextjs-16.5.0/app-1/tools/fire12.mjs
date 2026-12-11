// change 12: prompt, shot at a person and at a police car; screenshots into /work/tools/out
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await (await b.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
p.on("pageerror", (e) => console.log("PAGEERR", e.message));
await p.goto("http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game);
await p.evaluate(() => window.game.start());
await p.waitForTimeout(800);
const prompt = () => p.evaluate(() => { const e = document.querySelector('[data-testid="prompt"]'); return e && getComputedStyle(e).display !== "none" ? e.textContent : ""; });
console.log("car:", await prompt());
await p.evaluate(() => window.game.press("e", 100)); await p.waitForTimeout(300);
const s = await p.evaluate(() => window.game.state());
const st = s.stores[0];
await p.evaluate((st) => window.game.debugTeleport(st.x + 10, st.y, 0), st); await p.waitForTimeout(300);
console.log("store:", await prompt());
await p.evaluate(() => window.game.press("e", 100)); await p.waitForTimeout(300);
console.log("armed:", await prompt());
await p.screenshot({ path: "/work/tools/out/f12-armed.png" });
let s1 = await p.evaluate(() => window.game.state());
const per = s1.people[0];
await p.evaluate((q) => { window.game.debugTeleport(q.x - 50, q.y, 0); window.game.press("f", 50); }, per);
await p.screenshot({ path: "/work/tools/out/f12-shot.png" });
await p.waitForTimeout(1000);
let s2 = await p.evaluate(() => window.game.state());
console.log("person", per, "->", s2.people[0], "hits", s2.hits, "ammo", s2.ammo, "wanted", s2.wanted, JSON.stringify(s2.pursuit));
for (let i = 0; i < 3; i++) {
  const t = (await p.evaluate(() => window.game.state())).police[0];
  await p.evaluate((q) => { window.game.debugTeleport(q.x - 45, q.y, 0); window.game.press("f", 50); }, t);
  await p.waitForTimeout(300);
}
await p.screenshot({ path: "/work/tools/out/f12-police.png" });
const a = (await p.evaluate(() => window.game.state()));
await p.waitForTimeout(1500);
const c = (await p.evaluate(() => window.game.state()));
console.log("police0", a.police[0], c.police[0], "hits", c.hits, "ammo", c.ammo, "arrests", c.arrests, "prompt:", await prompt());
await b.close();
