import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: 1280, height: 900 } });
p.on("pageerror", (e) => console.log("pageerror:", e.message, e.stack));
const s = await p.context().newCDPSession(p);
await s.send("Profiler.enable"); await s.send("Profiler.start");
const t0 = Date.now();
await p.goto(process.argv[2] || "http://127.0.0.1:8080/?seed=7", { waitUntil: "load" });
await p.waitForFunction(() => window.game && typeof window.game.state === "function", null, { timeout: 240000 }).catch((e) => console.log("timeout"));
console.log("ready ms", Date.now() - t0);
const { profile } = await s.send("Profiler.stop");
const self = new Map(); const dt = profile.timeDeltas; const ids = profile.samples; const byId = new Map(profile.nodes.map((n) => [n.id, n]));
for (let i = 0; i < ids.length; i++) { const n = byId.get(ids[i]); const k = n.callFrame.functionName + " " + n.callFrame.url.split("/").pop() + ":" + n.callFrame.lineNumber; self.set(k, (self.get(k) || 0) + dt[i]); }
console.log([...self.entries()].sort((a, b) => b[1] - a[1]).slice(0, 25).map(([k, v]) => (v / 1000).toFixed(0) + " ms  " + k).join("\n"));
await b.close();
