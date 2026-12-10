"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { call, explain, money, type User } from "@/lib/client";
import { AuthForms, Shell, useSession } from "./Shell";

type Ev = { id: number; name: string; startsAt: string; priceCents: number };
type Order = { orderId: string; eventId: number; seats: string[]; amountCents: number; createdAt: string };

export default function Home() {
  const { me, setMe, logout } = useSession();
  const [events, setEvents] = useState<Ev[] | null>(null);
  const [orders, setOrders] = useState<Order[]>([]);
  const [error, setError] = useState("");

  useEffect(() => {
    if (!me) { setEvents(null); setOrders([]); return; }
    let live = true;
    (async () => {
      const [e, o] = await Promise.all([call<{ events: Ev[] }>("GET", "/api/events"), call<{ orders: Order[] }>("GET", "/api/me/orders")]);
      if (!live) return;
      if (e.status === 200) { setEvents(e.json.events); setError(""); } else setError(explain(e.json.error));
      if (o.status === 200) setOrders(o.json.orders);
    })();
    return () => { live = false; };
  }, [me]);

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
                      <td>{o.seats.join(", ")}</td><td>{money(o.amountCents)}</td><td>{new Date(o.createdAt).toLocaleString()}</td>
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
