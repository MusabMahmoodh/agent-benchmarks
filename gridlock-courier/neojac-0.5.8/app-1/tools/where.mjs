// Where is the page's JS at N seconds after load? node where.mjs [seconds]
import { createRequire } from "node:module";
const require = createRequire("/opt/bench/tests/package.json");
const { chromium } = require("playwright");
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: 1280, height: 900 } });
const s = await p.context().newCDPSession(p);
await s.send("Debugger.enable");
p.goto("http://127.0.0.1:8080/?seed=7").catch(() => {});
for (const wait of [Number(process.argv[2] || 6) * 1000, 3000, 3000]) {
  await new Promise((r) => setTimeout(r, wait));
  const paused = new Promise((r) => s.once("Debugger.paused", r));
  await s.send("Debugger.pause");
  const ev = await Promise.race([paused, new Promise((r) => setTimeout(() => r(null), 5000))]);
  if (!ev) { console.log("not paused (idle?)"); break; }
  console.log(ev.callFrames.slice(0, 8).map((f) => `${f.functionName} ${f.url.split("/").pop()}:${f.location.lineNumber + 1}`).join(" < "));
  await s.send("Debugger.resume");
}
await b.close();
