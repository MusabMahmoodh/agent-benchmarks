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

