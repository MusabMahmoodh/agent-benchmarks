// Runs the harness's on-sale with extra logging of failed and slow requests. usage: node run_onsale.mjs [kill|nokill]
import fs from "node:fs";
import { Client, onsale, judge } from "/opt/drop/tests/load.mjs";
const ctl = async (path, body) => (await fetch("http://127.0.0.1:7070" + path, { method: "POST", body: JSON.stringify(body || {}) })).json();
const ports = [8081, 8082, 8083];
console.log(JSON.stringify(await ctl("/replicas/start", { ports })));
console.log(JSON.stringify(await ctl("/lb/start", { ports, listen: 8090 })));
const t0 = Date.now(); const bad = {}; const slow = {};
const orig = Client.prototype.req;
Client.prototype.req = async function (method, path, token, body, op) {
  const s = Date.now();
  const r = await orig.call(this, method, path, token, body, op);
  const sec = Math.floor((s - t0) / 1000);
  if (r.status === 0 || r.status >= 500) { const k = `${r.status}:${r.err || (r.json && r.json.error) || "html"}:${op}`; (bad[k] ||= []).push(`${sec}+${(r.ms / 1000).toFixed(1)}`); }
  else if (r.ms > 3000) { (slow[op] ||= []).push(`${sec}+${(r.ms / 1000).toFixed(1)}`); }
  return r;
};
const o = { base: "http://127.0.0.1:8090", admin: fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim(), payUrl: fs.readFileSync("/work/PAYMENT_URL", "utf8").trim(), ctl: "http://127.0.0.1:7070",
  reserved: { seats: 2000, buyers: 20000 }, ga: { stock: 500, buyers: 5000 }, windowS: 60, holdSeconds: 20, admitBatch: 200, admitIntervalMs: 1000, abandonRate: 0.05, pay: { latencyMs: 300, jitterMs: 400 }, drainS: 240,
  limit: 4, kill: process.argv[2] === "nokill" ? null : { port: 8082, at: 0.4 }, prefix: "x" + Math.random().toString(36).slice(2, 8) + "b", log: (m) => console.log("  onsale " + m) };
const res = await onsale(o);
const J = judge(res, o);
for (const [k, v] of Object.entries(J)) console.log(v[0] ? "PASS" : "FAIL", k, v[1]);
console.log("bad", JSON.stringify(Object.fromEntries(Object.entries(bad).map(([k, v]) => [k, v.length + " @ " + v.slice(0, 12).join(" ")]))));
console.log("slow", JSON.stringify(Object.fromEntries(Object.entries(slow).map(([k, v]) => [k, v.length + " @ " + v.slice(0, 30).join(" ")]))));
console.log("latency", JSON.stringify(res.latency)); console.log("unexpected", JSON.stringify(res.unexpected), "finals", JSON.stringify(res.finals));
await ctl("/lb/stop"); await ctl("/replicas/stop", { ports });
process.exit(0);
