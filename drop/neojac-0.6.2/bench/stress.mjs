// flood of failing holds on both instances + join writes; reports join latency
import { Pool } from "/opt/drop/node_modules/undici/index.js";
import fs from "node:fs"; import crypto from "node:crypto";
const ports = process.argv[2].split(",").map(Number); const NJ = +(process.argv[3] || 6000); const FLOOD = +(process.argv[4] || 300);
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const pools = ports.map((p) => new Pool(`http://127.0.0.1:${p}`, { connections: 600 }));
let rr = 0;
async function req(method, path, tok, body, pi) {
  const pool = pools[pi ?? (rr++ % pools.length)];
  const r = await pool.request({ method, path, headers: { authorization: "Bearer " + tok, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
  const t = await r.body.text(); let j = null; try { j = JSON.parse(t); } catch {}
  return { status: r.statusCode, json: j };
}
const pre = "s" + crypto.randomBytes(3).toString("hex");
const buyers = [...Array(NJ)].map((_, i) => ({ username: pre + i, token: crypto.randomBytes(12).toString("hex") }));
for (let i = 0; i < NJ; i += 5000) await req("POST", "/api/admin/buyers", admin, { buyers: buyers.slice(i, i + 5000) });
const v = await req("POST", "/api/admin/venues", admin, { name: "v", sections: [{ name: "A", rows: 4, seatsPerRow: 5 }] });
const e = await req("POST", "/api/admin/events", admin, { venueId: v.json.id, name: "st", startsAt: "x", priceCents: 100, queue: true, admitBatchSize: 100000, admitIntervalMs: 500 });
const p = await req("POST", "/api/admin/events", admin, { venueId: v.json.id, name: "plain", startsAt: "x", priceCents: 100 });
const h = await req("POST", `/api/events/${p.json.id}/holds`, buyers[0].token, { seats: ["A-1-1"] });
console.log("setup", e.json, h.status);
let stop = false, floodN = 0; const st = {};
const flood = [...Array(FLOOD)].map(async (_, k) => { while (!stop) { const r = await req("POST", `/api/events/${p.json.id}/holds`, buyers[1 + k % 50].token, { seats: ["A-1-1"] }); floodN++; st[r.status] = (st[r.status] || 0) + 1; } });
await new Promise((r) => setTimeout(r, 1000));
const lat = []; let i = 0; const t0 = Date.now(); const f0 = floodN;
await Promise.all([...Array(32)].map(async () => { while (i < NJ) { const b = buyers[i++]; const t = performance.now(); const r = await req("POST", `/api/events/${e.json.id}/queue`, b.token); lat.push(performance.now() - t); st["j" + r.status] = (st["j" + r.status] || 0) + 1; } }));
const s = (Date.now() - t0) / 1000; stop = true; await Promise.all(flood);
lat.sort((a, b) => a - b);
console.log(JSON.stringify(st), `joins ${(NJ / s).toFixed(0)}/s p50 ${lat[lat.length >> 1].toFixed(1)} p99 ${lat[Math.floor(lat.length * 0.99)].toFixed(1)} max ${lat.at(-1).toFixed(1)}; flood ${((floodN - f0) / s).toFixed(0)}/s`);
await Promise.all(pools.map((x) => x.close()));
