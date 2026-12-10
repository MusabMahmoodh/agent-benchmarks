// hold+release flood: many small write transactions, to watch the log being emptied
import { Pool } from "/opt/drop/node_modules/undici/index.js";
import fs from "node:fs"; import crypto from "node:crypto";
const port = +process.argv[2], secs = +(process.argv[3] || 30), C = 300;
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const pool = new Pool(`http://127.0.0.1:${port}`, { connections: C });
async function req(method, path, tok, body) { const r = await pool.request({ method, path, headers: { authorization: "Bearer " + tok, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined }); const t = await r.body.text(); let j = null; try { j = JSON.parse(t); } catch {} return { status: r.statusCode, json: j }; }
const pre = "f" + crypto.randomBytes(3).toString("hex");
const buyers = [...Array(C)].map((_, i) => ({ username: pre + i, token: crypto.randomBytes(12).toString("hex") }));
await req("POST", "/api/admin/buyers", admin, { buyers });
const v = await req("POST", "/api/admin/venues", admin, { name: "v", sections: [{ name: "A", rows: 100, seatsPerRow: 100 }] });
const e = await req("POST", "/api/admin/events", admin, { venueId: v.json.id, name: "flood", startsAt: "x", priceCents: 100 });
let n = 0, stop = false, worst = 0; const st = {};
const ws = buyers.map(async (b, k) => { while (!stop) { const s = `A-${1 + k % 100}-${1 + Math.floor(Math.random() * 100)}`; const t = performance.now(); const r = await req("POST", `/api/events/${e.json.id}/holds`, b.token, { seats: [s, `A-${1 + (k + 50) % 100}-${1 + Math.floor(Math.random() * 100)}`] }); const d = performance.now() - t; if (d > worst) worst = d; st[r.status] = (st[r.status] || 0) + 1; n++; if (r.status === 201) await req("DELETE", `/api/holds/${r.json.holdId}`, b.token); } });
const iv = setInterval(() => { let wal = 0; try { wal = fs.statSync("/work/app/data/drop.db-wal").size / 1e6; } catch {} console.log(`n=${n} wal=${wal.toFixed(0)}MB worst hold ${worst.toFixed(0)} ms`); worst = 0; }, 5000);
await new Promise((r) => setTimeout(r, secs * 1000)); stop = true; clearInterval(iv); await Promise.all(ws); console.log(JSON.stringify(st)); await pool.close();
