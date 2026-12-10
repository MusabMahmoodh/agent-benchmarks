import { q } from "./db";

export type Section = { name: string; rows: number; seatsPerRow: number };
export type Venue = { id: number; name: string; sections: Section[]; seatCount: number; offsets: number[]; byName: Map<string, number>; ids?: string[] };
export type Event = { id: number; venueId: number | null; name: string; startsAt: string; priceCents: number; holdSeconds: number;
  mode: "reserved" | "ga"; stock: number | null; perUserLimit: number; queue: boolean; admitBatchSize: number; admitIntervalMs: number; admissionSeconds: number; resaleCapPercent: number };
export const EVENT_COLS = "id, venue_id, name, starts_at, price_cents, hold_seconds, mode, stock, per_user_limit, queue, admit_batch_size, admit_interval_ms, admission_seconds, resale_cap_percent";

type G = typeof globalThis & { __dropVenues?: Map<number, Venue>; __dropEvents?: Map<number, Event> };
const g = globalThis as G;
// venues and events never change after creation, so replicas can cache them freely
const venues = (g.__dropVenues ||= new Map());
const events = (g.__dropEvents ||= new Map());

export function makeVenue(id: number, name: string, sections: Section[]): Venue {
  const offsets: number[] = []; const byName = new Map<string, number>(); let n = 0;
  sections.forEach((s, i) => { offsets.push(n); byName.set(s.name, i); n += s.rows * s.seatsPerRow; });
  return { id, name, sections, seatCount: n, offsets, byName };
}

export async function getVenue(id: number): Promise<Venue | null> {
  const c = venues.get(id); if (c) return c;
  const r = await q("SELECT id, name, sections FROM venues WHERE id = $1", [id]);
  if (!r.rows.length) return null;
  const v = makeVenue(r.rows[0].id, r.rows[0].name, r.rows[0].sections);
  if (venues.size > 5000) venues.clear();
  venues.set(id, v);
  return v;
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function rowToEvent(r: any): Event {
  return { id: r.id, venueId: r.venue_id, name: r.name, startsAt: new Date(r.starts_at).toISOString(), priceCents: r.price_cents, holdSeconds: r.hold_seconds,
    mode: r.mode, stock: r.stock, perUserLimit: r.per_user_limit, queue: r.queue, admitBatchSize: r.admit_batch_size, admitIntervalMs: r.admit_interval_ms, admissionSeconds: r.admission_seconds, resaleCapPercent: r.resale_cap_percent };
}

export async function getEvent(id: number): Promise<Event | null> {
  const c = events.get(id); if (c) return c;
  const r = await q(`SELECT ${EVENT_COLS} FROM events WHERE id = $1`, [id]);
  if (!r.rows.length) return null;
  const e = rowToEvent(r.rows[0]);
  if (events.size > 20000) events.clear();
  events.set(id, e);
  return e;
}

/** "A-3-12" -> seat number inside the venue, or -1 when there is no such seat. */
export function seatNo(v: Venue, id: unknown): number {
  if (typeof id !== "string") return -1;
  const p = id.split("-");
  if (p.length !== 3 || !/^[1-9]\d{0,6}$/.test(p[1]) || !/^[1-9]\d{0,6}$/.test(p[2])) return -1;
  const si = v.byName.get(p[0]); if (si === undefined) return -1;
  const s = v.sections[si]; const row = +p[1], num = +p[2];
  if (row > s.rows || num > s.seatsPerRow) return -1;
  return v.offsets[si] + (row - 1) * s.seatsPerRow + (num - 1);
}

let idsCached = 0;
export function seatIds(v: Venue): string[] {
  if (v.ids) return v.ids;
  const out: string[] = new Array(v.seatCount); let k = 0;
  for (const s of v.sections) for (let r = 1; r <= s.rows; r++) for (let n = 1; n <= s.seatsPerRow; n++) out[k++] = `${s.name}-${r}-${n}`;
  // keep the big tables only for a bounded number of seats
  if (idsCached + v.seatCount > 2_000_000) { for (const o of venues.values()) o.ids = undefined; idsCached = 0; }
  idsCached += v.seatCount; v.ids = out;
  return out;
}

export function seatId(v: Venue, no: number): string {
  let i = v.sections.length - 1;
  while (i > 0 && v.offsets[i] > no) i--;
  const s = v.sections[i]; const rel = no - v.offsets[i];
  return `${s.name}-${Math.floor(rel / s.seatsPerRow) + 1}-${(rel % s.seatsPerRow) + 1}`;
}
