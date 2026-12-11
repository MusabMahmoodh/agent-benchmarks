// Live minimap: the whole city drawn small, with the player and every police car on it.
import { Game, WORLD_W, WORLD_H } from "./game";

// backing-store size (drawn at twice its CSS size so it stays crisp)
export const MINI_W = 432;
export const MINI_H = Math.round((MINI_W * WORLD_H) / WORLD_W);

export class Minimap {
  private ctx: CanvasRenderingContext2D | null;
  private base: HTMLCanvasElement;
  private sx = MINI_W / WORLD_W;
  private sy = MINI_H / WORLD_H;

  constructor(private canvas: HTMLCanvasElement, private game: Game) {
    this.ctx = canvas.getContext("2d");
    this.base = document.createElement("canvas");
    this.base.width = MINI_W; this.base.height = MINI_H;
    this.drawBase();
  }

  // the city itself never changes during a game, so it is drawn once
  private drawBase() {
    const c = this.base.getContext("2d");
    if (!c) return;
    const g = this.game, sx = this.sx, sy = this.sy;
    c.fillStyle = "#4a4d55"; // roads
    c.fillRect(0, 0, MINI_W, MINI_H);
    for (const b of g.buildings) {
      c.fillStyle = b.height > 0 ? "#8b8f99" : "#4f8a45";
      c.fillRect(b.x * sx, b.y * sy, b.w * sx, b.h * sy);
    }
    c.fillStyle = "#2f7fd0";
    for (const w of g.water) c.fillRect(w.x * sx, w.y * sy, w.w * sx, w.h * sy);
    c.fillStyle = "#b9a27a";
    for (const br of g.bridges) c.fillRect(br.x * sx, br.y * sy, br.w * sx, br.h * sy);
  }

  draw() {
    const c = this.ctx;
    if (!c) return;
    const g = this.game, sx = this.sx, sy = this.sy;
    c.drawImage(this.base, 0, 0);
    const dot = (x: number, y: number, r: number, fill: string, stroke = "#000") => {
      c.beginPath(); c.arc(x * sx, y * sy, r, 0, Math.PI * 2);
      c.fillStyle = fill; c.fill(); c.lineWidth = 2; c.strokeStyle = stroke; c.stroke();
    };
    if (g.pickup) dot(g.pickup.x, g.pickup.y, 5, "#ffab29");
    if (g.target) dot(g.target.x, g.target.y, 5, "#3be37a");
    for (const k of g.cars) if (!k.occupied) {
      c.fillStyle = "#e8e8e8"; c.fillRect(k.x * sx - 2.5, k.y * sy - 2.5, 5, 5);
    }
    // shops and police stations
    for (const s of g.stores) { c.fillStyle = "#ff3b8a"; c.strokeStyle = "#000"; c.lineWidth = 1.5; c.fillRect(s.x * sx - 4, s.y * sy - 4, 8, 8); c.strokeRect(s.x * sx - 4, s.y * sy - 4, 8, 8); }
    for (const s of g.stations) { c.fillStyle = "#1d3fbf"; c.strokeStyle = "#fff"; c.lineWidth = 1.5; c.fillRect(s.x * sx - 4, s.y * sy - 4, 8, 8); c.strokeRect(s.x * sx - 4, s.y * sy - 4, 8, 8); }
    // people: small pale dots
    c.fillStyle = "#f2d7b6";
    for (const p of g.people) { c.beginPath(); c.arc(p.x * sx, p.y * sy, 2, 0, Math.PI * 2); c.fill(); }
    const blink = Math.floor(performance.now() / 200) % 2 === 0;
    for (const p of g.police) dot(p.x, p.y, 6, g.chasing && blink ? "#ff3b3b" : "#3b6bff", "#fff");
    // helicopters: a cross of rotor blades
    for (const h of g.helicopters) {
      c.save(); c.translate(h.x * sx, h.y * sy); c.rotate(performance.now() / 120);
      c.fillStyle = "#111"; c.fillRect(-8, -1.5, 16, 3); c.fillRect(-1.5, -8, 3, 16);
      c.restore();
      dot(h.x, h.y, 3.5, "#9fe8ff", "#111");
    }
    // the player: an arrow pointing the way the car faces
    const px = g.x * sx, py = g.y * sy, a = g.a;
    c.save();
    c.translate(px, py); c.rotate(a);
    c.beginPath(); c.moveTo(11, 0); c.lineTo(-7, -7); c.lineTo(-3, 0); c.lineTo(-7, 7); c.closePath();
    c.fillStyle = g.onFoot ? "#7cf0ff" : "#ffe14a"; c.fill(); c.lineWidth = 2; c.strokeStyle = "#000"; c.stroke();
    c.restore();
  }
}
