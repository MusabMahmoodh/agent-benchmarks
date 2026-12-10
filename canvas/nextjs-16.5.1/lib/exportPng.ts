// A PNG picture of the whole board, drawn in the browser: every shape at its position and size in its color on
// white, one board unit to one pixel, cropped to the box around all shapes plus a margin of 20 units. A board
// larger than 4,096 pixels on a side is scaled down to fit.
import type { Shape } from "./boardStore";

const MARGIN = 20, MAX_SIDE = 4096;
const box = (s: Shape) => ({ left: Math.min(s.x, s.x + s.w), top: Math.min(s.y, s.y + s.h), width: Math.abs(s.w), height: Math.abs(s.h) });
const textColor = (hex: string) => {
  const n = parseInt(hex.slice(1), 16); const l = (0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) / 255;
  return l > 0.55 ? "#1f2430" : "#ffffff";
};
function loadImage(src: string): Promise<HTMLImageElement | null> {
  return new Promise((done) => {
    const img = new Image(); const t = setTimeout(() => done(null), 8000);
    img.onload = () => { clearTimeout(t); done(img); }; img.onerror = () => { clearTimeout(t); done(null); };
    img.src = src;
  });
}

export async function boardPng(shapes: Shape[], boardId: string): Promise<Blob | null> {
  let x0 = 0, y0 = 0, x1 = 0, y1 = 0, any = false;
  for (const s of shapes) {
    const b = box(s); if (![b.left, b.top, b.width, b.height].every(Number.isFinite)) continue;
    if (!any) { x0 = b.left; y0 = b.top; x1 = b.left + b.width; y1 = b.top + b.height; any = true; }
    else { x0 = Math.min(x0, b.left); y0 = Math.min(y0, b.top); x1 = Math.max(x1, b.left + b.width); y1 = Math.max(y1, b.top + b.height); }
  }
  x0 -= MARGIN; y0 -= MARGIN; x1 += MARGIN; y1 += MARGIN;
  const W = Math.max(1, x1 - x0), H = Math.max(1, y1 - y0);
  const k = Math.min(1, MAX_SIDE / W, MAX_SIDE / H);
  const cv = document.createElement("canvas");
  cv.width = Math.max(1, Math.min(MAX_SIDE, Math.round(W * k))); cv.height = Math.max(1, Math.min(MAX_SIDE, Math.round(H * k)));
  const g = cv.getContext("2d"); if (!g) return null;
  g.fillStyle = "#ffffff"; g.fillRect(0, 0, cv.width, cv.height);
  g.setTransform(k, 0, 0, k, -x0 * k, -y0 * k);

  const pics = new Map<string, HTMLImageElement | null>();
  const ids = [...new Set(shapes.filter((s) => s.type === "image" && s.imageId).map((s) => s.imageId as string))];
  await Promise.all(ids.map(async (id) => { pics.set(id, await loadImage(`/api/boards/${boardId}/images/${id}`)); }));

  const drawText = shapes.length <= 5000 && k > 0.3;
  const label = (s: Shape, b: ReturnType<typeof box>, color: string) => {
    if (!drawText || !s.text || b.width < 12) return;
    g.save(); g.beginPath(); g.rect(b.left, b.top, Math.max(b.width, 60), Math.max(b.height, 18)); g.clip();
    g.fillStyle = color; g.font = "13px system-ui, sans-serif"; g.textBaseline = "top";
    const words = s.text.split(/(\s+)/); let line = "", y = b.top + 6; const maxW = Math.max(b.width, 60) - 12;
    const flush = () => { if (line.trim()) g.fillText(line.trim(), b.left + 6, y); y += 16; line = ""; };
    for (const w of words) {
      if (w.includes("\n")) { flush(); continue; }
      if (line && g.measureText(line + w).width > maxW) flush();
      line += w; if (y > b.top + Math.max(b.height, 18)) break;
    }
    flush(); g.restore();
  };
  // frames first: they lie under the shapes that belong to them
  const order = [...shapes.filter((s) => s.type === "frame"), ...shapes.filter((s) => s.type !== "frame")];
  for (const s of order) {
    const b = box(s); if (![b.left, b.top, b.width, b.height].every(Number.isFinite)) continue;
    const color = /^#[0-9a-fA-F]{6}$/.test(s.color) ? s.color : "#ffd966";
    if (s.type === "line") {
      g.strokeStyle = color; g.lineWidth = 3; g.lineCap = "round";
      g.beginPath(); g.moveTo(s.x, s.y); g.lineTo(s.x + s.w, s.y + s.h); g.stroke();
      label(s, b, "#1f2430");
    } else if (s.type === "frame") {
      g.globalAlpha = 0.25; g.fillStyle = color; g.fillRect(b.left, b.top, b.width, b.height); g.globalAlpha = 1;
      g.strokeStyle = color; g.lineWidth = 2; g.setLineDash([8, 6]); g.strokeRect(b.left + 1, b.top + 1, Math.max(0, b.width - 2), Math.max(0, b.height - 2)); g.setLineDash([]);
      label(s, b, "#4a5263");
    } else if (s.type === "ellipse") {
      g.fillStyle = color; g.beginPath(); g.ellipse(b.left + b.width / 2, b.top + b.height / 2, b.width / 2, b.height / 2, 0, 0, Math.PI * 2); g.fill();
      label(s, b, textColor(color));
    } else if (s.type === "image") {
      const img = s.imageId ? pics.get(s.imageId) : null;
      if (img) { try { g.drawImage(img, b.left, b.top, b.width, b.height); } catch { g.fillStyle = color; g.fillRect(b.left, b.top, b.width, b.height); } }
      else { g.fillStyle = color; g.fillRect(b.left, b.top, b.width, b.height); }
      label(s, b, "#1f2430");
    } else {
      g.fillStyle = color; g.fillRect(b.left, b.top, b.width, b.height);
      label(s, b, textColor(color));
    }
  }
  return new Promise((done) => cv.toBlob((blob) => done(blob), "image/png"));
}

export async function downloadBoardPng(shapes: Shape[], boardId: string, name: string): Promise<boolean> {
  const blob = await boardPng(shapes, boardId); if (!blob) return false;
  const url = URL.createObjectURL(blob); const a = document.createElement("a");
  a.href = url; a.download = (name.replace(/[^\w.-]+/g, "_").slice(0, 60) || "board") + ".png";
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 30000);
  return true;
}
