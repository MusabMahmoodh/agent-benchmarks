// The browser's copy of one board.
//
// `shapes` is what the server has said (the board load, then the event stream in seq order, plus the
// answers to this client's own requests when they are newer). The user's own edits that the server has
// not answered yet sit in `queue` and are drawn on top (`view()`), so the page shows them at once; they
// are sent one at a time, in order, and retried until the server answers.
//
// Offline (no network, or no server) nothing else changes: the edits go on collecting in `queue`, which is
// also kept in sessionStorage so that it survives the page reloading itself onto a new build. Every queued
// edit carries an opId; when one is sent again because its answer never came, the server sees the opId and
// does not apply it a second time.
import { api, newId, BUILD_ID } from "./client";

export type Shape = { id: string; type: string; x: number; y: number; w: number; h: number; text: string; color: string; frameId: string | null; version: number; imageId?: string };
export type Comment = { id: string; shapeId: string; text: string; author: { id: string; username: string }; createdAt: string };
export type Change = { seq: number; kind: string; shapeId: string; by: string; at: string };
export type Cursor = { userId: string; username: string; x: number; y: number; t: number };
type Op =
  | { opId: string; kind: "create"; id: string; shape: Shape }
  | { opId: string; kind: "patch"; id: string; fields: Partial<Shape> }
  | { opId: string; kind: "delete"; id: string };

export class BoardStore {
  shapes = new Map<string, Shape>();
  seq = 0;
  name = "";
  loaded = false;
  online = false;
  error = "";
  cursors = new Map<string, Cursor>();
  queue: Op[] = [];
  comments: Comment[] = [];                  // every comment on the board, oldest first
  private gone = new Set<string>();          // ids the stream said were deleted
  private listeners = new Set<() => void>();
  private closed = false;
  private raf = 0;
  private abort: AbortController | null = null;
  private sending = false;
  private lastData = 0;
  private timers: ReturnType<typeof setInterval>[] = [];
  private viewCache: Shape[] | null = null;

  private qKey: string;
  private newBuildAt = 0;                    // when the server was first seen to run another build than this page
  private lastInput = 0; private buttonDown = false;
  private unlisten: (() => void)[] = [];

  constructor(public boardId: string, private token: string, private onUnauthorized: () => void, userId = "") {
    this.qKey = `canvas.queue.${boardId}.${userId}`;
    try { const q = JSON.parse(sessionStorage.getItem(this.qKey) || "[]"); if (Array.isArray(q)) this.queue = q.filter((o) => o && o.opId && o.id && o.kind); } catch {}
  }
  /** The queue as it is now, written where a reload of the page finds it. */
  private save() { try { if (this.queue.length) sessionStorage.setItem(this.qKey, JSON.stringify(this.queue)); else sessionStorage.removeItem(this.qKey); } catch {} }

  subscribe(fn: () => void) { this.listeners.add(fn); return () => { this.listeners.delete(fn); }; }
  private changed() {
    this.viewCache = null;
    if (this.raf || this.closed) return;
    const fire = () => { this.raf = 0; for (const l of this.listeners) l(); };
    this.raf = typeof document !== "undefined" && document.visibilityState === "visible" ? requestAnimationFrame(fire) : (setTimeout(fire, 30) as unknown as number);
  }
  setError(msg: string) { this.error = msg; this.changed(); if (msg) setTimeout(() => { if (this.error === msg) { this.error = ""; this.changed(); } }, 6000); }

  // ---------- loading and the stream ----------
  start() {
    this.run();
    this.timers.push(setInterval(() => {
      const now = Date.now(); let any = false;
      for (const [k, c] of this.cursors) if (now - c.t > 30000) { this.cursors.delete(k); any = true; }
      if (any) this.changed();
      if (this.abort && this.lastData && now - this.lastData > 25000) this.abort.abort();      // a silent stream: reconnect
      if (this.online) this.checkBuild();
    }, 5000));
    this.timers.push(setInterval(() => this.maybeReload(), 500));
    const on = (t: string, f: (e: Event) => void) => { window.addEventListener(t, f, true); this.unlisten.push(() => window.removeEventListener(t, f, true)); };
    on("offline", () => { this.setOnline(false); this.abort?.abort(); });                    // the browser knows the network is gone
    on("online", () => { this.wake?.(); });
    const input = (e: Event) => { this.lastInput = Date.now(); if (e.type === "mousedown") this.buttonDown = true; else if (e.type === "mouseup") this.buttonDown = false; };
    for (const t of ["mousedown", "mouseup", "mousemove", "keydown", "input", "wheel"]) on(t, input);
    on("pagehide", () => this.save());
    if (this.queue.length) this.changed();
  }
  stop() { this.closed = true; this.abort?.abort(); for (const t of this.timers) clearInterval(t); for (const u of this.unlisten) u(); this.save(); }

  // ---------- a new build ----------
  /** Asks the server which build it runs. Another one than this page's: the page will move to it (maybeReload). */
  private checking = false;
  private async checkBuild() {
    if (this.checking || this.closed) return; this.checking = true;
    try {
      const r = await api("GET", "/healthz", undefined, "", 5000);
      const b = r.status === 200 && r.json && typeof r.json.build === "string" ? r.json.build : null;
      if (b === null) return;
      if (b !== BUILD_ID) { if (!this.newBuildAt) this.newBuildAt = Date.now(); } else this.newBuildAt = 0;
    } finally { this.checking = false; }
  }
  /** Reloads the page onto the new build: not in the middle of what the user is doing, but within 20 seconds anyway. The queue is kept. */
  private reloading = false;
  private maybeReload() {
    if (!this.newBuildAt || this.reloading || this.closed) return;
    const now = Date.now(), since = now - this.newBuildAt;
    if (since < 4000) return;
    const idle = !this.buttonDown && now - this.lastInput >= 3000;
    if (!idle && since < 20000) return;
    this.reloading = true;
    // only when the new server really answers: a reload into nothing would lose the page
    api("GET", "/healthz", undefined, "", 4000).then((r) => {
      if (this.closed) return;
      if (r.status !== 200 || !r.json || r.json.build === BUILD_ID) { this.reloading = false; if (r.status === 200 && r.json) this.newBuildAt = 0; return; }
      this.save();
      window.location.reload();
    });
  }

  private async load(): Promise<boolean> {
    const r = await api("GET", `/api/boards/${this.boardId}`, undefined, this.token, 60000);
    if (this.closed) return false;
    if (r.status === 401) { this.onUnauthorized(); return false; }
    if (r.status === 404) { this.error = "This board does not exist."; this.changed(); this.closed = true; return false; }
    if (r.status !== 200 || !r.json) return false;
    if (this.loaded && r.json.seq < this.seq) return true;                  // older than what the stream already gave
    const m = new Map<string, Shape>(); for (const s of r.json.shapes as Shape[]) m.set(s.id, s);
    for (const id of this.shapes.keys()) if (!m.has(id)) this.gone.add(id);
    this.shapes = m; this.seq = r.json.seq; this.name = r.json.name; this.loaded = true;
    this.changed();
    return true;
  }
  /** Comments have no seq, so they are read again whenever the stream (re)starts. */
  private async loadComments() {
    const r = await api("GET", `/api/boards/${this.boardId}/comments`, undefined, this.token);
    if (r.status !== 200 || !r.json || this.closed) return;
    const m = new Map<string, Comment>(); for (const c of r.json.comments as Comment[]) m.set(c.id, c);
    for (const c of this.comments) if (!m.has(c.id) && this.fresh.has(c.id)) m.set(c.id, c);      // arrived on the stream while the list was on its way
    this.fresh.clear();
    this.comments = [...m.values()].sort((a, b) => (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0));
    this.changed();
  }
  private fresh = new Set<string>();
  private addComment(c: Comment) {
    if (!c || !c.id || this.comments.some((x) => x.id === c.id)) return;
    this.comments = [...this.comments, c]; this.fresh.add(c.id); this.changed();
  }
  /** Adds a comment to a shape; the error text when the server refused it. */
  async comment(shapeId: string, text: string): Promise<boolean> {
    const r = await api("POST", `/api/boards/${this.boardId}/shapes/${shapeId}/comments`, { text }, this.token);
    if (r.status === 401) { this.onUnauthorized(); return false; }
    if (r.status !== 201) { this.setError(r.json?.error || "the comment could not be sent"); return false; }
    this.addComment(r.json); return true;
  }
  async history(limit = 100): Promise<Change[] | null> {
    const r = await api("GET", `/api/boards/${this.boardId}/history?limit=${limit}`, undefined, this.token);
    return r.status === 200 && r.json ? r.json.changes : null;
  }
  async restore(seq: number): Promise<boolean> {
    const r = await api("POST", `/api/boards/${this.boardId}/restore`, { seq }, this.token, 60000);
    if (r.status === 401) { this.onUnauthorized(); return false; }
    if (r.status !== 200) { this.setError(r.json?.error || "the board could not be restored"); return false; }
    if (!this.online) await this.load();
    return true;
  }
  /** Uploads a picture and puts it on the board as an image shape. */
  async addImage(file: Blob, x: number, y: number): Promise<string | null> {
    if (file.type !== "image/png" && file.type !== "image/jpeg") { this.setError("Only PNG and JPEG pictures can be put on a board."); return null; }
    if (file.size > 2 * 1024 * 1024) { this.setError("The picture is larger than 2 MB."); return null; }
    let r: Response;
    try { r = await fetch(`/api/boards/${this.boardId}/images`, { method: "POST", headers: { authorization: "Bearer " + this.token, "content-type": file.type }, body: file, cache: "no-store" }); }
    catch { this.setError("The picture could not be uploaded."); return null; }
    if (r.status === 401) { this.onUnauthorized(); return null; }
    let j: any = null; try { j = await r.json(); } catch {}
    if (r.status !== 201 || !j) { this.setError(j?.error || "The picture could not be uploaded."); return null; }
    let w = 240, h = 180;
    try { const bm = await createImageBitmap(file); const k = Math.min(1, 480 / bm.width, 360 / bm.height); w = Math.max(1, Math.round(bm.width * k)); h = Math.max(1, Math.round(bm.height * k)); bm.close(); } catch {}
    const shape: Shape = { id: newId(), type: "image", x, y, w, h, text: "", color: "#ffffff", frameId: null, version: 0, imageId: j.imageId };
    this.push({ opId: newId("op"), kind: "create", id: shape.id, shape });
    return shape.id;
  }

  private async run() {
    while (!this.closed) {
      if (!this.loaded && !(await this.load())) { if (this.closed) return; this.setOnline(false); await sleep(1000); continue; }
      let poll: ReturnType<typeof setInterval> | null = null;
      try {
        const ac = (this.abort = new AbortController());
        let hello = false;
        // Some proxies hold event streams back. When no event comes, keep the board fresh by loading it.
        const fallback = setTimeout(() => { if (!hello && !this.closed) poll = setInterval(async () => { if (!hello && (await this.load())) { this.setOnline(true); this.wake?.(); this.pump(); this.loadComments(); this.checkBuild(); } }, 1500); }, 3000);
        try {
          const r = await fetch(`/api/boards/${this.boardId}/events?since=${this.seq}`, { headers: { authorization: "Bearer " + this.token, accept: "text/event-stream" }, signal: ac.signal, cache: "no-store" });
          if (r.status === 401) { this.onUnauthorized(); return; }
          if (r.status !== 200 || !r.body) throw new Error("stream " + r.status);
          const reader = r.body.getReader(); const dec = new TextDecoder(); let buf = "";
          this.lastData = Date.now();
          for (;;) {
            const { done, value } = await reader.read(); if (done) break;
            this.lastData = Date.now();
            buf += dec.decode(value, { stream: true });
            let i: number, resync = false;
            while ((i = buf.indexOf("\n\n")) >= 0) {
              const block = buf.slice(0, i); buf = buf.slice(i + 2);
              for (const line of block.split("\n")) {
                if (!line.startsWith("data:")) continue;
                let ev: any; try { ev = JSON.parse(line.slice(5)); } catch { continue; }
                if (ev.kind === "hello") { hello = true; if (poll) { clearInterval(poll); poll = null; } this.setOnline(true); this.wake?.(); this.pump(); this.loadComments(); this.checkBuild(); }
                else if (!this.apply(ev)) resync = true;
              }
            }
            if (resync) { this.loaded = false; break; }                    // a hole in the stream: load the board again
          }
        } finally { clearTimeout(fallback); if (poll) clearInterval(poll); ac.abort(); this.abort = null; this.lastData = 0; }
      } catch { /* reconnect below */ }
      if (this.closed) return;
      this.setOnline(false);
      await sleep(700);
    }
  }
  private setOnline(v: boolean) { if (this.online !== v) { this.online = v; this.changed(); } }

  /** Applies one stream event; false when a change was skipped. */
  private apply(ev: any): boolean {
    if (ev.kind === "cursor") { this.cursors.set(ev.userId, { userId: ev.userId, username: ev.username, x: ev.x, y: ev.y, t: Date.now() }); this.changed(); return true; }
    if (ev.kind === "comment") { this.addComment(ev.comment); return true; }
    if (ev.kind !== "shape" && ev.kind !== "delete") return true;
    if (ev.seq <= this.seq) return true;
    if (ev.seq !== this.seq + 1) return false;
    this.seq = ev.seq;
    if (ev.kind === "shape") { const old = this.shapes.get(ev.shape.id); if (!old || old.version <= ev.shape.version) this.shapes.set(ev.shape.id, ev.shape); this.gone.delete(ev.shape.id); }
    else { this.shapes.delete(ev.id); this.gone.add(ev.id); if (this.comments.some((c) => c.shapeId === ev.id)) this.comments = this.comments.filter((c) => c.shapeId !== ev.id); }
    this.changed();
    return true;
  }
  /** The answer to one of this client's requests: newer than what the stream gave so far, or not. */
  private answer(s: Shape) {
    if (!s || !s.id || this.gone.has(s.id)) return;
    const old = this.shapes.get(s.id);
    if (!old || old.version < s.version) { this.shapes.set(s.id, s); this.changed(); }
  }

  // ---------- the user's edits ----------
  /** The board as the user sees it: the server's shapes with the edits still queued drawn on top. */
  view(): Shape[] {
    if (this.viewCache) return this.viewCache;
    if (!this.queue.length) return (this.viewCache = [...this.shapes.values()]);
    const m = new Map(this.shapes);
    for (const op of this.queue) {
      if (op.kind === "create") { if (!m.has(op.id) && !this.gone.has(op.id)) m.set(op.id, op.shape); }
      else if (op.kind === "delete") m.delete(op.id);
      else {
        const s = m.get(op.id); if (!s) continue;
        const f = op.fields, n = { ...s, ...f }; m.set(op.id, n);
        if (s.type === "frame" && (n.x !== s.x || n.y !== s.y)) for (const [id, k] of m) if (k.frameId === op.id) m.set(id, { ...k, x: k.x + n.x - s.x, y: k.y + n.y - s.y });
      }
    }
    return (this.viewCache = [...m.values()]);
  }
  create(type: string, x: number, y: number, frameId: string | null = null): string {
    const frame = type === "frame";
    const shape: Shape = { id: newId(), type, x, y, w: frame ? 400 : 120, h: frame ? 300 : 80, text: "", color: frame ? "#c9d1e0" : type === "sticky" ? "#ffd966" : type === "line" ? "#334155" : type === "ellipse" ? "#b7e4c7" : "#a0c4ff", frameId, version: 0 };
    this.push({ opId: newId("op"), kind: "create", id: shape.id, shape });
    return shape.id;
  }
  patch(id: string, fields: Partial<Shape>) {
    const last = this.queue[this.queue.length - 1];
    if (last && last.kind === "patch" && last.id === id && !(this.sending && this.queue.length === 1)) { last.fields = { ...last.fields, ...fields }; this.save(); this.changed(); this.pump(); return; }
    this.push({ opId: newId("op"), kind: "patch", id, fields });
  }
  remove(id: string) { this.push({ opId: newId("op"), kind: "delete", id }); }
  private push(op: Op) { this.queue.push(op); this.save(); this.changed(); this.pump(); }
  private wake: (() => void) | null = null;
  /** Waits before an edit without an answer is sent again; ends early when the connection is back. */
  private pause(ms: number) { return new Promise<void>((r) => { const t = setTimeout(() => { this.wake = null; r(); }, ms); this.wake = () => { clearTimeout(t); this.wake = null; r(); }; }); }

  /** Sends the queued edits one at a time, in order; an edit without an answer is sent again. */
  private async pump() {
    if (this.sending || this.closed) return;
    this.sending = true;
    try {
      while (this.queue.length && !this.closed) {
        const op = this.queue[0], base = `/api/boards/${this.boardId}/shapes`;
        let r;
        if (op.kind === "create") { const { version: _v, ...body } = op.shape; void _v; r = await api("POST", base, { ...body, opId: op.opId }, this.token, 15000, ONCE); }
        else if (op.kind === "patch") r = await api("PATCH", `${base}/${op.id}`, { ...op.fields, opId: op.opId }, this.token, 15000, ONCE);
        else r = await api("DELETE", `${base}/${op.id}`, undefined, this.token);
        if (r.status === 0 || r.status >= 500 || r.status === 429) { await this.pause(1000); continue; }       // no answer: try again (the server knows the opId)
        if (r.status === 401) { this.onUnauthorized(); return; }
        if (r.status === 200 || r.status === 201) this.answer(r.json);
        else if (r.status === 204) { this.shapes.delete(op.id); this.gone.add(op.id); }
        else if (r.status === 404) { if (op.kind !== "create") { this.shapes.delete(op.id); this.gone.add(op.id); } else if (r.json?.error === "no such shape") this.gone.add(op.id); else this.setError("This board does not exist."); }
        else if (r.status === 400 && op.kind === "patch" && op.fields.frameId) { const { frameId: _f, ...rest } = op.fields; void _f; op.fields = { ...rest, frameId: null }; continue; }   // its frame is gone
        else this.setError(r.json?.error || `the change was refused (${r.status})`);
        this.queue.shift(); this.save(); this.changed();
      }
    } finally { this.sending = false; }
  }

  private cursorAt = 0; private cursorNext: [number, number] | null = null; private cursorTimer: ReturnType<typeof setTimeout> | null = null;
  /** Tells the others where this user's pointer is: at most one message every 50 ms, the last position always sent. */
  cursor(x: number, y: number) {
    this.cursorNext = [x, y];
    if (this.cursorTimer) return;
    const send = () => { this.cursorTimer = null; const p = this.cursorNext; if (!p || this.closed) return; this.cursorNext = null; this.cursorAt = Date.now(); api("POST", `/api/boards/${this.boardId}/cursor`, { x: p[0], y: p[1] }, this.token, 5000); };
    const wait = 50 - (Date.now() - this.cursorAt);
    if (wait <= 0) send(); else this.cursorTimer = setTimeout(send, wait);
  }
}
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const ONCE = { "x-op-once": "1" };
