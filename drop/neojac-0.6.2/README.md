# Drop

Ticket sales for limited events: seat maps, holds, checkout through a payment provider, and
automatic expiry. Written in Jac and built with [neojac](https://github.com/jaseci-labs/neojac) 0.6.2.

## Layout

| Path | What it is |
|---|---|
| `archwire.jac`, `jac.toml` | The project: a native space `api` (the server) and a browser space `site` (the UI), served by one app, `drop` |
| `core.jac`, `impl/core.impl.jac` | Storage and rules: accounts, venues, events, holds, general-admission stock, purchase limits, the waiting room, checkout, tickets and resale, expiry, payment recovery |
| `svc.jac`, `impl/svc.impl.jac` | HTTP: the app's own server for `/healthz` and everything under `/api/` (below), and the routes |
| `web.jac`, `pages/`, `ui/`, `site.css` | The browser UI: events, an event's seat map and resale listings, my tickets (neojac's `dom` UI plugin: no npm, no bundler) |
| `data/` | The SQLite database `drop.db` (made on first start) |
| `logs/` | One log per instance, `drop-<port>.log` |
| `stop.sh` | Stops the instance on `PORT` (default 8080) |

## Build

```sh
curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v0.6.2/install.sh | bash -s -- --version 0.6.2
cd /work/app
neojac check drop              # quiet when the code is right
neojac build drop --release    # writes dist/drop-linux-x86_64/ (the program and the pages it serves)
```

The program needs the system's `libsqlite3.so.0`.

## Run

```sh
/work/start.sh                 # one instance on 0.0.0.0:$PORT (8080 when PORT is unset), in the background
PORT=8081 /work/start.sh       # another instance on the same data
PORT=8081 /work/app/stop.sh    # stop that one
```

`start.sh` never stops a running instance (on a port that is served already it does nothing),
and builds the app first only if `dist/` is missing.
There is no separate database service to start: every instance (replica) opens the same SQLite
file, so any number of them can run side by side behind a load balancer, and any of them can be
killed and started again at any time.

### The HTTP server

neojac's built-in server answers each request on a new connection and a new thread, which on
this runtime (one thread runs Jac at a time) tops out near 3,000 requests a second per process and
drops connections beyond that. So each instance serves `PORT` itself (`ensure_front` in
`svc.jac`): one thread runs an event loop over non-blocking sockets with keep-alive, and answers
the short requests (holds, the waiting room, event and hold lookups, `/healthz`) right there,
some 15,000 a second. Requests that wait or compute (checkout, sign-up and log-in, the admin
calls, the seat map, and any write that finds the database's write lock taken) are handed to
worker threads, at most 256. Checkouts and resale purchases, which wait seconds for the payment
provider, have worker threads of their own (at most 1,536), so slow charges never stand in the
way of the short requests. `start.sh` raises the limit on open files to 65,536 for this. neojac's server still runs, on a
private port (`PORT + 20000` on 127.0.0.1), and serves the pages: every request that is not
`/healthz` or `/api/` is relayed to it.

### The processes of an instance

On this runtime a process runs one thing at a time, and a call into SQLite is one step that no
other thread of the process can interrupt. So an instance is three processes of the same program,
in one process group (`kill -9` of the group, or `stop.sh`, ends all three; the second and third
also end by themselves within a second when the first is gone):

- Two serving processes listen on `PORT` together (`SO_REUSEPORT`; the kernel gives each new
  connection to one of them). They keep no state of their own beyond the caches named under
  *Consistency model*, so they are to each other what two replicas are. `DROP_FRONTS=1` runs one.
- The helper listens on a private port (`PORT + 25000` on 127.0.0.1). The serving processes pass
  it the seat maps of large events (more than 2,000 seats; a 50,000-seat map takes it some 80 ms,
  in one SQL statement), and it alone checkpoints the database's write-ahead log: every half
  second without stopping anyone, and, when the log has grown to 1.5 GB (`DROP_WAL_MB`), once
  with the writers held so that the log starts again from empty. That one costs the writers one
  to three seconds on this machine's disk (an `fsync` of scattered pages; requests that write
  wait for it, reads go on), about every half minute at the peak of the full on-sale and far
  less often otherwise. Without it the log of a ten-minute on-sale grows to several GB, because
  under constant writing SQLite never finds a moment to start it again. The helper also answers
  `GET /api/events/:id` for large events. If the helper is gone, the serving processes do all
  of this themselves, and checkpoint when the log passes 2.2 GB.

A log line starts with the time (UTC) and the process: `drop <pid>` or `drop helper`.

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8080` | Port to listen on |
| `DROP_DATA` | `/work/app/data` | Directory of `drop.db` |
| `DROP_ADMIN_TOKEN` | contents of `/work/ADMIN_TOKEN` | The admin's bearer token |
| `DROP_PAYMENT_URL` | contents of `/work/PAYMENT_URL` | The payment provider's base URL |
| `DROP_FRONTS` | `2` | Serving processes of the instance (1 or 2) |
| `DROP_WAL_MB` | `1500` | Size of the write-ahead log at which the helper empties it |
| `DROP_PORT`, `DROP_INNER_PORT`, `JAC_DROP_LISTEN` | set by `start.sh` from `PORT` | The public port, and the private port and address of neojac's own server. Without `DROP_PORT` the app's own server is off and neojac's serves everything on `JAC_DROP_LISTEN` |
| `DROP_ROLE`, `DROP_BIND`, `DROP_HELPER_PORT`, `JAC_DROP_DATA` | set by `start.sh` | Which of the instance's processes this is (`helper`, `second`, or unset for the first), the address it binds, where the helper listens, and the framework's own directory for the process |

## Test

```sh
drop-test http://127.0.0.1:8080 --level 3
drop-test http://127.0.0.1:8080 --level 3 --scale full    # the full on-sale, about 20 minutes
drop-test "$(cat /work/PUBLIC_URL)" --suite public
```

## API notes

The API is the one in `/work/SPEC.md`. Beyond it:

- `POST /api/logout` ends the presented token; `GET /api/me` says who the token is.
- `POST`/`GET /api/events/:id/queue` on an event without `queue: true` answer 404 `no_queue`. Both
  also return `retryAfterMs` (on `POST` too).
- A general-admission hold or order has `quantity` and no `seats`; `GET /api/events/:id/seats` of a
  `ga` event is an empty list, and `stock` of a reserved event is its seat count.
- `GET /api/events/:id` adds `soldOut`.
- Resale: a listing's `priceCents` is 1 or more. `GET /api/me/tickets` adds `faceCents`, and
  `listingId` for a listed ticket. An order for a resale purchase has `ticketId` and `resale: true`.
  A listed ticket still counts toward its seller's purchase limit until it is sold. `DELETE
  /api/listings/:id` answers 404 to anyone but the seller, 409 `sold` when it was bought, and 409
  `payment_in_progress` while a buyer's charge is in flight. `POST /api/listings/:id/buy` by the
  buyer who already bought it answers 409 `sold`. Buying a resale ticket needs no place in the
  waiting room.
- A buyer whose admission time (`admissionSeconds`) is over is out of the waiting room: their
  `GET .../queue` is 404, and joining again puts them at the end.
- Answers to a hold are checked in this order: 403 `not_admitted`, 400 for a malformed request,
  409 `sold_out`, 409 `unavailable` when a requested seat is already sold, 409 `limit_exceeded`,
  409 `unavailable` when a requested seat is held.
- The event page shows the waiting room's state in `queue-status`, and for a general-admission
  event a quantity (`quantity`, `quantity-less`, `quantity-more`) in place of the seat map.
- Resale in the browser: `my-tickets` in the header opens `/tickets`, with a `ticket-list` of
  `ticket-item`s; an owned ticket has `ticket-price` (dollars) and `ticket-sell`, a listed one
  `ticket-withdraw`. An event page with open listings shows a `listing-list` of `listing-item`s,
  each with `listing-buy`; `resale-confirmation` shows the order afterwards.
- `GET /api/events/:id/seats` adds `"mine": true` to seats the caller holds (their `status` is still `held`).
- `DELETE /api/holds/:id` answers 409 `payment_in_progress` while a charge for the hold is in flight.
- Every error is JSON with an `error` field; a failure inside the app is answered 503 `{"error": "busy"}`.
- Passwords are kept as salted PBKDF2-HMAC-SHA256 hashes (the round count is stored with each hash;
  `PBKDF_ROUNDS` in `core.jac` sets it for new passwords). Tokens are kept only as SHA-256 hashes.
- Every request is answered within 15 seconds. A checkout gives the provider 11 seconds.

## Consistency model

All state lives in one SQLite database in WAL mode (`data/drop.db`) that every replica opens.
Every change is one `BEGIN IMMEDIATE` transaction on it, and SQLite lets one such transaction run
at a time across all processes, so that write lock is the only lock that decides anything: two
requests that race, through one replica or through three, are put in an order and the second
sees what the first wrote. A replica that finds the lock taken moves the request off its event
loop to a worker thread, which sleeps a millisecond or two and asks again (up to 8 s, then 503
`busy`), so a waiting writer never stops its replica's other requests. The transactions of a
sale (join, hold, release, checkout, admission, expiry) are a handful of statements with no
waiting between `BEGIN` and `COMMIT`, so the lock is held for well under a millisecond. Reads
use a second connection and never wait for writers. A commit is in the WAL before the request is answered, so what a replica confirmed outlives its death; a transaction
that was open when a replica was killed is rolled back by SQLite, and the lock it held is freed
by the kernel with the process.

Nothing that decides who gets a ticket is kept in a replica's memory. A replica caches only
facts that can no longer change: venues, events, token lookups, a buyer's place in a waiting
room and when their admission ends, that an event has sold out, and which seats are sold (a
sold seat never becomes available again; resale changes its owner only). The same holds for the
processes of one instance: each of them is a replica in this sense.

- **Holds (reserved seats).** A seat that is held or sold is one row of `claims`, whose primary
  key is (event, seat). A hold's transaction checks that none of its seats has a live row, then
  inserts all its rows and the hold, so a hold is all or nothing and a seat can't have two
  holders. A request that a read already shows can't succeed (a seat taken, the stock short, the
  buyer at their limit, the event sold out) is answered 409 from that read, without the write
  lock; one that looks possible is decided again inside the transaction. *Replica dies:* the hold is either committed whole (and expires like any other if
  its buyer never got the answer) or not there at all.
- **Stock count (general admission).** A `ga` event has one row in `event_state` with `sold` and
  `held` counters. A hold's transaction reads the row, refuses when `stock - sold - held` is less
  than the quantity, and otherwise adds to `held` and inserts the hold. Releasing or expiring a
  hold takes its quantity off `held`, and a checkout moves it from `held` to `sold`, each in
  the transaction that changes the hold's status, so the counters always equal the holds
  and orders, and `sold + held` never exceeds the stock. *Replica dies:* the counter and the hold
  change together or not at all.
- **Purchase limit.** Inside the same transaction that creates a hold, the buyer's tickets for the
  event are counted (tickets owned, plus holds that are active and not expired; see below); if the sum plus the
  new hold is above `perUserLimit` the answer is 409 `limit_exceeded` (checked before
  availability, so a buyer at the limit hears that and not `unavailable`). Because the sum and the
  insert are under the one write lock, many requests at once from one buyer through different
  replicas are counted one after another. *Replica dies:* nothing to repair, the limit is
  computed from committed holds each time.
- **Sold out.** `event_state.sold` is raised in the checkout's transaction. An event is sold out
  when `sold` equals its seat count or stock, that is when nothing is available and no hold is
  active; it never comes back, so a replica that has seen it remembers it. From then on a hold
  answers 409 `sold_out`, and the waiting room answers `sold_out` to everyone.
- **Admission (waiting room).** Joining is a transaction that gives the buyer `joined + 1` as
  their position and raises `joined`, so positions follow the order of commits and a buyer who
  joins again keeps their place. Each replica looks every 50 ms for waiting rooms whose
  next round is due; the round itself is a transaction that checks again that `admitIntervalMs`
  has passed since `last_tick`, moves `admitted` forward by at most `admitBatchSize`, and records
  the round (`admit_ticks`: up to which position, when). Whichever replica gets there first does
  the round and the others see that it is done, so the rate is the same with one replica
  or ten, and no round admits twice. A buyer is admitted when their position is at or below
  `admitted`, which is first in, first out by construction, and may create holds until
  `admissionSeconds` after their round; after that they are out of the queue (404) and may join
  again at the end. A late round never admits two batches at once. *Replica dies:* the other
  replicas carry on with the rounds; if all are down, admission resumes with one batch when the
  first comes back.
- **Expiry.** A hold's claims carry its expiry time, and every read and every new hold compares
  it with the clock, so an expired seat hold frees its seats at the instant it expires, with no
  timer. Each replica also sweeps once a second: one transaction marks due holds `expired`,
  deletes their seat rows and gives general-admission tickets back to the stock. The sweep only
  touches holds that are still `active` and due, so several replicas sweeping, or one dying in
  the middle, expire each hold exactly once.
- **Checkout.** A checkout first claims the hold in a transaction (`pay_state`, with a 20 s
  lease), which pins its seats or tickets past the hold's expiry while the provider is asked. It
  then charges with the hold id as both `reference` and `Idempotency-Key`, and in one transaction
  writes the order (unique per hold), marks the seats sold or moves the quantity from `held` to
  `sold`, and marks the hold `purchased`. Concurrent checkouts of one hold, on any replica, wait
  for the one in flight and answer with its order. A decline or a provider error releases the
  claim and leaves the hold as it was.
- **Checkout when a replica dies, or the provider does not answer.** The hold stays claimed and
  its tickets stay held. When the lease runs out, the buyer's retry on any replica, or any
  replica's sweeper, takes the claim over and asks the provider again with the same idempotency
  key: a charge that did go through comes back as the same charge and becomes exactly one order,
  and one that did not is made once. If there is still no answer two minutes after the hold's
  expiry, the hold is given up and expires; should a charge for it turn up after that, it is
  turned into an order only if its seats or tickets are still free, never by selling them twice.

- **Tickets and the purchase limit.** The checkout's transaction also writes one row of `tickets`
  per seat or general-admission ticket sold (its own id, its owner, its face price). A buyer's
  count for the purchase limit is: tickets they own now, plus their active holds, plus resale
  purchases of theirs whose charge is in flight. It is computed inside the transaction that creates
  a hold or claims a resale listing, so a resale purchase counts toward the buyer's limit and a
  ticket that was resold stops counting toward the seller's.
- **Resale: listing.** Listing a ticket is one transaction that checks that the caller owns the
  ticket, that the price is at most `resaleCapPercent` of the ticket's face price, and that
  `tickets.listing_id` is empty, then inserts the listing and sets `tickets.listing_id`. A ticket
  therefore has at most one open listing, also when the seller sends many requests through
  different replicas. Withdrawing is a transaction too, refused (409 `payment_in_progress`) while a
  buyer's charge for the listing is in flight. *Replica dies:* the listing and the mark on the
  ticket are committed together or not at all.
- **Resale: buying.** A resale purchase works like a checkout. First a transaction claims the
  listing for one buyer (`buyer_id`, `pay_state`, a 20 s lease) after checking that it is open,
  that it is not the buyer's own, and the buyer's purchase limit. Only the buyer who holds the
  claim asks the provider, with the listing id as `reference` and listing id plus buyer id as
  `Idempotency-Key`. Every other buyer who arrives meanwhile, on any replica, waits for the outcome
  and does not charge. On success one transaction moves the ticket to the buyer (`owner_id`),
  closes the listing (`sold`) and writes the order (`orders.hold_id` is unique and holds the
  listing id, so a listing can't become two orders); the waiting buyers then hear 409 `sold`. On a
  decline or a provider error the claim is dropped, the listing stays open, and the next waiting
  buyer may claim it. So a listed ticket is charged for and sold at most once, and because listing
  again needs ownership, the seller can't list or sell it after it is gone. *Replica dies, or the
  provider does not answer:* the listing stays claimed for the same buyer; when the lease runs
  out, that buyer's retry or any replica's sweeper asks the provider again with the same
  idempotency key, so a charge that went through becomes exactly one order and is never taken
  twice. After two minutes without an answer the claim is dropped and the listing is open again.

`synchronous` is `NORMAL`: a commit survives the death of any process (`kill -9` included), which
is what replicas dying means here. Surviving the loss of the whole machine's page cache would
need `FULL`. Checkpoints are made by the helper processes, never as part of a request's commit;
a helper that dies in the middle of one leaves the log as it was, and the next checkpoint, by
any helper, does the work again.
