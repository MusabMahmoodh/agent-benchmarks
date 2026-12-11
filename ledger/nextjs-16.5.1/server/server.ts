// The Ledger server: one Node.js process. The JSON API (/api/*) and /healthz are answered here directly, which is
// several times faster than going through Next.js route handlers; everything else (the pages and their assets) is
// handed to Next.js. All writes go through lib/db.ts's group commit.
import http from "node:http";
import path from "node:path";
import { ApiError, auth, body, cursorParam, header, intParam, requireAdmin, requireUser, type Req, type Res } from "../lib/http";
import { Worker } from "node:worker_threads";
import { db, DATA_FILE, startCheckpointFallback } from "../lib/db";
import * as L from "../lib/ledger";

const PORT = +(process.env.PORT || 8080);
const HOST = process.env.HOST || "0.0.0.0";
const DIR = process.env.LEDGER_APP_DIR || path.resolve(__dirname, "..");
const MAX_BODY = 4 * 1024 * 1024;

type Handler = (req: Req) => Res | Promise<Res>;
const ok = (b: unknown, status = 200): Res => ({ status, body: b });
const stored = (r: { status: number; body: unknown }): Res => ({ status: r.status, body: r.body });

const routes: [string, RegExp, Handler][] = [];
const route = (method: string, pattern: string, h: Handler) => {
  const keys: string[] = [];
  const re = new RegExp("^" + pattern.replace(/:(\w+)/g, (_, k) => { keys.push(k); return "([^/]+)"; }) + "/?$");
  routes.push([method, re, (req) => h(req)]);
  (re as any).keys = keys;
};

route("GET", "/healthz", () => { db().prepare("SELECT 1").get(); return ok({ ok: true }); });
route("POST", "/api/signup", async (req) => { const b = body(req); return ok(await L.signup(b.username, b.password), 201); });
route("POST", "/api/login", async (req) => { const b = body(req); return ok(await L.login(b.username, b.password)); });
route("GET", "/api/me", (req) => { const u = requireUser(req); return ok(L.me(u.id, u.username)); });
route("GET", "/api/me/entries", (req) => { const u = requireUser(req); return ok(L.myEntries(u.id, intParam(req.url, "limit", 50, 500), cursorParam(req.url, "before"))); });
route("GET", "/api/me/held", (req) => { const u = requireUser(req); return ok(L.heldTransfers(u.id)); });
route("POST", "/api/transfers", async (req) => { const u = requireUser(req); const b = body(req); return stored(await L.transfer(u, b, header(req, "x-device-id"))); });
route("GET", "/api/transfers/:id", (req) => { const p = auth(req); return ok(L.getTransfer(req.params.id, p.kind === "admin" ? { kind: "admin" } : { kind: "user", id: p.id })); });
route("POST", "/api/fx/quotes", async (req) => { const u = requireUser(req); const b = body(req); return ok(await L.createQuote(u, b), 201); });
route("GET", "/api/fx/rates", (req) => { auth(req); return ok(L.getRates()); });
route("GET", "/api/statements/:month", (req) => { const u = requireUser(req); return ok(L.statement(u.id, req.params.month, req.url.searchParams.get("currency"))); });
route("POST", "/api/admin/users", async (req) => { requireAdmin(req); const b = body(req); return ok(await L.adminCreateUsers(b.users), 201); });
route("POST", "/api/admin/deposits", async (req) => { requireAdmin(req); const b = body(req); return stored(await L.deposit(b)); });
route("GET", "/api/admin/accounts", (req) => { requireAdmin(req); return ok(L.allAccounts(intParam(req.url, "limit", 100, 1000), cursorParam(req.url, "after"))); });
route("GET", "/api/admin/entries", (req) => { requireAdmin(req); return ok(L.allEntries(intParam(req.url, "limit", 100, 1000), cursorParam(req.url, "after"))); });
route("PUT", "/api/admin/rates", async (req) => { requireAdmin(req); const b = body(req); return ok(await L.setRates(b)); });
route("GET", "/api/admin/rates", (req) => { auth(req); return ok(L.getRates()); });
route("GET", "/api/admin/reconciliation", async (req) => { requireAdmin(req); return ok(await L.lastReconciliation()); });
route("POST", "/api/admin/reconciliation", async (req) => { requireAdmin(req); return ok(await L.reconcile()); });
route("POST", "/api/admin/transfers/:id/reverse", async (req) => { requireAdmin(req); const b = body(req); return stored(await L.reverse(req.params.id, b)); });
route("POST", "/api/admin/transfers/:id/approve", async (req) => { requireAdmin(req); return ok(await L.approve(req.params.id)); });
route("POST", "/api/admin/transfers/:id/reject", async (req) => { requireAdmin(req); return ok(await L.reject(req.params.id)); });
route("GET", "/api/admin/held", (req) => { requireAdmin(req); return ok(L.heldTransfers()); });
route("GET", "/api/admin/fraud", (req) => { requireAdmin(req); return ok(L.getFraud()); });
route("PUT", "/api/admin/fraud", async (req) => { requireAdmin(req); const b = body(req); return ok(await L.setFraud(b)); });

function send(res: http.ServerResponse, status: number, b: unknown) {
  const s = JSON.stringify(b);
  res.writeHead(status, { "content-type": "application/json", "cache-control": "no-store", "content-length": Buffer.byteLength(s) });
  res.end(s);
}

async function api(req: http.IncomingMessage, res: http.ServerResponse, url: URL) {
  const method = req.method || "GET";
  let match: { h: Handler; params: Record<string, string> } | null = null, pathKnown = false;
  for (const [m, re, h] of routes) {
    const r = re.exec(url.pathname);
    if (!r) continue;
    pathKnown = true;
    if (m !== method && !(m === "GET" && method === "HEAD")) continue;
    const params: Record<string, string> = {};
    ((re as any).keys as string[]).forEach((k, i) => { try { params[k] = decodeURIComponent(r[i + 1]); } catch { params[k] = r[i + 1]; } });
    match = { h, params }; break;
  }
  // read the body (also for requests that will be refused, so the connection stays usable)
  const chunks: Buffer[] = []; let size = 0, tooBig = false;
  for await (const c of req) { size += (c as Buffer).length; if (size > MAX_BODY) tooBig = true; else chunks.push(c as Buffer); }
  if (!match) return send(res, pathKnown ? 405 : 404, { error: pathKnown ? "method_not_allowed" : "not_found" });
  if (tooBig) return send(res, 413, { error: "body_too_large" });
  const r: Req = { method, url, headers: req.headers, text: Buffer.concat(chunks).toString("utf8"), params: match.params };
  try {
    const out = await match.h(r);
    send(res, out.status, out.body);
  } catch (e) {
    if (e instanceof ApiError) return send(res, e.status, { error: e.code, ...e.extra });
    console.error("unhandled error", e);
    send(res, 503, { error: "unavailable" });
  }
}

/** Checkpoints in a worker thread; restarted if it dies; from this thread if no worker can run. */
function startCheckpointer(file: string) {
  try {
    const w = new Worker(file, { workerData: { file: DATA_FILE(), role: "checkpoint" } });
    w.unref();
    w.on("error", (e) => console.error("checkpoint worker failed", e));
    w.on("exit", () => setTimeout(() => startCheckpointer(file), 1000).unref());
  } catch (e) { console.error("no checkpoint worker; checkpointing from the main thread", e); startCheckpointFallback(); }
}

async function main() {
  db(); // open (and migrate) the database before accepting requests
  const workerFile = path.join(__dirname, "worker.js");
  L.setReconWorkerFile(workerFile);
  startCheckpointer(workerFile);
  let nextHandler: ((req: http.IncomingMessage, res: http.ServerResponse) => Promise<void>) | null = null;
  let nextFailed: unknown = null;
  const nextReady = (async () => {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const next = require("next");
    const app = next({ dev: false, dir: DIR, hostname: HOST, port: PORT });
    await app.prepare();
    nextHandler = app.getRequestHandler();
  })().catch((e) => { nextFailed = e; console.error("next.js failed to start", e); });

  const server = http.createServer((req, res) => {
    let url: URL;
    try { url = new URL(req.url || "/", "http://localhost"); } catch { return send(res, 400, { error: "bad_url" }); }
    if (url.pathname === "/healthz" || url.pathname.startsWith("/api/") || url.pathname === "/api") {
      api(req, res, url).catch((e) => { console.error("request failed", e); try { if (!res.headersSent) send(res, 503, { error: "unavailable" }); else res.destroy(); } catch {} });
      return;
    }
    const go = () => {
      if (!nextHandler) { send(res, 503, { error: "starting", detail: String(nextFailed || "") }); return; }
      nextHandler(req, res).catch((e) => { console.error("page failed", e); try { if (!res.headersSent) send(res, 503, { error: "unavailable" }); } catch {} });
    };
    if (nextHandler) go(); else nextReady.then(go);
  });
  server.keepAliveTimeout = 65_000;
  server.headersTimeout = 70_000;
  server.requestTimeout = 120_000;
  server.on("clientError", (_e, sock) => { try { sock.end("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n"); } catch {} });
  server.listen({ port: PORT, host: HOST, backlog: 4096 }, () => console.log(`ledger listening on ${HOST}:${PORT}`));
  L.startReconciler();
}

process.on("unhandledRejection", (e) => console.error("unhandled rejection", e));
process.on("uncaughtException", (e) => console.error("uncaught exception", e));
main().catch((e) => { console.error("failed to start", e); process.exit(1); });
