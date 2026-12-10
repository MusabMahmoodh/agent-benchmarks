"use client";
import { memo, useEffect, useMemo, useReducer, useRef, useState, type CSSProperties, type MouseEvent as RMouseEvent } from "react";
import { BoardStore, type Shape, type Change } from "@/lib/boardStore";
import { UserBar } from "@/components/Auth";
import { BUILD_ID, type Session } from "@/lib/client";
import { downloadBoardPng } from "@/lib/exportPng";

const TOOLS = ["select", "rect", "ellipse", "sticky", "line", "frame"] as const;
type Tool = (typeof TOOLS)[number];
type Drag =
  | { mode: "move"; id: string; sx: number; sy: number; ox: number; oy: number; x: number; y: number; moved: boolean }
  | { mode: "resize"; id: string; sx: number; sy: number; ow: number; oh: number; w: number; h: number; line: boolean; moved: boolean }
  | { mode: "pan"; sx: number; sy: number; px: number; py: number };

const textColor = (hex: string) => {
  const n = parseInt(hex.slice(1), 16); const l = (0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) / 255;
  return l > 0.55 ? "#1f2430" : "#ffffff";
};
const box = (s: Shape) => ({ left: Math.min(s.x, s.x + s.w), top: Math.min(s.y, s.y + s.h), width: Math.abs(s.w), height: Math.abs(s.h) });

const ShapeEl = memo(function ShapeEl({ s, selected, boardId }: { s: Shape; selected: boolean; boardId: string }) {
  const b = box(s);
  const style: CSSProperties = { left: b.left, top: b.top, width: b.width, height: b.height, background: s.color, color: textColor(s.color) };
  const attrs = { "data-testid": "shape", "data-shape-id": s.id, "data-type": s.type, "data-x": s.x, "data-y": s.y, "data-w": s.w, "data-h": s.h, "data-version": s.version, "data-selected": selected ? "true" : "false" };
  if (s.type === "line") {
    return (
      <div {...attrs} className="shape line" style={{ ...style, color: "#1f2430" }}>
        <svg width={b.width} height={b.height}><line x1={s.w < 0 ? b.width : 0} y1={s.h < 0 ? b.height : 0} x2={s.w < 0 ? 0 : b.width} y2={s.h < 0 ? 0 : b.height} stroke={s.color} strokeWidth={3} strokeLinecap="round" /></svg>
        {s.text}
      </div>
    );
  }
  if (s.type === "image") {
    return (
      <div {...attrs} className="shape image" style={{ ...style, background: "#fff" }}>
        {s.imageId && <img src={`/api/boards/${boardId}/images/${s.imageId}`} alt="" draggable={false} />}
        {s.text && <span>{s.text}</span>}
      </div>
    );
  }
  return <div {...attrs} className={"shape " + s.type} style={style}>{s.text}</div>;
});

export function BoardView({ boardId, session, logout }: { boardId: string; session: Session; logout: () => void }) {
  const out = useRef(logout); out.current = logout;
  const store = useMemo(() => new BoardStore(boardId, session.token, () => out.current(), session.user.id), [boardId, session.token, session.user.id]);
  const [, rerender] = useReducer((n: number) => n + 1, 0);
  const [tool, setTool] = useState<Tool>("select");
  const [selId, setSelId] = useState<string | null>(null);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [size, setSize] = useState({ w: 1280, h: 720 });
  const [draft, setDraft] = useState("");
  const [note, setNote] = useState("");
  const [histOpen, setHistOpen] = useState(false);
  const [changes, setChanges] = useState<Change[] | null>(null);
  const [histSel, setHistSel] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [exporting, setExporting] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);
  const placed = useRef(0);
  const canvasRef = useRef<HTMLDivElement>(null);
  const drag = useRef<Drag | null>(null);
  const live = useRef({ tool, pan, selId }); live.current = { tool, pan, selId };

  useEffect(() => { const un = store.subscribe(rerender); store.start(); return () => { un(); store.stop(); }; }, [store]);
  useEffect(() => {
    const el = canvasRef.current; if (!el) return;
    const ro = new ResizeObserver(() => setSize({ w: el.clientWidth, h: el.clientHeight })); ro.observe(el);
    const wheel = (e: WheelEvent) => { e.preventDefault(); setPan((p) => ({ x: p.x + e.deltaX, y: p.y + e.deltaY })); };
    el.addEventListener("wheel", wheel, { passive: false });
    return () => { ro.disconnect(); el.removeEventListener("wheel", wheel); };
  }, [store.loaded]);

  // the board as drawn: the store's view, with the drag in progress on top
  let shapes = store.view();
  const d = drag.current;
  if (d && d.mode !== "pan" && d.moved) {
    const cur = shapes.find((s) => s.id === d.id);
    if (cur) {
      const dx = d.mode === "move" ? d.x - cur.x : 0, dy = d.mode === "move" ? d.y - cur.y : 0, frame = cur.type === "frame" && d.mode === "move";
      shapes = shapes.map((s) => s.id === d.id ? (d.mode === "move" ? { ...s, x: d.x, y: d.y } : { ...s, w: d.w, h: d.h }) : frame && s.frameId === d.id ? { ...s, x: s.x + dx, y: s.y + dy } : s);
    }
  }
  const sel = selId ? shapes.find((s) => s.id === selId) || null : null;
  const selText = sel ? sel.text : null;
  useEffect(() => { setDraft(selText ?? ""); }, [selId, selText]);
  const M = 300;
  const visible = shapes.length < 400 ? shapes : shapes.filter((s) => { const b = box(s); return s.id === selId || (b.left < pan.x + size.w + M && b.left + b.width > pan.x - M && b.top < pan.y + size.h + M && b.top + b.height > pan.y - M); });
  const shapesRef = useRef(shapes); shapesRef.current = shapes;

  const point = (e: { clientX: number; clientY: number }) => { const r = canvasRef.current!.getBoundingClientRect(); return { x: e.clientX - r.left + live.current.pan.x, y: e.clientY - r.top + live.current.pan.y }; };
  const frameAt = (x: number, y: number, not: string) => {
    let f: string | null = null;
    for (const s of shapesRef.current) if (s.type === "frame" && s.id !== not) { const b = box(s); if (x >= b.left && x <= b.left + b.width && y >= b.top && y <= b.top + b.height) f = s.id; }
    return f;
  };

  const onMouseDown = (e: RMouseEvent) => {
    if (e.button !== 0) return;
    const p = point(e), t = e.target as HTMLElement;
    (document.activeElement as HTMLElement | null)?.blur?.();
    e.preventDefault();
    if (tool !== "select") {
      const w = tool === "frame" ? 400 : 120, h = tool === "frame" ? 300 : 80;
      const id = store.create(tool, p.x, p.y, tool === "frame" ? null : frameAt(p.x + w / 2, p.y + h / 2, ""));
      setSelId(id); setTool("select"); return;
    }
    if (t.closest("[data-handle]") && sel) { drag.current = { mode: "resize", id: sel.id, sx: e.clientX, sy: e.clientY, ow: sel.w, oh: sel.h, w: sel.w, h: sel.h, line: sel.type === "line", moved: false }; return; }
    const id = t.closest<HTMLElement>("[data-shape-id]")?.dataset.shapeId;
    const s = id ? shapesRef.current.find((q) => q.id === id) : null;
    if (s) { setSelId(s.id); drag.current = { mode: "move", id: s.id, sx: e.clientX, sy: e.clientY, ox: s.x, oy: s.y, x: s.x, y: s.y, moved: false }; return; }
    setSelId(null); drag.current = { mode: "pan", sx: e.clientX, sy: e.clientY, px: pan.x, py: pan.y };
  };

  useEffect(() => {
    const move = (e: MouseEvent) => {
      const g = drag.current; if (!g) return;
      const dx = e.clientX - g.sx, dy = e.clientY - g.sy;
      if (g.mode === "pan") { setPan({ x: g.px - dx, y: g.py - dy }); return; }
      if (!g.moved && Math.abs(dx) < 3 && Math.abs(dy) < 3) return;
      g.moved = true;
      if (g.mode === "move") { g.x = g.ox + dx; g.y = g.oy + dy; }
      else { g.w = g.line ? g.ow + dx : Math.max(10, g.ow + dx); g.h = g.line ? g.oh + dy : Math.max(10, g.oh + dy); }
      rerender();
    };
    const up = () => {
      const g = drag.current; if (!g) return;
      drag.current = null;
      if (g.mode === "pan" || !g.moved) return;
      if (g.mode === "resize") store.patch(g.id, { w: g.w, h: g.h });
      else {
        const s = shapesRef.current.find((q) => q.id === g.id); const fields: Partial<Shape> = { x: g.x, y: g.y };
        if (s && s.type !== "frame") { const f = frameAt(g.x + s.w / 2, g.y + s.h / 2, s.id); if (f !== s.frameId) fields.frameId = f; }
        store.patch(g.id, fields);
      }
      rerender();
    };
    const key = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement | null)?.tagName;
      if (tag === "INPUT" || tag === "TEXTAREA") return;
      if (e.key === "Escape") setTool("select");
      if ((e.key === "Delete" || e.key === "Backspace") && live.current.selId) { store.remove(live.current.selId); setSelId(null); }
    };
    window.addEventListener("mousemove", move); window.addEventListener("mouseup", up); window.addEventListener("keydown", key);
    return () => { window.removeEventListener("mousemove", move); window.removeEventListener("mouseup", up); window.removeEventListener("keydown", key); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [store]);

  // the history panel follows the board: it is read again (a little later, once) whenever the board changes
  const seqNow = store.seq;
  useEffect(() => {
    if (!histOpen) return;
    let off = false;
    const t = setTimeout(async () => { const c = await store.history(200); if (!off && c) setChanges(c); }, changes === null ? 0 : 250);
    return () => { off = true; clearTimeout(t); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [histOpen, seqNow, store]);
  const sendNote = async () => { const text = note.trim(); if (!sel || !text) return; setNote(""); if (!(await store.comment(sel.id, text))) setNote(text); };
  const doRestore = async () => { if (histSel === null || busy) return; setBusy(true); try { if (await store.restore(histSel)) setHistSel(null); } finally { setBusy(false); } };
  const onFile = async (files: FileList | null) => {
    const f = files && files[0]; if (fileRef.current) fileRef.current.value = "";
    if (!f) return;
    const k = placed.current++ % 8;
    const id = await store.addImage(f, live.current.pan.x + 60 + k * 24, live.current.pan.y + 60 + k * 24);
    if (id) setSelId(id);
  };
  const exportPng = async () => {
    if (exporting) return; setExporting(true);
    try { if (!(await downloadBoardPng(store.view(), boardId, store.name || "board"))) store.setError("The picture could not be made."); }
    catch { store.setError("The picture could not be made."); }
    finally { setExporting(false); }
  };
  const selComments = sel ? store.comments.filter((c) => c.shapeId === sel.id) : [];
  const who = (id: string) => (id === session.user.id ? "you" : id);
  const others = [...store.cursors.values()].filter((c) => c.userId !== session.user.id);
  return (
    <div className="boardpage">
      <UserBar session={session} logout={logout}>
        <span className="boardname" title={boardId}>{store.name || "Board"}</span>
        <code className="muted">{boardId}</code>
        <span className={"status" + (store.online ? "" : " off")} data-testid="connection-status">{store.online ? "online" : "offline"}</span>
        <span className="muted">shapes: <b data-testid="shape-count">{store.loaded ? shapes.length : "…"}</b></span>
        <span className="muted">unsent: <span data-testid="pending-count">{store.queue.length}</span></span>
        <span className="muted" title="the build this page runs">build <code data-testid="build-id">{BUILD_ID}</code></span>
      </UserBar>
      <div className="toolbar">
        {TOOLS.map((t) => <button key={t} data-testid={"tool-" + t} className={tool === t ? "on" : ""} onClick={() => setTool(t)}>{t}</button>)}
        <span className="sep" />
        <input type="text" data-testid="text-input" placeholder={sel ? "text, then Enter" : "select a shape to edit its text"} disabled={!sel} value={draft} maxLength={2000}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => { if (e.key === "Enter" && sel) { store.patch(sel.id, { text: e.currentTarget.value }); e.currentTarget.blur(); } }} />
        <input type="color" title="color" disabled={!sel} value={sel ? sel.color.toLowerCase() : "#ffd966"} onChange={(e) => sel && store.patch(sel.id, { color: e.target.value })} />
        <button data-testid="delete-selected" disabled={!sel} onClick={() => { if (sel) { store.remove(sel.id); setSelId(null); } }}>Delete</button>
        <span className="sep" />
        <label className="filebtn" title="put a PNG or JPEG picture on the board">Image
          <input ref={fileRef} type="file" data-testid="image-file" accept="image/png,image/jpeg" onChange={(e) => onFile(e.target.files)} />
        </label>
        <button data-testid="history-open" className={histOpen ? "on" : ""} onClick={() => { setHistOpen((v) => !v); setHistSel(null); }}>History</button>
        <button data-testid="export-png" disabled={!store.loaded || exporting} title="download a picture of the whole board" onClick={exportPng}>Export PNG</button>
        <span className="spacer" />
        <span className="muted">drag the background or scroll to pan</span>
      </div>
      {!store.loaded ? <div className="center muted">{store.error ? <span className="error" data-testid="error">{store.error}</span> : "Loading the board…"}</div> :
      <div ref={canvasRef} data-testid="canvas" className={"canvas" + (tool !== "select" ? " tool" : "")} onMouseDown={onMouseDown} onMouseMove={(e) => { const p = point(e); store.cursor(p.x, p.y); }}
        style={{ backgroundPosition: `${-pan.x}px ${-pan.y}px` }}>
        <div className="world" style={{ transform: `translate(${-pan.x}px, ${-pan.y}px)` }}>
          {visible.map((s) => <ShapeEl key={s.id} s={s} selected={s.id === selId} boardId={boardId} />)}
          {sel && <div data-testid="resize-handle" data-handle="1" className="handle" style={{ left: sel.x + sel.w, top: sel.y + sel.h }} />}
          {others.map((c) => <div key={c.userId} data-testid="peer-cursor" data-user={c.username} className="cursor" style={{ left: c.x, top: c.y }}><span>{c.username}</span></div>)}
        </div>
        {store.error && <div className="error toast" data-testid="error">{store.error}</div>}
      </div>}
      {store.loaded && <div className="side" onMouseDown={(e) => e.stopPropagation()}>
        <div className={"panel" + (sel ? "" : " idle")}>
          <h2>Comments</h2>
          {!sel ? <div className="muted">Select a shape to see and add its comments.</div> : selComments.length === 0 ? <div className="muted">No comments on this shape yet.</div> :
            <div className="list">{selComments.map((c) => <div key={c.id} data-testid="comment" className="comment"><b>{c.author.username}</b> <span className="muted">{new Date(c.createdAt).toLocaleTimeString()}</span><div>{c.text}</div></div>)}</div>}
          <div className="row">
            <input type="text" data-testid="comment-input" placeholder={sel ? "add a comment" : "select a shape first"} disabled={!sel} value={note} maxLength={2000}
              onChange={(e) => setNote(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") sendNote(); }} />
            <button data-testid="comment-submit" disabled={!sel || !note.trim()} onClick={sendNote}>Send</button>
          </div>
        </div>
        {histOpen && <div className="panel grow">
          <h2>History</h2>
          <div className="row">
            <button data-testid="history-restore" disabled={histSel === null || busy} onClick={doRestore}>{histSel === null ? "Restore" : `Restore to change ${histSel}`}</button>
            <button onClick={() => setHistOpen(false)}>Close</button>
          </div>
          {changes === null ? <div className="muted">Loading…</div> : changes.length === 0 ? <div className="muted">No changes yet.</div> :
            <div className="list">{changes.map((c) => <div key={c.seq} data-testid="history-item" data-seq={c.seq} className={"hitem" + (histSel === c.seq ? " on" : "")} onClick={() => setHistSel(c.seq)}>
              <b>#{c.seq}</b> {c.kind === "delete" ? "deleted" : "changed"} <code>{c.shapeId.slice(0, 10)}</code> <span className="muted">{who(c.by)} · {new Date(c.at).toLocaleTimeString()}</span>
            </div>)}</div>}
        </div>}
      </div>}
    </div>
  );
}
