// Live minimap: the whole city drawn small, with markers for the player, the police and the package.
import { TILE, COLS, ROWS, WORLD_W, WORLD_H, CELL_ROAD, CELL_WATER, CELL_BRIDGE, CELL_BANK } from "./world";

export interface MinimapSource {
  grid: Uint8Array;
  buildings: { x: number; y: number; w: number; h: number }[];
  parks: { x: number; y: number; w: number; h: number }[];
  minimap(): { kind: string; x: number; y: number }[];
  angle: number;
  chasing: boolean;
}

export class Minimap {
  private ctx: CanvasRenderingContext2D;
  private bg: HTMLCanvasElement | null = null;
  private sx: number;
  private sy: number;

  constructor(readonly canvas: HTMLCanvasElement) {
    this.ctx = canvas.getContext("2d")!;
    this.sx = canvas.width / WORLD_W;
    this.sy = canvas.height / WORLD_H;
  }

  private background(src: MinimapSource): HTMLCanvasElement {
    const cv = document.createElement("canvas");
    cv.width = this.canvas.width; cv.height = this.canvas.height;
    const g = cv.getContext("2d")!;
    const sx = this.sx, sy = this.sy;
    g.fillStyle = "#2c3038";
    g.fillRect(0, 0, cv.width, cv.height);
    for (const p of src.parks) { g.fillStyle = "#2f5534"; g.fillRect(p.x * sx, p.y * sy, p.w * sx, p.h * sy); }
    g.fillStyle = "#4a505c";
    for (const b of src.buildings) g.fillRect(b.x * sx, b.y * sy, b.w * sx, b.h * sy);
    const colors: Record<number, string> = { [CELL_ROAD]: "#9aa0ab", [CELL_WATER]: "#2f7fc0", [CELL_BRIDGE]: "#d9c38a", [CELL_BANK]: "#3c6a44" };
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
      const col = colors[src.grid[r * COLS + c]];
      if (!col) continue;
      g.fillStyle = col;
      // a hair wider than a tile so neighbouring tiles join without seams
      g.fillRect(Math.floor(c * TILE * sx), Math.floor(r * TILE * sy), Math.ceil(TILE * sx) + 1, Math.ceil(TILE * sy) + 1);
    }
    g.strokeStyle = "rgba(0,0,0,0.6)";
    g.lineWidth = 2;
    g.strokeRect(1, 1, cv.width - 2, cv.height - 2);
    return cv;
  }

  draw(src: MinimapSource, wall: number) {
    if (!this.bg) this.bg = this.background(src);
    const g = this.ctx, sx = this.sx, sy = this.sy;
    g.drawImage(this.bg, 0, 0);
    const blink = Math.floor(wall * 6) % 2 === 0;
    const marks = src.minimap();
    for (const m of marks) {
      const x = m.x * sx, y = m.y * sy;
      if (m.kind === "pickup") {
        g.fillStyle = "#f5b942"; g.strokeStyle = "#1a1a1a"; g.lineWidth = 1;
        g.fillRect(x - 4, y - 4, 8, 8); g.strokeRect(x - 4, y - 4, 8, 8);
      } else if (m.kind === "target") {
        g.strokeStyle = "#5fe08a"; g.lineWidth = 2.5;
        g.beginPath(); g.arc(x, y, 5, 0, Math.PI * 2); g.stroke();
      } else if (m.kind === "car") {
        g.fillStyle = "#d8dce4"; g.strokeStyle = "rgba(0,0,0,0.7)"; g.lineWidth = 1;
        g.fillRect(x - 2, y - 2, 4, 4); g.strokeRect(x - 2, y - 2, 4, 4);
      } else if (m.kind === "person") {
        g.fillStyle = "#e7c6ff";
        g.fillRect(x - 1.2, y - 1.2, 2.4, 2.4);
      } else if (m.kind === "store") {
        g.fillStyle = "#e0402e"; g.strokeStyle = "#ffffff"; g.lineWidth = 1;
        g.beginPath(); g.moveTo(x, y - 5); g.lineTo(x + 5, y); g.lineTo(x, y + 5); g.lineTo(x - 5, y); g.closePath(); g.fill(); g.stroke();
      } else if (m.kind === "station") {
        g.fillStyle = "#1c2a6b"; g.strokeStyle = "#8fb0ff"; g.lineWidth = 1.5;
        g.fillRect(x - 4, y - 4, 8, 8); g.strokeRect(x - 4, y - 4, 8, 8);
      } else if (m.kind === "police") {
        g.fillStyle = src.chasing ? (blink ? "#ff4040" : "#4070ff") : "#4d7dff";
        g.strokeStyle = "#ffffff"; g.lineWidth = 1;
        g.beginPath(); g.arc(x, y, 3.5, 0, Math.PI * 2); g.fill(); g.stroke();
      }
    }
    // helicopters on top, with spinning blades
    for (const m of marks) {
      if (m.kind !== "helicopter") continue;
      const x = m.x * sx, y = m.y * sy, a = wall * 12;
      g.strokeStyle = "#ffffff"; g.lineWidth = 1.5;
      g.beginPath(); g.moveTo(x - Math.cos(a) * 6, y - Math.sin(a) * 6); g.lineTo(x + Math.cos(a) * 6, y + Math.sin(a) * 6);
      g.moveTo(x + Math.sin(a) * 6, y - Math.cos(a) * 6); g.lineTo(x - Math.sin(a) * 6, y + Math.cos(a) * 6); g.stroke();
      g.fillStyle = blink ? "#ff4040" : "#4070ff";
      g.beginPath(); g.arc(x, y, 3, 0, Math.PI * 2); g.fill();
    }
    for (const m of marks) {
      if (m.kind !== "player") continue;
      const x = m.x * sx, y = m.y * sy;
      g.save();
      g.translate(x, y);
      g.rotate(src.angle);
      g.fillStyle = "#ff5a4a"; g.strokeStyle = "#ffffff"; g.lineWidth = 1.5;
      g.beginPath(); g.moveTo(7, 0); g.lineTo(-5, -5); g.lineTo(-2, 0); g.lineTo(-5, 5); g.closePath();
      g.fill(); g.stroke();
      g.restore();
    }
  }
}
