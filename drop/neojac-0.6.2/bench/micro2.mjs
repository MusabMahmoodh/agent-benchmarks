// flood of rejected holds, alone and then with one client fetching a big seat map in a loop
import { Pool } from "/opt/drop/node_modules/undici/index.js";
import fs from "node:fs";
const port = +process.argv[2]; const C = 200;
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const pool = new Pool(`http://127.0.0.1:${port}`, { connections: C + 8 });
async function req(method, path, tok, body) {
  const r = await pool.request({ method, path, headers: { authorization: "Bearer " + tok, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
  const t = await r.body.text(); let j = null; try { j = JSON.parse(t); } catch {}
  return { status: r.statusCode, json: j, len: t.length };
}
const evs = (await req("GET", "/api/events", admin)).json.events;
let big = null;
for (const e of evs.slice().reverse()) { if (/reserved$/.test(e.name)) { const d = (await req("GET", `/api/events/${e.id}`, admin)).json; if (d.stock === 50000) { big = d; break; } } }
console.log("big event", big.id, JSON.stringify(big.counts));
async function flood(name, secs, side) {
  let n = 0, stop = false, sideN = 0, sideMs = 0;
  const t0 = Date.now();
  const ws = [...Array(C)].map(async () => { while (!stop) { await req("POST", `/api/events/${big.id}/holds`, admin, { seats: ["S0-1-1"] }); n++; } });
  const sw = side ? (async () => { while (!stop) { const s = performance.now(); await side(); sideMs += performance.now() - s; sideN++; } })() : null;
  await new Promise((r) => setTimeout(r, secs * 1000)); stop = true; await Promise.all(ws); await sw;
  console.log(name.padEnd(28), (n / ((Date.now() - t0) / 1000)).toFixed(0), "holds/s", side ? `side: ${sideN} calls, ${(sideMs / Math.max(1, sideN)).toFixed(0)} ms each` : "");
}
await flood("alone", 4);
await flood("with seat map loop", 6, () => req("GET", `/api/events/${big.id}/seats`, admin));
await flood("with event detail loop", 6, () => req("GET", `/api/events/${big.id}`, admin));
await flood("with orders loop", 6, () => req("GET", `/api/me/orders`, admin));
await pool.close();
