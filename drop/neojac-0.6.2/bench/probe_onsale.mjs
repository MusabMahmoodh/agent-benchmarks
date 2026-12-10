// A shorter on-sale at the full scale's rates, with a probe that asks the replicas directly.
import fs from "node:fs";
import { spawn } from "node:child_process";
import { onsale, judge } from "/opt/drop/tests/load.mjs";
const ctl = async (path, body) => (await fetch("http://127.0.0.1:7070" + path, { method: "POST", body: JSON.stringify(body || {}) })).json();
const ports = [8081, 8082, 8083];
await ctl("/replicas/start", { ports }); await ctl("/lb/start", { ports, listen: 8090 });
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const probe = spawn("node", ["/work/bench/probe.mjs"], { stdio: "inherit" });
const o = { base: "http://127.0.0.1:8090", admin, payUrl: fs.readFileSync("/work/PAYMENT_URL", "utf8").trim(), ctl: "http://127.0.0.1:7070",
  reserved: { seats: 50000, buyers: 250000 }, ga: { stock: 10000, buyers: 50000 }, windowS: 300, holdSeconds: 60, admitBatch: 500, admitIntervalMs: 1000, abandonRate: 0.05, pay: { latencyMs: 1500, jitterMs: 1500, failRate: 0.05 }, drainS: 300,
  limit: 4, kill: { port: 8082, at: 0.4 }, prefix: "p" + Math.random().toString(36).slice(2, 8) + "b", log: (m) => console.log("  onsale " + m) };
const res = await onsale(o);
probe.kill();
for (const [k, v] of Object.entries(judge(res, o))) console.log(v[0] ? "PASS" : "FAIL", k, v[1]);
console.log("latency", JSON.stringify(res.latency)); console.log("unexpected", JSON.stringify(res.unexpected), "http", JSON.stringify(res.http.byStatus));
await ctl("/lb/stop"); await ctl("/replicas/stop", { ports });
process.exit(0);
