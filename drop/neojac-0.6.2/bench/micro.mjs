// usage: node micro.mjs <port[,port]> [conns] : requests a second for a few kinds of request
import { Pool } from "/opt/drop/node_modules/undici/index.js";
import fs from "node:fs"; import crypto from "node:crypto";
const ports = process.argv[2].split(",").map(Number); const C = +(process.argv[3] || 200);
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const pools = ports.map((p) => new Pool(`http://127.0.0.1:${p}`, { connections: C }));
let rr = 0;
async function req(method, path, tok, body) {
  const r = await pools[rr++ % pools.length].request({ method, path, headers: { authorization: "Bearer " + tok, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
  const t = await r.body.text(); let j = null; try { j = JSON.parse(t); } catch {}
  return { status: r.statusCode, json: j };
}
const pre = "m" + crypto.randomBytes(3).toString("hex");
const buyers = [...Array(2000)].map((_, i) => ({ username: pre + i, token: crypto.randomBytes(12).toString("hex") }));
await req("POST", "/api/admin/buyers", admin, { buyers });
const v = await req("POST", "/api/admin/venues", admin, { name: "v", sections: [{ name: "A", rows: 40, seatsPerRow: 50 }] });
const e = await req("POST", "/api/admin/events", admin, { venueId: v.json.id, name: "micro", startsAt: "x", priceCents: 100, queue: true, admitBatchSize: 100000, admitIntervalMs: 200, holdSeconds: 600 });
const id = e.json.id;
for (let i = 0; i < 2000; i += 100) await Promise.all(buyers.slice(i, i + 100).map((b) => req("POST", `/api/events/${id}/queue`, b.token)));
await new Promise((r) => setTimeout(r, 1500));
// buyer 0 buys A-1-1..4 ; buyer 1 holds A-2-1
const h = await req("POST", `/api/events/${id}/holds`, buyers[0].token, { seats: ["A-1-1", "A-1-2"] });
const co = await req("POST", `/api/holds/${h.json.holdId}/checkout`, buyers[0].token);
const h2 = await req("POST", `/api/events/${id}/holds`, buyers[1].token, { seats: ["A-2-1"] });
console.log("setup", h.status, co.status, h2.status);
async function run(name, fn, secs = 4) {
  let n = 0, stop = false; const st = {};
  const t0 = Date.now();
  const ws = [...Array(C)].map(async (_, k) => { while (!stop) { const r = await fn(k, n); n++; st[r.status] = (st[r.status] || 0) + 1; } });
  await new Promise((r) => setTimeout(r, secs * 1000)); stop = true; await Promise.all(ws);
  console.log(name.padEnd(22), (n / ((Date.now() - t0) / 1000)).toFixed(0), "req/s", JSON.stringify(st));
}
const B = (k) => buyers[2 + (k * 7919 + Math.floor(Math.random() * 1000)) % 1990].token;
await run("healthz", (k) => req("GET", "/healthz", ""));
await run("queue poll", (k) => req("GET", `/api/events/${id}/queue`, B(k)));
await run("hold sold seat", (k) => req("POST", `/api/events/${id}/holds`, B(k), { seats: ["A-1-1"] }));
await run("hold 2 sold seats", (k) => req("POST", `/api/events/${id}/holds`, B(k), { seats: ["A-1-1", "A-1-2"] }));
await run("hold held seat", (k) => req("POST", `/api/events/${id}/holds`, B(k), { seats: ["A-2-1"] }));
await run("event detail", (k) => req("GET", `/api/events/${id}`, B(k)));
await run("hold+release", async (k, n) => { const s = `A-${3 + k % 38}-${1 + Math.floor(k / 38) % 50}`; const tok = buyers[2 + k].token; const r = await req("POST", `/api/events/${id}/holds`, tok, { seats: [s] }); if (r.status === 201) await req("DELETE", `/api/holds/${r.json.holdId}`, tok); return r; });
await Promise.all(pools.map((x) => x.close()));
