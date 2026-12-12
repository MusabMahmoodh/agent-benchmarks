// usage: node parity.mjs <base> <style>: one fixed sequence, prints the answers as canonical JSON
import { request } from "undici";
const [base, style] = process.argv.slice(2);
const path = (fn) => style === "call" ? `/__jac/call/api/svc/${fn}` : style === "rest" ? `/r/${fn}` : `/api/${fn}`;
async function call(fn, a) {
  const r = await request(base + path(fn), { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(style === "call" ? { args: a } : a) });
  const s = await r.body.text(); const j = JSON.parse(s); return [r.statusCode, style === "raw" ? j : j.data];
}
const out = [];
out.push(await call("setup", { n: 10, start: 100 }));
out.push(await call("seed", { first: 0, count: 25, n: 10 }));
for (let s = 0; s < 120; s++) { const a = "a" + (s * 7 % 11), b = "a" + (s * 3 % 10); out.push(await call("transfer", { src: a, dst: b, amt: 1 + s % 40, key: "p" + s })); }
for (let j = 0; j < 11; j++) out.push(await call("balance", { aid: "a" + j }));
out.push(await call("recent", { aid: "a3", k: 12 }));
out.push(await call("recent", { aid: "zz", k: 5 }));
out.push(await call("audit", {}));
out.push(await call("bulk", { k: 3 }));
console.log(JSON.stringify(out));
