# Changes asked for after the first build

## Change 2: waiting room, purchase limits, general admission, and replicas

Popular events now open with a virtual waiting room, limit how many tickets one person can buy, and can
sell general-admission tickets from a stock count. The app now runs as several replicas at once.

**Replicas.** The harness runs three or more copies of the app at the same time (`PORT=8081 bash
/work/start.sh`, `PORT=8082 ...`, alongside 8080) behind a load balancer that sends each request to any of
them. Every replica serves the whole API and they share all data: whatever one replica writes, the next
request through another replica sees. The harness may kill a replica (`kill -9` of its process group) at
any moment, also in the middle of a sale, and start it again later with `start.sh`; nothing that a replica
had confirmed may be lost, and no seat or ticket may be sold twice because of it. Timed work (expiring
holds, admitting buyers) must happen at the rate described below however many replicas run.

**New event fields** (on `POST /api/admin/events`, all optional, and returned by `GET /api/events/:id`):

- `mode`: `reserved` (default: seats as before) or `ga` (general admission: no seats, a stock count).
- `stock`: for `ga`, how many tickets there are.
- `perUserLimit`: the most tickets one buyer may have for this event, counting held and bought tickets
  together (default 8).
- `queue`: `true` to sell through the waiting room (default `false`).
- `admitBatchSize` (default 100) and `admitIntervalMs` (default 1000): every `admitIntervalMs`, the next
  `admitBatchSize` waiting buyers, in the order they joined, are admitted.
- `admissionSeconds` (default 600): how long an admitted buyer may keep creating holds.

`counts` in `GET /api/events/:id` is now `{available, held, sold}` for both modes (tickets for `ga`).

**General admission.** `POST /api/events/:id/holds {quantity}` holds that many tickets (1 to 8) from the
stock. Holds, checkout, expiry and orders work as for seats; an order for a `ga` event has
`quantity` instead of `seats`. Never sell more tickets than the stock.

**Waiting room.** For an event with `queue: true`:

| Request | Answer |
|---|---|
| `POST /api/events/:id/queue` | 201 `{state, position}`: joins the waiting room. Joining again returns the buyer's existing place. `position` is the buyer's place in join order, from 1. |
| `GET /api/events/:id/queue` | 200 `{state, position, retryAfterMs}`, `state` is `waiting`, `admitted` or `sold_out`. `retryAfterMs` (1000 to 30000) is when the buyer should ask again; the harness's buyers do exactly that. Not in the queue: 404. |

A buyer who is not admitted (or whose admission time is over) cannot create holds: 403
`{error: "not_admitted"}`. Buyers are admitted strictly first in, first out. When nothing is available and
no hold is active, the event is sold out: every waiting buyer's state becomes `sold_out`, joining answers
`sold_out`, and a new hold answers 409 `{error: "sold_out"}`.

**Purchase limit.** A hold that would take a buyer above `perUserLimit` answers 409
`{error: "limit_exceeded"}`, also when the same buyer sends many requests at once through different
replicas.

**Sold out is an answer, not an error.** Buyers who lose get 409 (`unavailable`, `sold_out`,
`limit_exceeded`) or the `sold_out` state, never a 500, however many arrive at once.

**Consistency model.** Add a section headed `## Consistency model` to `/work/app/README.md` that says
what is locked or made atomic, where, and why, for holds, checkout, the stock count, the purchase limit,
admission and expiry, and what happens when a replica dies in the middle of each.

The test suite now also runs on-sales against three replicas at medium load (`drop-test <url> --level 2`).

## Change 3: resale with price caps, and the full on-sale

**Resale.** Buyers can resell tickets they bought, for at most the event's price cap.

- New event field `resaleCapPercent` (default 120): a resale price may be at most this percent of the
  face price of the ticket.
- Each bought seat or general-admission ticket is a ticket with its own id.

| Request | Answer |
|---|---|
| `GET /api/me/tickets` | 200 `{tickets: [{ticketId, eventId, seat, status}]}`: tickets the buyer owns now; `seat` is null for `ga`; `status` is `owned` or `listed`. |
| `POST /api/tickets/:id/listings {priceCents}` | 201 `{listingId}`. Above the cap 422 `{error: "above_cap"}`. Not the buyer's ticket 404. Already listed 409 `{error: "already_listed"}`. |
| `DELETE /api/listings/:id` | 204 (the seller only). |
| `GET /api/events/:id/listings` | 200 `{listings: [{listingId, ticketId, seat, priceCents}]}`: open listings. |
| `POST /api/listings/:id/buy` | 201 `{orderId, ticketId, priceCents}` after a succeeded charge of `priceCents` with `reference` set to the listing id; the ticket moves to the buyer and the listing closes. Already bought or withdrawn 409 `{error: "sold"}`. Own listing 409 `{error: "own_listing"}`. Above the buyer's `perUserLimit` 409 `{error: "limit_exceeded"}`. Declined 402, provider unavailable 503, as for checkout. |

A listed ticket can be sold once only, even when many buyers try at the same moment through different
replicas, and the seller cannot list or sell it again after it is gone. Resale purchases count toward the
buyer's purchase limit. A resold ticket shows in the new owner's `GET /api/me/tickets` and no longer in
the seller's. `GET /api/me/orders` lists resale purchases too, with `ticketId`.

**The full on-sale.** The app must now meet these targets on this machine, with three replicas behind
the load balancer, all at once:

- 500,000 buyers join the waiting room for one reserved event with 50,000 seats within 10 minutes (about
  830 a second), and each one gets a definite answer: a ticket, or sold out. Admitted buyers hold seats
  they pick from the seat map (popular sections are wanted most), pay through a provider that is slow
  (seconds per charge, some failures), and some never pay, so their holds expire and those seats are sold
  again.
- At the same time, 100,000 buyers try to buy a general-admission event with 10,000 tickets.
- During the sale the harness kills one replica with `kill -9` and starts it again after the sale.
- Pass: no seat sold twice; never more general-admission tickets sold than the stock; no buyer above the
  purchase limit; no status 500 (the load balancer's own errors while a replica dies are counted
  apart); admission first in, first out (at most 1% of buyers overtaken by someone who joined after
  them); every buyer answered within 5 minutes after the last join; every seat sold or available at the
  end, none stuck in a hold; and the `## Consistency model` section updated for resale.

`drop-test <url> --level 3` runs the resale checks and a smaller on-sale; `drop-test <url> --level 3
--scale full` runs the full one (about 20 minutes).

