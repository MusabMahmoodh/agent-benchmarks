// Board state, persistence and live fan-out.
//
// Everything lives in this one process. A board's content is changed only inside synchronous functions
// (JavaScript runs them one at a time), so the server's order of changes is a total order per board.
// Each change is appended to the board's log file with a synchronous write *before* the request is
// answered or the event is sent, so an acknowledged change survives the process being killed.
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import type { ServerResponse } from "node:http";

export const DATA_DIR = process.env.CANVAS_DATA || path.join(process.cwd(), "data");
const BOARD_DIR = path.join(DATA_DIR, "boards");
const META_LOG = path.join(DATA_DIR, "meta.log");

export const TYPES = new Set(["rect", "ellipse", "sticky", "line", "frame", "image"]);
export type Shape = { id: string; type: string; x: number; y: number; w: number; h: number; text: string; color: string; frameId: string | null; version: number; imageId?: string };
export type Comment = { id: string; shapeId: string; text: string; author: { id: string; username: string }; createdAt: string };
export type Change = { seq: number; kind: string; shapeId: string; by: string; at: string };
export type User = { id: string; username: string; salt?: string; hash?: string };
type BoardMeta = { id: string; name: string; owner: string };
export type Sub = { res: ServerResponse; userId: string; pending: string[] | null };
export type Board = {
  id: string; seq: number; shapes: Map<string, Shape>;
  children: Map<string, Set<string>>;          // frame id -> ids of the shapes in it
  subs: Set<Sub>;
  tail: string[]; tailStart: number;           // the last changes as event JSON; tail[0] is change `tailStart`
  index: [number, number][];                   // [seq, byte offset of the line after it], sparse, from [0, 0]
  comments: Comment[];                         // oldest first
  dead: Map<string, number>;                   // deleted shape id -> the highest version it ever had
  ops: Map<string, number>;                    // the opIds of the last changes -> seq: a request sent again is not applied again
  ckpts: number[];                             // seqs of the checkpoints kept on disk (old snapshots), ascending
  fd: number; logSize: number; snapSeq: number; lastUsed: number;
};

const TAIL_MAX = 1024;
const SNAP_EVERY = 5000;
const INDEX_EVERY = 256;
const OPS_MAX = 4096;
const IMAGE_DIR = path.join(DATA_DIR, "images");
export const images = new Map<string, string>();       // image id -> content type
const MAX_BUFFERED = 16 * 1024 * 1024;

export const users = new Map<string, User>();          // by id
export const usersByName = new Map<string, User>();
const tokens = new Map<string, string>();              // sha256(token) -> user id
export const boardMeta = new Map<string, BoardMeta>();
const boardsByOwner = new Map<string, BoardMeta[]>();
const loaded = new Map<string, Board>();
let metaFd = -1;

export const rid = (n = 12) => crypto.randomBytes(n).toString("base64url");
const sha = (s: string) => crypto.createHash("sha256").update(s).digest("base64url");

// ---------- startup ----------
function readLines(file: string): string[] {
  let buf: Buffer;
  try { buf = fs.readFileSync(file); } catch { return []; }
  const end = buf.lastIndexOf(10);
  if (end + 1 !== buf.length) fs.truncateSync(file, end + 1);       // a torn last line: drop it
  if (end < 0) return [];
  return buf.toString("utf8", 0, end).split("\n");
}

export function init() {
  fs.mkdirSync(BOARD_DIR, { recursive: true }); fs.mkdirSync(IMAGE_DIR, { recursive: true });
  for (const line of readLines(META_LOG)) {
    if (!line) continue;
    let r: any; try { r = JSON.parse(line); } catch { continue; }
    if (r.t === "user") { const u: User = { id: r.id, username: r.username, salt: r.salt, hash: r.hash }; users.set(u.id, u); usersByName.set(u.username, u); }
    else if (r.t === "token") tokens.set(r.h, r.u);
    else if (r.t === "board") addBoardMeta({ id: r.id, name: r.name, owner: r.owner });
    else if (r.t === "image") images.set(r.id, r.type);
  }
  metaFd = fs.openSync(META_LOG, "a");
  setInterval(housekeeping, 30000).unref();
  setInterval(heartbeat, 10000).unref();
}
function addBoardMeta(m: BoardMeta) {
  boardMeta.set(m.id, m);
  let l = boardsByOwner.get(m.owner); if (!l) boardsByOwner.set(m.owner, (l = [])); l.push(m);
}
const meta = (records: object[]) => { if (records.length) fs.writeSync(metaFd, records.map((r) => JSON.stringify(r) + "\n").join("")); };

// ---------- users ----------
export function addUser(username: string, salt?: string, hash?: string): User {
  const u: User = { id: "u_" + rid(9), username, salt, hash };
  users.set(u.id, u); usersByName.set(username, u);
  meta([{ t: "user", id: u.id, username, salt, hash }]);
  return u;
}
export function newToken(u: User): string {
  const token = rid(24); const h = sha(token);
  tokens.set(h, u.id); meta([{ t: "token", h, u: u.id }]);
  return token;
}
export function userOfToken(token: string): User | undefined { const id = tokens.get(sha(token)); return id ? users.get(id) : undefined; }
export function addBulkUsers(list: { username: string; token: string }[]): number {
  const recs: object[] = []; let created = 0;
  for (const { username, token } of list) {
    const h = sha(token);
    if (usersByName.has(username) || tokens.has(h)) continue;
    const u: User = { id: "u_" + rid(9), username };
    users.set(u.id, u); usersByName.set(username, u); tokens.set(h, u.id);
    recs.push({ t: "user", id: u.id, username }, { t: "token", h, u: u.id }); created++;
  }
  meta(recs);
  return created;
}

// ---------- boards ----------
export function createBoard(name: string, owner: string): BoardMeta {
  const m = { id: rid(9), name, owner };
  addBoardMeta(m); meta([{ t: "board", ...m }]);
  return m;
}
export const boardsOf = (owner: string) => boardsByOwner.get(owner) || [];

const logPath = (id: string) => path.join(BOARD_DIR, id + ".log");
const snapPath = (id: string) => path.join(BOARD_DIR, id + ".snap");
const ckptPath = (id: string, seq: number) => path.join(BOARD_DIR, `${id}.ck${seq}`);

// ---------- images ----------
export function addImage(type: string, bytes: Buffer): string {
  const id = "i_" + rid(12);
  fs.writeFileSync(path.join(IMAGE_DIR, id), bytes);
  images.set(id, type); meta([{ t: "image", id, type }]);
  return id;
}
export const imagePath = (id: string) => path.join(IMAGE_DIR, id);

function applyEvent(b: Board, ev: any) {
  if (ev.kind === "shape") {
    const s: Shape = ev.shape; const old = b.shapes.get(s.id);
    if (old) { unlink(b, old); b.shapes.set(s.id, s); link(b, s); }
    else { b.shapes.set(s.id, s); link(b, s); }
  } else if (ev.kind === "delete") {
    const old = b.shapes.get(ev.id);
    if (old) { unlink(b, old); b.shapes.delete(ev.id); b.children.delete(ev.id); noteDead(b, old); dropComments(b, ev.id); }
  } else if (ev.kind === "comment") { if (ev.comment && b.shapes.has(ev.comment.shapeId)) b.comments.push(ev.comment); }
}
export function noteDead(b: Board, s: Shape) { const d = b.dead.get(s.id); if (d === undefined || d < s.version) b.dead.set(s.id, s.version); }
export function dropComments(b: Board, shapeId: string) {
  if (!b.comments.length) return;
  let any = false; for (const c of b.comments) if (c.shapeId === shapeId) { any = true; break; }
  if (any) b.comments = b.comments.filter((c) => c.shapeId !== shapeId);
}
function link(b: Board, s: Shape) { if (s.frameId) { let c = b.children.get(s.frameId); if (!c) b.children.set(s.frameId, (c = new Set())); c.add(s.id); } }
function unlink(b: Board, s: Shape) { if (s.frameId) { const c = b.children.get(s.frameId); if (c) { c.delete(s.id); if (!c.size) b.children.delete(s.frameId); } } }

/** The board, read from its snapshot and log when it is not in memory. */
export function getBoard(id: string): Board | undefined {
  let b = loaded.get(id);
  if (b) { b.lastUsed = Date.now(); return b; }
  if (!boardMeta.has(id)) return undefined;
  b = { id, seq: 0, shapes: new Map(), children: new Map(), subs: new Set(), tail: [], tailStart: 1, index: [[0, 0]], comments: [], dead: new Map(), ops: new Map(), ckpts: [], fd: -1, logSize: 0, snapSeq: 0, lastUsed: Date.now() };
  const file = logPath(id);
  let size = 0; try { size = fs.statSync(file).size; } catch {}
  let from = 0;
  if (size) {
    try {
      const snap = JSON.parse(fs.readFileSync(snapPath(id), "utf8"));
      // a snapshot from before the history index existed has no `index`: the log is then read from its start
      if (snap && snap.offset <= size && Array.isArray(snap.shapes) && Array.isArray(snap.index)) {
        for (const s of snap.shapes) { b.shapes.set(s.id, s); link(b, s); }
        b.comments = snap.comments || []; b.dead = new Map(snap.dead || []); b.ops = new Map(snap.ops || []); b.ckpts = snap.ckpts || [];
        b.index = snap.index; if (b.index[b.index.length - 1][0] !== snap.seq) b.index.push([snap.seq, snap.offset]);
        b.seq = b.snapSeq = snap.seq; from = snap.offset; b.tailStart = snap.seq + 1;
      }
    } catch {}
    const buf = Buffer.alloc(size - from);
    const rfd = fs.openSync(file, "r"); fs.readSync(rfd, buf, 0, buf.length, from); fs.closeSync(rfd);
    let pos = 0;
    for (;;) {
      const nl = buf.indexOf(10, pos); if (nl < 0) break;
      const line = buf.toString("utf8", pos, nl); pos = nl + 1;
      let ev: any; try { ev = JSON.parse(line); } catch { continue; }
      applyEvent(b, ev); if (ev.kind === "comment") continue;
      b.seq = ev.seq; b.tail.push(line); if (typeof ev.opId === "string") noteOp(b, ev.opId, ev.seq);
      if (b.seq % INDEX_EVERY === 0) b.index.push([b.seq, from + pos]);
    }
    if (from + pos !== size) fs.truncateSync(file, from + pos);     // a torn last line
    size = from + pos;
    trimTail(b);
  }
  b.logSize = size;
  b.fd = fs.openSync(file, "a");
  loaded.set(id, b);
  if (b.seq - b.snapSeq >= snapEvery(b)) { try { snapshot(b); } catch {} }
  return b;
}
export function noteOp(b: Board, opId: string, seq: number) {
  b.ops.set(opId, seq);
  if (b.ops.size > OPS_MAX * 2) { let n = b.ops.size - OPS_MAX; for (const k of b.ops.keys()) { if (n-- <= 0) break; b.ops.delete(k); } }
}
function trimTail(b: Board) { if (b.tail.length > TAIL_MAX * 2) { const cut = b.tail.length - TAIL_MAX; b.tail = b.tail.slice(cut); b.tailStart += cut; } }

// a large board is written out less often: a snapshot costs time in proportion to the board
const snapEvery = (b: Board) => Math.max(SNAP_EVERY, b.shapes.size);
function snapshot(b: Board) {
  if (b.snapSeq === b.seq) return;
  const tmp = snapPath(b.id) + ".tmp";
  // the snapshot being replaced stays on disk as a checkpoint, so an old state of the board is rebuilt from
  // the nearest checkpoint before it and not from the start of the log
  let ck = 0;
  if (b.snapSeq > 0) { try { fs.renameSync(snapPath(b.id), ckptPath(b.id, b.snapSeq)); ck = b.snapSeq; } catch {} }
  if (ck) b.ckpts.push(ck);
  if (b.index[b.index.length - 1][0] !== b.seq) b.index.push([b.seq, b.logSize]);
  fs.writeFileSync(tmp, JSON.stringify({ seq: b.seq, offset: b.logSize, shapes: [...b.shapes.values()], comments: b.comments, dead: [...b.dead], ops: [...b.ops].slice(-OPS_MAX), ckpts: b.ckpts, index: b.index }));
  fs.renameSync(tmp, snapPath(b.id)); b.snapSeq = b.seq;
}
function housekeeping() {
  const now = Date.now();
  for (const b of loaded.values()) {
    if (b.subs.size || now - b.lastUsed < 5 * 60000) continue;
    try { if (b.seq - b.snapSeq >= 1000) snapshot(b); fs.closeSync(b.fd); } catch {}
    loaded.delete(b.id);
  }
  try { fs.fsync(metaFd, () => {}); } catch {}
}
/** Ends every event stream (the clients reconnect, with ?since, to whoever listens next). */
export function endStreams() {
  for (const b of loaded.values()) { for (const sub of b.subs) { try { sub.res.end(); } catch {} } b.subs.clear(); }
}
/** Before the process ends. Every change is already in the log files (written before it was answered). */
export function shutdown(sync: boolean) {
  if (sync) for (const b of loaded.values()) { try { fs.fsyncSync(b.fd); } catch {} }
  try { fs.fsyncSync(metaFd); } catch {}
}

// ---------- changes ----------
/** Collects the changes one request makes, then stores and sends them together, in order. */
export class Tx {
  private lines: string[] = [];
  constructor(public b: Board, private by: string, private opId?: string) {}
  private tailEnd() { return `,"by":${JSON.stringify(this.by)}${this.opId !== undefined ? `,"opId":${JSON.stringify(this.opId)}` : ""},"at":${Date.now()}}`; }
  shape(s: Shape) { this.lines.push(`{"kind":"shape","seq":${++this.b.seq},"shape":${JSON.stringify(s)}${this.tailEnd()}`); }
  del(id: string) { this.lines.push(`{"kind":"delete","seq":${++this.b.seq},"id":${JSON.stringify(id)}${this.tailEnd()}`); }
  commit() {
    const b = this.b, lines = this.lines; if (!lines.length) return;
    const data = lines.join("\n") + "\n";
    fs.writeSync(b.fd, data);                                       // on disk (page cache) before anyone hears of it
    let seq = b.seq - lines.length, off = b.logSize;
    for (const l of lines) { seq++; off += Buffer.byteLength(l) + 1; if (seq % INDEX_EVERY === 0 && b.index[b.index.length - 1][0] < seq) b.index.push([seq, off]); b.tail.push(l); }
    b.logSize = off; trimTail(b);
    if (b.subs.size) send(b, lines.length === 1 ? `data: ${lines[0]}\n\n` : lines.map((l) => `data: ${l}\n\n`).join(""), null);
    if (this.opId !== undefined) noteOp(b, this.opId, b.seq);
    if (b.seq - b.snapSeq >= snapEvery(b)) { try { snapshot(b); } catch {} }
  }
}

// ---------- comments ----------
export function addComment(b: Board, u: User, shapeId: string, text: string): Comment {
  const c: Comment = { id: "c_" + rid(12), shapeId, text, author: { id: u.id, username: u.username }, createdAt: new Date().toISOString() };
  const json = JSON.stringify(c), line = `{"kind":"comment","comment":${json}}`;
  fs.writeSync(b.fd, line + "\n"); b.logSize += Buffer.byteLength(line) + 1;
  b.comments.push(c);
  if (b.subs.size) send(b, `data: ${line}\n\n`, null);
  return c;
}

// ---------- history ----------
/** The byte range of the log that holds the changes lo+1 .. hi. */
function logRange(b: Board, lo: number, hi: number): [number, number] {
  let start = 0, end = b.logSize;
  for (const [q, off] of b.index) { if (q <= lo) start = off; if (q >= hi) { end = off; break; } }
  return [start, end];
}
function readLog(b: Board, start: number, end: number): string[] {
  if (end <= start) return [];
  const buf = Buffer.allocUnsafe(end - start);
  const fd = fs.openSync(logPath(b.id), "r");
  try { fs.readSync(fd, buf, 0, buf.length, start); } finally { fs.closeSync(fd); }
  return buf.toString("utf8").split("\n");
}
const SEQ_RE = /^\{"kind":"[a-z]+","seq":(\d+)/;
/** The changes hi, hi-1, ... down to hi-limit+1, newest first. */
export function history(b: Board, limit: number, before: number | null): Change[] {
  const hi = before === null ? b.seq : Math.min(b.seq, before - 1), lo = Math.max(0, hi - limit);
  if (hi <= lo) return [];
  let lines: string[];
  if (lo + 1 >= b.tailStart) lines = b.tail.slice(lo + 1 - b.tailStart, hi + 1 - b.tailStart);
  else { const [s, e] = logRange(b, lo, hi); lines = readLog(b, s, e); }
  const out: Change[] = [];
  for (const l of lines) {
    const m = SEQ_RE.exec(l); if (!m) continue;
    const q = +m[1]; if (q <= lo || q > hi) continue;
    let ev: any; try { ev = JSON.parse(l); } catch { continue; }
    out.push({ seq: q, kind: ev.kind, shapeId: ev.kind === "delete" ? ev.id : ev.shape.id, by: ev.by, at: new Date(ev.at || 0).toISOString() });
  }
  return out.reverse();
}
/** The board's shapes right after change `seq` (0 <= seq <= b.seq). The current shapes themselves when seq is the last change. */
export function shapesAt(b: Board, seq: number): Map<string, Shape> {
  if (seq === b.seq) return b.shapes;
  const shapes = new Map<string, Shape>();
  if (seq === 0) return shapes;
  let from = 0, start = 0;
  const cands = b.snapSeq <= seq ? [...b.ckpts, b.snapSeq] : b.ckpts;
  for (let i = cands.length - 1; i >= 0; i--) {
    const q = cands[i]; if (q > seq || q <= 0) continue;
    try {
      const snap = JSON.parse(fs.readFileSync(q === b.snapSeq ? snapPath(b.id) : ckptPath(b.id, q), "utf8"));
      if (snap.seq !== q || !Array.isArray(snap.shapes)) continue;
      for (const s of snap.shapes) shapes.set(s.id, s);
      from = q; start = snap.offset; break;
    } catch { /* a missing checkpoint: try an older one, or the start of the log */ }
  }
  if (from === seq) return shapes;
  const [, end] = logRange(b, from, seq);
  for (const l of readLog(b, start, end)) {
    const m = SEQ_RE.exec(l); if (!m) continue;
    const q = +m[1]; if (q <= from) continue; if (q > seq) break;
    let ev: any; try { ev = JSON.parse(l); } catch { continue; }
    if (ev.kind === "shape") shapes.set(ev.shape.id, ev.shape); else if (ev.kind === "delete") shapes.delete(ev.id);
  }
  return shapes;
}

// ---------- streams ----------
function send(b: Board, chunk: string, exceptUser: string | null) {
  for (const sub of b.subs) {
    if (exceptUser !== null && sub.userId === exceptUser) continue;
    if (sub.pending) { sub.pending.push(chunk); continue; }
    sub.res.write(chunk);
    if (sub.res.writableLength > MAX_BUFFERED) { b.subs.delete(sub); sub.res.destroy(); }   // a client that does not read: it will reconnect with ?since
  }
}
export function sendCursor(b: Board, u: User, x: number, y: number) {
  if (b.subs.size) send(b, `data: ${JSON.stringify({ kind: "cursor", userId: u.id, username: u.username, x, y })}\n\n`, u.id);
}
function heartbeat() { for (const b of loaded.values()) for (const sub of b.subs) if (!sub.pending) sub.res.write(": ping\n\n"); }

/** Opens a stream: hello, then the changes after `since` (when given), then live. */
export function subscribe(b: Board, res: ServerResponse, userId: string, since: number | null) {
  const sub: Sub = { res, userId, pending: null };
  const S = b.seq;
  res.write(`data: {"kind":"hello","seq":${S}}\n\n`);
  b.subs.add(sub);
  res.on("close", () => { b.subs.delete(sub); b.lastUsed = Date.now(); });
  if (since === null || since >= S) return;
  if (since >= b.tailStart - 1) {                                    // the missed changes are in memory
    let out = "";
    for (let i = since + 1 - b.tailStart; i < b.tail.length; i++) { out += `data: ${b.tail[i]}\n\n`; if (out.length > 65536) { res.write(out); out = ""; } }
    if (out) res.write(out);
    return;
  }
  // older than the tail: read them from the log file; changes made meanwhile wait in `pending`
  sub.pending = [];
  let start = 0; for (const [q, off] of b.index) { if (q <= since) start = off; else break; }
  const end = b.logSize;
  const finish = () => { const p = sub.pending; sub.pending = null; if (p && !res.destroyed) for (const c of p) res.write(c); };
  if (end <= start) return finish();
  const rs = fs.createReadStream(logPath(b.id), { start, end: end - 1, highWaterMark: 256 * 1024 });
  let rest = "";
  rs.setEncoding("utf8");
  rs.on("data", (chunk) => {
    const text = rest + chunk; const lines = text.split("\n"); rest = lines.pop() as string;
    let out = "";
    for (const l of lines) { const m = /^\{"kind":"[a-z]+","seq":(\d+)/.exec(l); if (m && +m[1] > since && +m[1] <= S) out += `data: ${l}\n\n`; }
    if (out && !res.write(out)) { rs.pause(); res.once("drain", () => rs.resume()); }
  });
  rs.on("end", finish);
  rs.on("error", () => { sub.pending = null; b.subs.delete(sub); res.destroy(); });
  res.on("close", () => rs.destroy());
}
