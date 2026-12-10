// The HTTP server: the JSON API and the event streams are answered here; pages go to Next.js.
import http, { IncomingMessage, ServerResponse } from "node:http";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import crypto from "node:crypto";
import * as st from "./store";
import type { Shape, User, Board } from "./store";

const PORT = +(process.env.PORT || 8080);
const APP_DIR = process.env.CANVAS_APP_DIR || process.cwd();
const ADMIN_TOKEN = (() => { try { return fs.readFileSync(process.env.ADMIN_TOKEN_FILE || "/work/ADMIN_TOKEN", "utf8").trim(); } catch { return ""; } })();
const ADMIN: User = { id: "admin", username: "admin" };
const MAX_BODY = 8 * 1024 * 1024;
const BUILD = (process.env.CANVAS_BUILD_ID || (() => { try { return fs.readFileSync(path.join(APP_DIR, "BUILD_ID"), "utf8").trim(); } catch { return ""; } })() || "dev").slice(0, 200);
const PID_FILE = path.join(st.DATA_DIR, "server.pid");

class HttpError extends Error { constructor(public status: number, msg: string, public extra?: object) { super(msg); } }
const bad = (msg: string) => new HttpError(400, msg);

function json(res: ServerResponse, status: number, body: unknown) {
  const s = typeof body === "string" ? body : JSON.stringify(body);
  res.writeHead(status, { "content-type": "application/json; charset=utf-8", "content-length": Buffer.byteLength(s), "cache-control": "no-store" });
  res.end(s);
}
function readBody(req: IncomingMessage): Promise<any> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = []; let size = 0, over = false;
    req.on("data", (c: Buffer) => { size += c.length; if (size > MAX_BODY) over = true; else chunks.push(c); });
    req.on("end", () => {
      if (over) return reject(new HttpError(413, "request body too large"));
      const text = Buffer.concat(chunks).toString("utf8");
      if (!text.trim()) return resolve({});
      let v: any; try { v = JSON.parse(text); } catch { return reject(bad("the body is not valid JSON")); }
      if (v === null || typeof v !== "object" || Array.isArray(v)) return reject(bad("the body must be a JSON object"));
      resolve(v);
    });
    req.on("error", () => reject(bad("request aborted")));
  });
}

// ---------- validation ----------
const num = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);
const ID_RE = /^[A-Za-z0-9_-]{8,64}$/, COLOR_RE = /^#[0-9a-fA-F]{6}$/;
const textOk = (v: unknown): v is string => typeof v === "string" && (v.length <= 2000 || [...v].length <= 2000);
function opIdOf(body: any): string | undefined {
  if (body.opId === undefined || body.opId === null) return undefined;
  if (typeof body.opId !== "string" || body.opId.length > 64) throw bad("opId must be a string of at most 64 characters");
  return body.opId;
}
/** Checks a shape to create; `newFrames` are frames made earlier in the same request. */
function parseCreate(b: Board, body: any, newFrames?: Set<string>): Shape {
  if (body === null || typeof body !== "object" || Array.isArray(body)) throw bad("a shape must be an object");
  if (typeof body.type !== "string" || !st.TYPES.has(body.type)) throw bad("type must be rect, ellipse, sticky, line, frame or image");
  if (body.type === "image" && (typeof body.imageId !== "string" || !st.images.has(body.imageId))) throw bad("imageId must be the id of an uploaded image");
  for (const k of ["x", "y", "w", "h"]) if (!num(body[k])) throw bad(`${k} must be a finite number`);
  if (body.text !== undefined && !textOk(body.text)) throw bad("text must be a string of at most 2,000 characters");
  if (body.color !== undefined && (typeof body.color !== "string" || !COLOR_RE.test(body.color))) throw bad("color must be #rrggbb");
  if (body.id !== undefined && (typeof body.id !== "string" || !ID_RE.test(body.id))) throw bad("id must be 8 to 64 of A-Za-z0-9_-");
  let frameId: string | null = null;
  if (body.frameId !== undefined && body.frameId !== null) {
    const f = typeof body.frameId === "string" ? b.shapes.get(body.frameId) : undefined;
    if (!(f && f.type === "frame") && !(newFrames && newFrames.has(body.frameId))) throw bad("frameId is not a frame on this board");
    if (body.frameId === body.id) throw bad("a frame cannot be in itself");
    frameId = body.frameId;
  }
  const s: Shape = { id: body.id ?? "s_" + st.rid(12), type: body.type, x: body.x, y: body.y, w: body.w, h: body.h, text: body.text ?? "", color: body.color ?? "#ffd966", frameId, version: 1 };
  if (s.type === "image") s.imageId = body.imageId;
  return s;
}
function insert(tx: st.Tx, s: Shape) {
  const b = tx.b; b.shapes.set(s.id, s);
  if (s.frameId) { let c = b.children.get(s.frameId); if (!c) b.children.set(s.frameId, (c = new Set())); c.add(s.id); }
  tx.shape(s);
}
function setFrame(b: Board, s: Shape, frameId: string | null) {
  if (s.frameId === frameId) return;
  if (s.frameId) { const c = b.children.get(s.frameId); if (c) { c.delete(s.id); if (!c.size) b.children.delete(s.frameId); } }
  s.frameId = frameId;
  if (frameId) { let c = b.children.get(frameId); if (!c) b.children.set(frameId, (c = new Set())); c.add(s.id); }
}

// ---------- handlers ----------
function createShape(b: Board, u: User, body: any, once = false) {
  const opId = opIdOf(body); const s = parseCreate(b, body);
  const old = b.shapes.get(s.id); if (old) return { status: 200, shape: old };
  if (once && opId !== undefined && b.ops.has(opId)) throw new HttpError(404, "no such shape");      // sent again; it was made, and deleted since
  const tx = new st.Tx(b, u.id, opId); insert(tx, s); tx.commit();
  return { status: 201, shape: s };
}
function bulkCreate(b: Board, u: User, body: any) {
  if (!Array.isArray(body.shapes)) throw bad("shapes must be an array");
  if (body.shapes.length > 1000) throw bad("at most 1,000 shapes in one request");
  const frames = new Set<string>(); const list: Shape[] = []; const ops: (string | undefined)[] = [];
  for (const raw of body.shapes) { const s = parseCreate(b, raw, frames); ops.push(opIdOf(raw)); if (s.type === "frame") frames.add(s.id); list.push(s); }
  const opId = opIdOf(body); const tx = new st.Tx(b, u.id, opId); let created = 0;
  for (const s of list) { if (b.shapes.has(s.id)) continue; insert(tx, s); created++; }
  tx.commit();
  return { created };
}
function patchShape(b: Board, u: User, id: string, body: any, once: boolean) {
  const opId = opIdOf(body);
  // a request the client sends again because it got no answer (it says so): if it was applied, it is not applied twice
  if (once && opId !== undefined && b.ops.has(opId)) { const cur = b.shapes.get(id); if (!cur) throw new HttpError(404, "no such shape"); return cur; }
  for (const k of ["x", "y", "w", "h"]) if (body[k] !== undefined && !num(body[k])) throw bad(`${k} must be a finite number`);
  if (body.text !== undefined && !textOk(body.text)) throw bad("text must be a string of at most 2,000 characters");
  if (body.color !== undefined && (typeof body.color !== "string" || !COLOR_RE.test(body.color))) throw bad("color must be #rrggbb");
  if (body.baseVersion !== undefined && !(Number.isInteger(body.baseVersion) && body.baseVersion >= 0)) throw bad("baseVersion must be a whole number");
  if (body.frameId !== undefined && body.frameId !== null && typeof body.frameId !== "string") throw bad("frameId must be a frame's id or null");
  const s = b.shapes.get(id); if (!s) throw new HttpError(404, "no such shape");
  if (body.type !== undefined && body.type !== s.type) throw bad("a shape's type never changes");
  if (body.imageId !== undefined && (s.type !== "image" || typeof body.imageId !== "string" || !st.images.has(body.imageId))) throw bad("imageId must be the id of an uploaded image, on an image shape");
  if (body.frameId !== undefined && body.frameId !== null) { const f = b.shapes.get(body.frameId); if (!f || f.type !== "frame" || f.id === id) throw bad("frameId is not a frame on this board"); }
  if (body.baseVersion !== undefined && body.baseVersion !== s.version) throw new HttpError(409, "conflict", { shape: s });
  const dx = body.x !== undefined ? body.x - s.x : 0, dy = body.y !== undefined ? body.y - s.y : 0;
  if (body.x !== undefined) s.x = body.x; if (body.y !== undefined) s.y = body.y;
  if (body.w !== undefined) s.w = body.w; if (body.h !== undefined) s.h = body.h;
  if (body.text !== undefined) s.text = body.text; if (body.color !== undefined) s.color = body.color;
  if (body.frameId !== undefined) setFrame(b, s, body.frameId);
  if (body.imageId !== undefined) s.imageId = body.imageId;
  s.version++;
  const tx = new st.Tx(b, u.id, opId); tx.shape(s);
  if (s.type === "frame" && (dx !== 0 || dy !== 0)) {
    const kids = b.children.get(id);
    if (kids) for (const kid of kids) { const k = b.shapes.get(kid); if (!k) continue; k.x += dx; k.y += dy; k.version++; tx.shape(k); }
  }
  tx.commit();
  return s;
}
function deleteShape(b: Board, u: User, id: string) {
  const s = b.shapes.get(id); if (!s) throw new HttpError(404, "no such shape");
  const tx = new st.Tx(b, u.id);
  if (s.type === "frame") {
    const kids = b.children.get(id);
    if (kids) for (const kid of [...kids]) { const k = b.shapes.get(kid); if (!k) continue; k.frameId = null; k.version++; tx.shape(k); }
    b.children.delete(id);
  }
  remove(tx, s); tx.commit();
}
function remove(tx: st.Tx, s: Shape) {
  const b = tx.b;
  setFrame(b, s, null); b.shapes.delete(s.id); b.children.delete(s.id); st.noteDead(b, s); st.dropComments(b, s.id); tx.del(s.id);
}
const FIELDS = ["type", "x", "y", "w", "h", "text", "color", "frameId", "imageId"] as const;
const same = (a: Shape, t: Shape) => FIELDS.every((k) => a[k] === t[k]);
/** Puts the board's shapes back to what they were right after change `seq`; every difference is an ordinary change. */
function restore(b: Board, u: User, body: any) {
  const seq = body.seq;
  if (!Number.isInteger(seq) || seq < 0) throw bad("seq must be a whole number");
  if (seq > b.seq) throw new HttpError(404, "the board has not reached that change");
  if (seq === b.seq) return { seq: b.seq };
  const then = st.shapesAt(b, seq);
  const tx = new st.Tx(b, u.id, opIdOf(body));
  // a shape whose id was used again for another type since: it goes, and comes back as it was
  for (const t of then.values()) { const cur = b.shapes.get(t.id); if (cur && cur.type !== t.type) remove(tx, cur); }
  const put = (t: Shape) => {
    const cur = b.shapes.get(t.id);
    if (cur) {
      if (same(cur, t)) return;
      const frameId = t.frameId;
      cur.x = t.x; cur.y = t.y; cur.w = t.w; cur.h = t.h; cur.text = t.text; cur.color = t.color;
      if (t.imageId !== undefined) cur.imageId = t.imageId; else delete cur.imageId;
      setFrame(b, cur, frameId); cur.version++; tx.shape(cur);
    } else {
      const s: Shape = { ...t, version: Math.max(t.version, b.dead.get(t.id) || 0) + 1 };
      insert(tx, s);
    }
  };
  for (const t of then.values()) if (t.type === "frame") put(t);          // frames first: the others point at them
  for (const t of then.values()) if (t.type !== "frame") put(t);
  const extra = [...b.shapes.values()].filter((s) => !then.has(s.id));
  for (const s of extra) if (s.type !== "frame") remove(tx, s);
  for (const s of extra) if (s.type === "frame") remove(tx, s);
  tx.commit();
  return { seq: b.seq };
}
const IMAGE_TYPES = new Set(["image/png", "image/jpeg"]);
const MAX_IMAGE = 2 * 1024 * 1024;
function readRaw(req: IncomingMessage, max: number): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = []; let size = 0, over = false;
    req.on("data", (c: Buffer) => { size += c.length; if (size > max) { over = true; chunks.length = 0; } else if (!over) chunks.push(c); });
    req.on("end", () => (over ? reject(new HttpError(413, "the image is larger than 2 MB")) : resolve(Buffer.concat(chunks))));
    req.on("error", () => reject(bad("request aborted")));
  });
}
function sendImage(req: IncomingMessage, res: ServerResponse, id: string) {
  const type = st.images.get(id); if (!type) throw new HttpError(404, "no such image");
  let bytes: Buffer; try { bytes = fs.readFileSync(st.imagePath(id)); } catch { throw new HttpError(404, "no such image"); }
  res.writeHead(200, { "content-type": type, "content-length": bytes.length, "cache-control": "public, max-age=31536000, immutable", "x-content-type-options": "nosniff", "content-security-policy": "default-src 'none'" });
  res.end(req.method === "HEAD" ? undefined : bytes);
}
function wholeParam(url: URL, name: string, min: number): number | null {
  const q = url.searchParams.get(name); if (q === null || q === "") return null;
  const n = Number(q); if (!Number.isInteger(n) || n < min) throw bad(`${name} must be a whole number`);
  return n;
}

const scrypt = (pw: string, salt: string) => new Promise<string>((ok, no) => crypto.scrypt(pw, salt, 32, (e, k) => (e ? no(e) : ok(k.toString("base64url")))));
const reserved = new Set<string>(["admin"]);
async function signup(body: any) {
  const { username, password } = body;
  if (typeof username !== "string" || !/^[a-z0-9_]{3,32}$/.test(username)) throw bad("username must be 3 to 32 of a-z, 0-9 and _");
  if (typeof password !== "string" || password.length < 8 || password.length > 1024) throw bad("password must be at least 8 characters");
  if (st.usersByName.has(username) || reserved.has(username)) throw new HttpError(409, "that username is taken");
  reserved.add(username);
  try {
    const salt = st.rid(12); const hash = await scrypt(password, salt);
    const u = st.addUser(username, salt, hash);
    return { token: st.newToken(u), user: { id: u.id, username } };
  } finally { reserved.delete(username); }
}
async function login(body: any) {
  const { username, password } = body;
  if (typeof username !== "string" || typeof password !== "string") throw bad("username and password are required");
  const u = st.usersByName.get(username);
  const hash = await scrypt(password.slice(0, 1024), u?.salt || "no-such-user");
  if (!u || !u.hash || !crypto.timingSafeEqual(Buffer.from(hash), Buffer.from(u.hash))) throw new HttpError(401, "wrong username or password");
  return { token: st.newToken(u), user: { id: u.id, username } };
}

// A large board's answer is kept for a moment, as bytes: many clients that open it at the same time (or while
// nothing changes) cost one serialization, not one each. The key is the board's seq, so it is never stale.
type Body = { seq: number; name: string; raw: Buffer; gz: Buffer | null; gzWait: ((z: Buffer | null) => void)[] | null; used: number };
const bodies = new Map<string, Body>();
setInterval(() => { const now = Date.now(); for (const [id, c] of bodies) if (now - c.used > 5000) bodies.delete(id); }, 2000).unref();
function sendBoard(req: IncomingMessage, res: ServerResponse, b: Board, at: number | null) {
  const m = st.boardMeta.get(b.id)!;
  if (at !== null && at > b.seq) throw new HttpError(404, "the board has not reached that change");
  const current = at === null || at === b.seq;
  let c = current ? bodies.get(b.id) : undefined;
  if (!c || c.seq !== b.seq || c.name !== m.name) {
    const shapes = current ? b.shapes : st.shapesAt(b, at as number);
    const raw = Buffer.from(`{"id":${JSON.stringify(m.id)},"name":${JSON.stringify(m.name)},"seq":${at ?? b.seq},"shapes":${JSON.stringify([...shapes.values()])}}`);
    c = { seq: b.seq, name: m.name, raw, gz: null, gzWait: null, used: 0 };
    if (current && raw.length > 65536) bodies.set(b.id, c);
  }
  c.used = Date.now();
  const head = { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" };
  const plain = () => { res.writeHead(200, { ...head, "content-length": c.raw.length }); res.end(c.raw); };
  if (c.raw.length <= 4096 || !/\bgzip\b/.test(String(req.headers["accept-encoding"] || ""))) return plain();
  const zipped = (z: Buffer | null) => { if (res.destroyed) return; if (!z) return plain(); res.writeHead(200, { ...head, "content-encoding": "gzip", "content-length": z.length, vary: "accept-encoding" }); res.end(z); };
  if (c.gz) return zipped(c.gz);
  if (c.gzWait) { c.gzWait.push(zipped); return; }
  const wait = (c.gzWait = [zipped]), entry = c;
  zlib.gzip(c.raw, { level: 1 }, (e, z) => { entry.gz = e ? null : z; entry.gzWait = null; for (const f of wait) f(e ? null : z); });
}

async function api(req: IncomingMessage, res: ServerResponse, url: URL) {
  const method = req.method || "GET";
  const parts = url.pathname.split("/").filter(Boolean).slice(1).map((p) => { try { return decodeURIComponent(p); } catch { throw bad("bad path"); } });
  const route = parts.join("/");
  if (route === "signup" || route === "login") {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    const body = await readBody(req);
    return route === "signup" ? json(res, 201, await signup(body)) : json(res, 200, await login(body));
  }
  if (parts[0] === "boards" && parts[2] === "images" && parts.length === 4 && (method === "GET" || method === "HEAD")) return sendImage(req, res, parts[3]);   // an <img> sends no token
  const auth = String(req.headers.authorization || ""); const tok = /^Bearer\s+(.+)$/i.exec(auth)?.[1]?.trim();
  let u: User | undefined;
  if (tok) {
    if (ADMIN_TOKEN && tok.length === ADMIN_TOKEN.length && crypto.timingSafeEqual(Buffer.from(tok), Buffer.from(ADMIN_TOKEN))) u = ADMIN; else u = st.userOfToken(tok);
  }
  if (!u) { req.resume(); throw new HttpError(401, "a valid bearer token is required"); }

  if (route === "me" && method === "GET") return json(res, 200, { user: { id: u.id, username: u.username } });
  if (route === "admin/users") {
    if (u !== ADMIN) { req.resume(); throw new HttpError(403, "admin only"); }
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    const body = await readBody(req);
    if (!Array.isArray(body.users) || body.users.length > 1000) throw bad("users must be an array of at most 1,000");
    for (const x of body.users) if (!x || typeof x.username !== "string" || !x.username || x.username.length > 64 || typeof x.token !== "string" || x.token.length < 1 || x.token.length > 256) throw bad("each user needs a username and a token");
    return json(res, 201, { created: st.addBulkUsers(body.users.filter((x: any) => x.username !== "admin" && x.token !== ADMIN_TOKEN)) });
  }
  if (parts[0] !== "boards") throw new HttpError(404, "not found");
  if (parts.length === 1) {
    if (method === "GET") return json(res, 200, { boards: st.boardsOf(u.id).map((m) => ({ id: m.id, name: m.name })) });
    if (method === "POST") {
      const body = await readBody(req);
      if (typeof body.name !== "string" || body.name.length < 1 || [...body.name].length > 100) throw bad("name must be 1 to 100 characters");
      const m = st.createBoard(body.name, u.id); return json(res, 201, { id: m.id, name: m.name });
    }
    throw new HttpError(405, "method not allowed");
  }
  if (parts[2] === "images" && parts.length === 3) {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    if (!st.boardMeta.has(parts[1])) { req.resume(); throw new HttpError(404, "no such board"); }
    const type = String(req.headers["content-type"] || "").split(";")[0].trim().toLowerCase();
    if (!IMAGE_TYPES.has(type)) { req.resume(); throw new HttpError(415, "an image must be image/png or image/jpeg"); }
    const bytes = await readRaw(req, MAX_IMAGE);
    if (!bytes.length) throw bad("the image is empty");
    const imageId = st.addImage(type, bytes);
    return json(res, 201, { imageId, url: `/api/boards/${encodeURIComponent(parts[1])}/images/${imageId}` });
  }
  const body = method === "POST" || method === "PATCH" || method === "PUT" ? await readBody(req) : undefined;
  // from here on everything is synchronous: one request's changes are never interleaved with another's
  const b = st.getBoard(parts[1]); if (!b) throw new HttpError(404, "no such board");
  const sub = parts.slice(2).join("/");
  if (sub === "") { if (method !== "GET") throw new HttpError(405, "method not allowed"); return sendBoard(req, res, b, wholeParam(url, "at", 0)); }
  if (sub === "comments") {
    if (method !== "GET") throw new HttpError(405, "method not allowed");
    return json(res, 200, { comments: b.comments });
  }
  if (sub === "history") {
    if (method !== "GET") throw new HttpError(405, "method not allowed");
    const limit = Math.min(500, wholeParam(url, "limit", 0) ?? 50);
    return json(res, 200, { changes: st.history(b, limit, wholeParam(url, "before", 0)) });
  }
  if (sub === "restore") {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    return json(res, 200, restore(b, u, body));
  }
  if (parts[2] === "shapes" && parts[4] === "comments" && parts.length === 5) {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    if (!b.shapes.has(parts[3])) throw new HttpError(404, "no such shape");
    if (typeof body.text !== "string" || body.text.length < 1 || !textOk(body.text)) throw bad("text must be 1 to 2,000 characters");
    return json(res, 201, st.addComment(b, u, parts[3], body.text));
  }
  if (sub === "events") {
    if (method !== "GET") throw new HttpError(405, "method not allowed");
    let since: number | null = null;
    const q = url.searchParams.get("since");
    if (q !== null && q !== "") { since = Number(q); if (!Number.isInteger(since) || since < 0) throw bad("since must be a whole number"); }
    res.writeHead(200, { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-cache, no-transform", connection: "keep-alive", "x-accel-buffering": "no" });
    req.socket.setNoDelay(true);
    return st.subscribe(b, res, u.id, since);
  }
  if (sub === "cursor") {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    if (!num(body.x) || !num(body.y)) throw bad("x and y must be finite numbers");
    st.sendCursor(b, u, body.x, body.y); res.writeHead(204); return res.end();
  }
  if (sub === "shapes") {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    const r = createShape(b, u, body, req.headers["x-op-once"] !== undefined); return json(res, r.status, r.shape);
  }
  if (sub === "shapes/bulk") {
    if (method !== "POST") throw new HttpError(405, "method not allowed");
    return json(res, 201, bulkCreate(b, u, body));
  }
  if (parts[2] === "shapes" && parts.length === 4) {
    if (method === "PATCH") return json(res, 200, patchShape(b, u, parts[3], body, req.headers["x-op-once"] !== undefined));
    if (method === "DELETE") { deleteShape(b, u, parts[3]); res.writeHead(204); return res.end(); }
    throw new HttpError(405, "method not allowed");
  }
  throw new HttpError(404, "not found");
}

// ---------- server ----------
// Start: Next.js is made ready first; then the instance that is running (if any) is asked to stop and this one
// waits until it is gone; only then is the data read and the port opened. So there is never more than one
// process that changes the data, and the time without a server is the time the old one needs to stop.
let nextHandler: ((req: IncomingMessage, res: ServerResponse) => Promise<void>) | null = null;
let stopping = false, active = 0;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const alive = (pid: number) => { try { process.kill(pid, 0); return true; } catch (e: any) { return e && e.code === "EPERM"; } };

const server = http.createServer((req, res) => {
  const raw = req.url || "/";
  if (raw === "/healthz" || raw.startsWith("/healthz?")) return json(res, 200, { ok: true, build: BUILD, pid: process.pid });
  if (raw.startsWith("/api/") || raw === "/api") {
    let url: URL;
    try { url = new URL(raw, "http://x"); } catch { return json(res, 400, { error: "bad url" }); }
    active++; res.once("close", () => { active--; });
    api(req, res, url).catch((e) => {
      if (res.headersSent) { res.destroy(); return; }
      if (e instanceof HttpError) return json(res, e.status, { error: e.message, ...(e.extra || {}) });
      console.error("unexpected error", req.method, raw, e);
      json(res, 503, { error: "the request could not be handled; try again" });
    });
    return;
  }
  nextHandler!(req, res).catch((e) => { console.error(e); if (!res.headersSent) { res.statusCode = 503; res.end("error"); } else res.destroy(); });
});
server.keepAliveTimeout = 75000;
server.headersTimeout = 80000;
server.requestTimeout = 0;

/** Stops: no new connections, the requests already here are answered, the streams end, then the process exits. */
async function stop() {
  if (stopping) return; stopping = true;
  try { server.close(); } catch {}
  st.endStreams();
  const end = Date.now() + 3000;
  for (;;) {
    st.endStreams(); server.closeIdleConnections();
    if (active <= 0 || Date.now() > end) break;
    await sleep(5);
  }
  try { st.shutdown(false); } catch {}
  try { if (fs.readFileSync(PID_FILE, "utf8").trim() === String(process.pid)) fs.unlinkSync(PID_FILE); } catch {}
  process.exit(0);
}
process.on("SIGTERM", stop); process.on("SIGINT", stop);
process.on("uncaughtException", (e) => console.error("uncaught", e));
process.on("unhandledRejection", (e) => console.error("unhandled", e));

async function replaceOld() {
  const pids = new Set<number>();
  try { const p = +fs.readFileSync(PID_FILE, "utf8").trim(); if (p > 1 && p !== process.pid) pids.add(p); } catch {}
  const env = +(process.env.CANVAS_REPLACE_PID || 0); if (env > 1 && env !== process.pid) pids.add(env);
  for (const pid of pids) {
    if (!alive(pid)) continue;
    // only a canvas server is told to stop: a pid file can outlive its process and the number be used again
    try { if (!fs.readFileSync(`/proc/${pid}/cmdline`, "utf8").includes("dist/index.js")) continue; } catch { continue; }
    try { process.kill(pid, "SIGTERM"); } catch {}
    const t0 = Date.now(); let killed = false;
    while (alive(pid)) {
      if (!killed && Date.now() - t0 > 8000) { try { process.kill(pid, "SIGKILL"); } catch {} killed = true; }
      if (Date.now() - t0 > 12000) break;
      await sleep(5);
    }
  }
}
async function main() {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const next = require("next");
  const app = next({ dev: false, dir: APP_DIR, hostname: "0.0.0.0", port: PORT });
  await app.prepare();
  nextHandler = app.getRequestHandler();
  fs.mkdirSync(st.DATA_DIR, { recursive: true });
  await replaceOld();
  st.init();
  for (let i = 0; ; i++) {
    try {
      await new Promise<void>((ok, no) => { const err = (e: Error) => no(e); server.once("error", err); server.listen(PORT, "0.0.0.0", () => { server.off("error", err); ok(); }); });
      break;
    } catch (e: any) {
      if (e && e.code === "EADDRINUSE" && i < 1000) { await sleep(10); continue; }
      throw e;
    }
  }
  fs.writeFileSync(PID_FILE, String(process.pid));
  console.log(`canvas ${BUILD} (pid ${process.pid}) listening on ${PORT}, data in ${st.DATA_DIR}`);
}
main().catch((e) => { console.error("could not start", e); process.exit(1); });
