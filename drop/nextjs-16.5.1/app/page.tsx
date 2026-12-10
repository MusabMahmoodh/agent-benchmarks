"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { call, explain, money, type User } from "@/lib/client";
import { AuthForms, Shell, useSession } from "./Shell";

type Ev = { id: number; name: string; startsAt: string; priceCents: number };
type Order = { orderId: string; eventId: number; seats?: string[]; quantity?: number; ticketId?: string; amountCents: number; createdAt: string };
type Ticket = { ticketId: string; eventId: number; seat: string | null; status: "owned" | "listed"; faceCents?: number; listingId?: string; priceCents?: number };

function TicketRow({ t, eventName, onChange }: { t: Ticket; eventName: string; onChange: () => void }) {
  const [price, setPrice] = useState(((t.faceCents || 0) / 100).toFixed(2));
  const [error, setError] = useState(""); const [busy, setBusy] = useState(false);
  async function act(fn: () => Promise<{ status: number; json: { error?: string } }>) {
    if (busy) return;
    setBusy(true); setError("");
    const r = await fn();
    setBusy(false);
    if (r.status >= 200 && r.status < 300) onChange(); else setError(explain(r.json.error));
  }
  return (
    <tr data-testid="ticket" data-ticket-id={t.ticketId} data-status={t.status}>
      <td><Link href={`/events/${t.eventId}`}>{eventName}</Link></td>
      <td>{t.seat || "General admission"}</td>
      <td>{t.status === "listed" ? `Listed for ${money(t.priceCents || 0)}` : "Owned"}</td>
      <td>
        {t.status === "listed" ? (
          <button className="secondary" data-testid="listing-withdraw" disabled={busy} onClick={() => act(() => call("DELETE", `/api/listings/${t.listingId}`))}>Withdraw</button>
        ) : (
          <span className="bar">
            <input data-testid="listing-price" aria-label="Resale price in dollars" style={{ width: 90 }} inputMode="decimal" value={price} onChange={(e) => setPrice(e.target.value)} />
            <button className="secondary" data-testid="listing-create" disabled={busy}
              onClick={() => act(() => call("POST", `/api/tickets/${t.ticketId}/listings`, { priceCents: Math.round(Number(price) * 100) }))}>Resell</button>
          </span>
        )}
        {error ? <div className="error" role="alert">{error}</div> : null}
      </td>
    </tr>
  );
}

export default function Home() {
  const { me, setMe, logout } = useSession();
  const [events, setEvents] = useState<Ev[] | null>(null);
  const [orders, setOrders] = useState<Order[]>([]);
  const [tickets, setTickets] = useState<Ticket[]>([]);
  const [tick, setTick] = useState(0);
  const [error, setError] = useState("");

  useEffect(() => {
    if (!me) { setEvents(null); setOrders([]); setTickets([]); return; }
    let live = true;
    (async () => {
      const [e, o, t] = await Promise.all([call<{ events: Ev[] }>("GET", "/api/events"), call<{ orders: Order[] }>("GET", "/api/me/orders"), call<{ tickets: Ticket[] }>("GET", "/api/me/tickets")]);
      if (!live) return;
      if (e.status === 200) { setEvents(e.json.events); setError(""); } else setError(explain(e.json.error));
      if (o.status === 200) setOrders(o.json.orders);
      if (t.status === 200) setTickets(t.json.tickets);
    })();
    return () => { live = false; };
  }, [me, tick]);

  const names = new Map((events || []).map((e) => [e.id, e.name]));
  return (
    <Shell me={me} logout={logout}>
      {me === undefined ? <p className="muted">Loading…</p> : null}
      {me === null ? (
        <>
          <h1>Get your seat before it is gone</h1>
          <p className="muted">Sign up or log in to see the events on sale.</p>
          <AuthForms onDone={setMe} />
        </>
      ) : null}
      {me ? (
        <>
          <div className="card">
            <h2>Events</h2>
            {error ? <div className="error" data-testid="error" role="alert">{error}</div> : null}
            {events === null && !error ? <p className="muted">Loading events…</p> : null}
            {events && !events.length ? <p className="muted">No events are on sale yet.</p> : null}
            <ul className="event-list" data-testid="event-list">
              {(events || []).map((e) => (
                <li key={e.id}>
                  <Link href={`/events/${e.id}`} data-testid="event-item">
                    <span><strong>{e.name}</strong> <span className="muted">· {new Date(e.startsAt).toLocaleString()}</span></span>
                    <span className="price">{money(e.priceCents)}</span>
                  </Link>
                </li>
              ))}
            </ul>
          </div>
          {tickets.length ? (
            <div className="card">
              <h2>Your tickets</h2>
              <p className="muted">You can resell a ticket for at most the event's price cap.</p>
              <table data-testid="ticket-list">
                <thead><tr><th>Event</th><th>Seat</th><th>Status</th><th>Resale</th></tr></thead>
                <tbody>
                  {tickets.map((t) => <TicketRow key={t.ticketId + t.status} t={t} eventName={names.get(t.eventId) || `Event ${t.eventId}`} onChange={() => setTick((x) => x + 1)} />)}
                </tbody>
              </table>
            </div>
          ) : null}
          {orders.length ? (
            <div className="card">
              <h2>Your orders</h2>
              <table>
                <thead><tr><th>Order</th><th>Event</th><th>Seats</th><th>Paid</th><th>When</th></tr></thead>
                <tbody>
                  {orders.map((o) => (
                    <tr key={o.orderId}>
                      <td><code>{o.orderId}</code></td>
                      <td><Link href={`/events/${o.eventId}`}>{names.get(o.eventId) || `Event ${o.eventId}`}</Link></td>
                      <td>{o.seats && o.seats.length ? o.seats.join(", ") : `${o.quantity || 1} ticket${(o.quantity || 1) === 1 ? "" : "s"}`}{o.ticketId ? " (resale)" : ""}</td><td>{money(o.amountCents)}</td><td>{new Date(o.createdAt).toLocaleString()}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : null}
        </>
      ) : null}
    </Shell>
  );
}
