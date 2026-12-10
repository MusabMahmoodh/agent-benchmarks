"use client";
import Link from "next/link";
import { useParams } from "next/navigation";
import { memo, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { call, explain, money } from "@/lib/client";
import { AuthForms, Shell, useSession } from "../../Shell";

type Ev = { id: number; name: string; startsAt: string; priceCents: number; holdSeconds: number; venueName?: string | null; mode?: "reserved" | "ga"; queue?: boolean; perUserLimit?: number; soldOut?: boolean; counts: { available: number; held: number; sold: number } };
type Seat = { id: string; status: "available" | "held" | "sold"; mine?: boolean };
type Hold = { holdId: string; seats?: string[]; quantity?: number; amountCents: number; expiresAt: string };
type Order = { orderId: string; seats?: string[]; quantity?: number; amountCents: number };
type Listing = { listingId: string; ticketId: string; seat: string | null; priceCents: number; sellerId?: number };
type Place = { state: "waiting" | "admitted" | "sold_out"; position: number; retryAfterMs?: number; ahead?: number; admissionOver?: boolean };
const what = (x: { seats?: string[]; quantity?: number }) => (x.seats && x.seats.length ? x.seats.join(", ") : `${x.quantity || 0} ticket${x.quantity === 1 ? "" : "s"}`);
const MAX = 8;
const BIG = 3000; // above this many seats the map shows one section at a time

const SeatRow = memo(function SeatRow({ row, seats, selected, onPick }: { row: string; seats: { id: string; shown: string }[]; selected: string; onPick: (id: string) => void }) {
  const sel = new Set(selected ? selected.split(",") : []);
  return (
    <div className="row">
      <span className="rowno">{row}</span>
      {seats.map((s) => (
        <button key={s.id} type="button" className="seat" data-testid="seat" data-seat-id={s.id} data-status={s.shown} data-selected={sel.has(s.id) ? "true" : undefined}
          aria-label={`Seat ${s.id}, ${s.shown}`} aria-pressed={sel.has(s.id)} title={`${s.id} · ${s.shown}`} onClick={() => onPick(s.id)}>
          {s.id.slice(s.id.lastIndexOf("-") + 1)}
        </button>
      ))}
    </div>
  );
});

export default function EventPage() {
  const id = String(useParams<{ id: string }>().id);
  const { me, setMe, logout } = useSession();
  const [ev, setEv] = useState<Ev | null>(null);
  const [seats, setSeats] = useState<Seat[] | null>(null);
  const [missing, setMissing] = useState(false);
  const [selected, setSelected] = useState<string[]>([]);
  const [hold, setHold] = useState<Hold | null>(null);
  const [order, setOrder] = useState<Order | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [now, setNow] = useState(() => Date.now());
  const [section, setSection] = useState("");
  const [qty, setQty] = useState(1);
  const [listings, setListings] = useState<Listing[]>([]);
  const [resold, setResold] = useState<{ orderId: string; ticketId: string; priceCents: number } | null>(null);
  const [place, setPlace] = useState<Place | null | undefined>(undefined); // undefined: not asked yet, null: not in the waiting room
  const skew = useRef(0); // server clock minus browser clock, so the countdown matches the server's expiry

  const load = useCallback(async () => {
    const [e, s, l] = await Promise.all([call<Ev>("GET", `/api/events/${id}`), call<{ seats: Seat[] }>("GET", `/api/events/${id}/seats`), call<{ listings: Listing[] }>("GET", `/api/events/${id}/listings`)]);
    if (e.status === 404) { setMissing(true); return; }
    if (l.status === 200) setListings(l.json.listings);
    if (e.status === 200) setEv(e.json);
    if (s.status === 200) {
      setSeats(s.json.seats);
      const free = new Set(s.json.seats.filter((x) => x.status === "available").map((x) => x.id));
      setSelected((cur) => (cur.every((x) => free.has(x)) ? cur : cur.filter((x) => free.has(x))));
    }
  }, [id]);

  const loadHold = useCallback(async () => {
    const r = await fetch(`/api/me/holds?eventId=${encodeURIComponent(id)}`, { cache: "no-store", credentials: "same-origin" }).catch(() => null);
    if (!r || r.status !== 200) return;
    const j = (await r.json()) as { holds: Hold[]; serverTime?: string };
    if (j.serverTime) skew.current = Date.parse(j.serverTime) - Date.now();
    setHold(j.holds[0] || null);
  }, [id]);

  useEffect(() => {
    if (!me) return;
    load(); loadHold();
    const t = setInterval(load, 4000);
    return () => clearInterval(t);
  }, [me, load, loadHold]);

  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 500); return () => clearInterval(t); }, []);

  // waiting room: ask for our place, then again when the server says to
  const hasQueue = !!ev?.queue;
  useEffect(() => {
    if (!me || !hasQueue) return;
    let stop = false; let t: ReturnType<typeof setTimeout>;
    const ask = async () => {
      const r = await call<Place>("GET", `/api/events/${id}/queue`);
      if (stop) return;
      if (r.status === 200) setPlace(r.json); else if (r.status === 404) setPlace(null);
      const wait = r.status === 200 && r.json.state !== "waiting" ? 5000 : Math.min(30000, Math.max(1000, (r.status === 200 && r.json.retryAfterMs) || 2000));
      if (r.status !== 404) t = setTimeout(ask, wait);
    };
    ask();
    return () => { stop = true; clearTimeout(t); };
  }, [me, hasQueue, id, place === null]); // eslint-disable-line react-hooks/exhaustive-deps

  async function joinQueue() {
    if (busy) return;
    setBusy(true); setError("");
    const r = await call<Place>("POST", `/api/events/${id}/queue`);
    if (r.status === 201 || r.status === 200) setPlace(r.json); else setError(explain(r.json.error));
    setBusy(false);
  }

  const leftMs = hold ? Date.parse(hold.expiresAt) - (now + skew.current) : 0;
  useEffect(() => {
    if (hold && leftMs <= -1500 && !busy) { // ran out: the server frees the seats on its own
      setHold(null); setError(explain("hold_expired")); load();
    }
  }, [hold, leftMs, busy, load]);

  const seatsRef = useRef<Seat[] | null>(null);
  seatsRef.current = seats;
  const onPick = useCallback((seatId: string) => {
    const s = seatsRef.current?.find((x) => x.id === seatId);
    if (!s || s.status !== "available") return; // held and sold seats cannot be selected
    setError("");
    setSelected((cur) => {
      if (cur.includes(seatId)) return cur.filter((x) => x !== seatId);
      if (cur.length >= MAX) return cur;
      return [...cur, seatId];
    });
  }, []);

  async function reserve() {
    if (busy) return;
    const ga = ev?.mode === "ga";
    if (!ga && !selected.length) { setError("Select at least one available seat first."); return; }
    setBusy(true); setError(""); setOrder(null);
    const r = await call<Hold>("POST", `/api/events/${id}/holds`, ga ? { quantity: qty } : { seats: selected });
    if (r.status === 201) { setHold(r.json); setSelected([]); await loadHold(); } else setError(explain(r.json.error));
    await load();
    setBusy(false);
  }

  async function checkout() {
    if (busy || !hold) return;
    setBusy(true); setError("");
    const r = await call<Order>("POST", `/api/holds/${hold.holdId}/checkout`);
    if (r.status === 201) { setOrder(r.json); setHold(null); }
    else { setError(explain(r.json.error)); if (r.status === 410 || r.status === 404) setHold(null); }
    await load();
    setBusy(false);
  }

  async function buyListing(l: Listing) {
    if (busy) return;
    setBusy(true); setError(""); setResold(null);
    const r = await call<{ orderId: string; ticketId: string; priceCents: number }>("POST", `/api/listings/${l.listingId}/buy`);
    if (r.status === 201) setResold(r.json); else setError(explain(r.json.error));
    await load();
    setBusy(false);
  }

  async function release() {
    if (busy || !hold) return;
    setBusy(true); setError("");
    const r = await call("DELETE", `/api/holds/${hold.holdId}`);
    if (r.status === 204) setHold(null); else setError(explain(r.json.error));
    await load();
    setBusy(false);
  }

  // sections -> rows -> seats, in seat-map order
  const layout = useMemo(() => {
    const secs = new Map<string, Map<string, { id: string; shown: string }[]>>();
    for (const s of seats || []) {
      const [sec, row] = s.id.split("-");
      let rows = secs.get(sec); if (!rows) secs.set(sec, (rows = new Map()));
      let list = rows.get(row); if (!list) rows.set(row, (list = []));
      list.push({ id: s.id, shown: s.mine ? "mine" : s.status });
    }
    return secs;
  }, [seats]);
  const sectionNames = [...layout.keys()];
  const big = (seats?.length || 0) > BIG;
  const shownSections = big ? [sectionNames.includes(section) ? section : sectionNames[0]].filter(Boolean) : sectionNames;
  const selKey = selected.join(",");
  const secs = Math.max(0, Math.ceil(leftMs / 1000));
  const ga = ev?.mode === "ga";
  const soldOut = !!ev?.soldOut || place?.state === "sold_out";
  const canBuy = !hasQueue || (place?.state === "admitted" && !place.admissionOver);

  return (
    <Shell me={me} logout={logout}>
      <p><Link href="/">← All events</Link></p>
      {me === undefined ? <p className="muted">Loading…</p> : null}
      {me === null ? <><p className="muted">Log in or sign up to buy tickets for this event.</p><AuthForms onDone={setMe} /></> : null}
      {me && missing ? <div className="card">This event does not exist.</div> : null}
      {me && !missing ? (
        <>
          <div className="card">
            <h1>{ev ? ev.name : "Loading…"}</h1>
            {ev ? (
              <>
                <div className="muted">{ev.venueName ? `${ev.venueName} · ` : ""}{new Date(ev.startsAt).toLocaleString()} · {money(ev.priceCents)} per {ga ? "ticket" : "seat"}{ev.perUserLimit ? ` · at most ${ev.perUserLimit} per buyer` : ""}</div>
                <div className="counts">
                  <span><strong>{ev.counts.available}</strong> available</span><span><strong>{ev.counts.held}</strong> held</span><span><strong>{ev.counts.sold}</strong> sold</span>
                </div>
              </>
            ) : null}
          </div>

          <div className="error" data-testid="error" role="alert">{error}</div>

          {soldOut ? <div className="card" data-testid="sold-out"><h2>Sold out</h2>Every ticket for this event has been sold.</div> : null}

          {hasQueue && !soldOut ? (
            <div className="card" data-testid="waiting-room">
              <h2>Waiting room</h2>
              {place === undefined ? <span className="muted">Checking your place…</span> : null}
              {place === null ? (
                <div className="bar">
                  <span>This event is sold through a waiting room. Buyers are let in in the order they joined.</span>
                  <span className="spacer" />
                  <button data-testid="queue-join" onClick={joinQueue} disabled={busy}>Join the waiting room</button>
                </div>
              ) : null}
              {place ? (
                <div className="bar">
                  <span>Your place: <strong data-testid="queue-position">{place.position}</strong></span>
                  <span data-testid="queue-state" data-state={place.state}>
                    {place.state === "waiting" ? `Waiting${place.ahead !== undefined ? ` · ${place.ahead} ahead of you` : ""}. This page updates on its own.`
                      : place.admissionOver ? "Your time to buy is over." : "It is your turn: you can buy now."}
                  </span>
                </div>
              ) : null}
            </div>
          ) : null}

          {order ? (
            <div className="card confirm" data-testid="order-confirmation">
              <h2>You are going!</h2>
              Order <code>{order.orderId}</code> · {order.seats && order.seats.length ? "seats " : ""}{what(order)} · paid {money(order.amountCents)}
            </div>
          ) : null}

          {hold ? (
            <div className="card">
              <h2>Your {ga ? "tickets" : "seats"} are held</h2>
              <div className="bar">
                <span>{what(hold)} · <strong>{money(hold.amountCents)}</strong></span>
                <span>Time left: <span className="timer" data-testid="hold-timer">{Math.floor(secs / 60)}:{String(secs % 60).padStart(2, "0")}</span></span>
                <button data-testid="checkout" onClick={checkout} disabled={busy}>{busy ? "Working…" : "Pay now"}</button>
                <button className="secondary" data-testid="release" onClick={release} disabled={busy}>Release {ga ? "tickets" : "seats"}</button>
              </div>
            </div>
          ) : soldOut || !canBuy ? null : ga ? (
            <div className="card">
              <div className="bar">
                <label htmlFor="ga-quantity">Tickets</label>
                <select id="ga-quantity" data-testid="ga-quantity" style={{ width: 90 }} value={qty} onChange={(e) => setQty(+e.target.value)}>
                  {Array.from({ length: Math.min(MAX, ev?.perUserLimit || MAX) }, (_, i) => i + 1).map((n) => <option key={n} value={n}>{n}</option>)}
                </select>
                <span>{ev ? money(ev.priceCents * qty) : ""}</span>
                <span className="spacer" />
                <button data-testid="reserve" onClick={reserve} aria-disabled={busy}>Reserve {qty} ticket{qty > 1 ? "s" : ""}</button>
              </div>
            </div>
          ) : (
            <div className="card">
              <div className="bar">
                <span>{selected.length ? <>Selected: <strong>{selected.join(", ")}</strong>{ev ? <> · {money(ev.priceCents * selected.length)}</> : null}</> : `Click available seats to select them (up to ${MAX}).`}</span>
                <span className="spacer" />
                <button data-testid="reserve" onClick={reserve} aria-disabled={busy}>Reserve{selected.length ? ` ${selected.length} seat${selected.length > 1 ? "s" : ""}` : ""}</button>
              </div>
            </div>
          )}

          {resold ? (
            <div className="card confirm" data-testid="resale-confirmation">
              <h2>The ticket is yours</h2>
              Order <code>{resold.orderId}</code> · paid {money(resold.priceCents)}
            </div>
          ) : null}

          {listings.length ? (
            <div className="card" data-testid="listing-list">
              <h2>Resale</h2>
              <p className="muted">Tickets offered by other buyers.</p>
              <table>
                <tbody>
                  {listings.map((l) => (
                    <tr key={l.listingId} data-testid="listing" data-listing-id={l.listingId}>
                      <td>{l.seat || "General admission"}</td><td>{money(l.priceCents)}</td>
                      <td>{me && l.sellerId === me.id ? <span className="muted">your listing</span>
                        : <button className="secondary" data-testid="listing-buy" disabled={busy} onClick={() => buyListing(l)}>Buy</button>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : null}

          {ga ? null : <div className="card">
            <div className="legend">
              <span><i className="dot" style={{ background: "var(--ok)" }} />available</span><span><i className="dot" style={{ background: "var(--held)" }} />held</span>
              <span><i className="dot" style={{ background: "var(--sold)" }} />sold</span><span><i className="dot" style={{ background: "var(--mine)" }} />held by you</span>
            </div>
            {big ? (
              <div style={{ maxWidth: 260, marginBottom: 12 }}>
                <label htmlFor="section">Section</label>
                <select id="section" data-testid="section-select" value={shownSections[0] || ""} onChange={(e) => setSection(e.target.value)}>
                  {sectionNames.map((n) => <option key={n} value={n}>{n}</option>)}
                </select>
              </div>
            ) : null}
            {seats === null ? <p className="muted">Loading the seat map…</p> : (
              <div className="seat-map" data-testid="seat-map">
                {shownSections.map((name) => (
                  <div className="section" key={name}>
                    <h3>Section {name}</h3>
                    {[...layout.get(name)!.entries()].map(([row, list]) => {
                      const mineSel = selected.filter((x) => x.startsWith(`${name}-${row}-`)).join(",");
                      return <SeatRow key={row} row={row} seats={list} selected={selKey ? mineSel : ""} onPick={onPick} />;
                    })}
                  </div>
                ))}
              </div>
            )}
          </div>}
        </>
      ) : null}
    </Shell>
  );
}
