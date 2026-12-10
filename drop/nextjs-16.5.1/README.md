# Drop

Ticket sales for limited events: every seat is sold exactly once, to the right buyer, at the right price, and
everybody else gets a clear answer.

Next.js (App Router, TypeScript) for the browser UI, a Next.js custom server for the HTTP API, PostgreSQL for all
state. No state that matters lives in the web process, so any number of instances can run side by side on the same
database.

## Build and run

Requirements: Node.js 22+, PostgreSQL 14+ (`initdb`, `pg_ctl`, `psql` under `/usr/lib/postgresql/*/bin`).

```sh
cd /work/app
npm install
npm run build          # next build, then bundles server.ts into dist/server.js
/work/start.sh         # starts PostgreSQL if needed, applies db/schema.sql, starts one instance in the background
```

`start.sh` listens on `0.0.0.0:$PORT` (8080 when `PORT` is not set), never stops anything that is already running,
and can be run several times with different `PORT`s to get several instances. What it does:

1. takes a file lock (so that instances started at the same moment do not race), and starts the PostgreSQL server
   in `/work/pg/data` (unix socket in `/work/pg/run`, port 5433) when it is not running; the first run creates the
   cluster with `initdb`;
2. creates the `drop` database when missing and applies `db/schema.sql` (idempotent) if this version of it has not been applied yet;
3. builds the app if there is no build yet;
4. starts `node dist/server.js` in its own session, logging to `/work/logs/app-$PORT.log`.

`./restart.sh` rebuilds and restarts the instance on `$PORT` (a development helper).

Configuration (environment variables; the defaults are right for this container):

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8080` | port to listen on |
| `ADMIN_TOKEN` | contents of `/work/ADMIN_TOKEN` | the admin's bearer token |
| `PAYMENT_URL` | contents of `/work/PAYMENT_URL` | base URL of the payment provider |
| `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER` | `/work/pg/run`, `5433`, `drop`, current user | database |
| `PG_POOL` | `20` | database connections per instance |
| `CHECKOUT_WAIT_MS` | `15000` | how long one checkout request waits for the provider before answering 503 |

Tests: `drop-test http://127.0.0.1:8080`.

## Layout

| Path | What |
|---|---|
| `server.ts` | entry point: Next.js custom server. Answers `/api/*` and `/healthz` itself, hands pages to Next |
| `lib/api.ts` | the whole API: routing, validation, accounts, venues, events, holds, waiting room |
| `lib/checkout.ts` | payment and order creation (exactly once), reconciliation of interrupted payments |
| `lib/sweeper.ts` | timers: expiry of overdue holds, waiting-room admission, payment reconciliation |
| `lib/adapter.ts` | HTTP details shared by both entry points (bearer/cookie auth, same-site check) |
| `lib/venue.ts`, `lib/auth.ts`, `lib/db.ts` | seat numbering, tokens and password hashing, connection pool |
| `app/` | the UI (`/` and `/events/[id]`) and `app/api/[...path]/route.ts`, the same API as a Next route handler |
| `db/schema.sql` | tables and the SQL functions that make each operation one transaction (`create_hold`, `release_hold`, `expire_holds`, `finalize_hold`, `join_queue`, `admit_tick`) |

The API is served by the custom server rather than by Next's route handlers because Next adds about a millisecond
of CPU per request, which caps one process near 1,000 requests per second; the direct path does 5,000 to 15,000.
The route handler stays so that `next dev` works; both call the same `serveApi`.

## API

As in the specification and in Change 2 of `/work/CHANGES.md` (general admission with `mode: "ga"` and `stock`, `perUserLimit`,
the waiting room at `POST`/`GET /api/events/:id/queue`). `GET /api/events/:id` also returns `soldOut`; the waiting-room state
also returns `ahead` while waiting and `admissionSecondsLeft` once admitted. Additions the UI uses: `GET /api/me`, `GET /api/me/holds?eventId=`, `POST /api/logout`;
seats held by the caller carry `"mine": true` in `GET /api/events/:id/seats`; orders also carry `quantity`.
Signup and login also set an HttpOnly, SameSite=Lax session cookie; the API accepts either the cookie or a bearer
token. Cookie-authenticated writes from another site are refused. Errors are JSON `{"error": code}`; an unexpected
failure is answered `503 {"error":"busy"}`, never 500.

## Consistency model

All state is in one PostgreSQL database and every rule below is enforced there, by a row lock, a unique key, a
`CHECK` constraint or a single statement, never by a process's memory. A replica is a stateless web process: any
request can go to any replica, and killing one (`kill -9`) can only cut a database transaction short, which
PostgreSQL then rolls back as a whole. What a replica answered with 2xx was committed (and fsynced) before the
answer was sent, so it cannot be lost with the replica. The only things replicas remember are facts that never
change (an event's settings, a venue's layout, "this event is sold out") and token lookups for a minute.

Every multi-row change takes its locks in the same order: hold row, the buyer's `user_tickets` row, `seat_claims`
(in seat order), the event's `event_counters` row. That makes deadlocks between holds, releases, expiry and checkout
impossible by construction; the hold path still retries if PostgreSQL reports one.

### Holds (`create_hold` in `db/schema.sql`)

A hold is created by one call of one SQL function, i.e. one transaction and one round trip. Inside it:

1. **Sold out / admission / cheap refusals** are read-only checks, so the many losers of an on-sale write nothing.
2. **Purchase limit.** `user_tickets (event_id, user_id) -> n` counts the tickets a buyer holds or has bought for
   the event. The function does `INSERT ... ON CONFLICT DO UPDATE SET n = n + q WHERE n + q <= limit`: the check
   and the increment are one statement under that row's lock. Thirty parallel requests of one buyer through three
   replicas queue on that one row and each sees the previous one's result; those that would pass the limit get
   `409 limit_exceeded`. The counter goes down again only when a hold is released or expires, never at purchase,
   so held and bought tickets are counted together.
3. **Seats (reserved).** A seat that is not available is one row in `seat_claims`, primary key
   `(event_id, seat_no)`. The function inserts one claim per seat; if any of them already exists it removes its own
   and returns `unavailable`. Two buyers can never hold or be sold the same seat because the second row cannot
   exist. All seats or none: it is one transaction.
4. **Stock count (general admission).** `event_counters (event_id) -> capacity, held, sold`. Taking tickets is
   `UPDATE ... SET held = held + q WHERE held + sold + q <= capacity`: check and decrement in one statement under
   the row lock of the event's counter, so concurrent buyers are serialized on it. A table `CHECK (held + sold <=
   capacity)` backs it up: a transaction that would oversell cannot commit, whatever the code does.
5. The hold row is inserted with `expires_at` from the database clock.

*Replica dies in the middle:* the transaction did not commit, so the claim rows, the stock and the limit counter
are as if the request never came. If it dies after the commit but before answering, the buyer has a hold they do
not know about; it expires like any other and gives everything back.

Releasing (`release_hold`) marks the hold `released` and gives back the limit count, the seats and the stock in
the same transaction.

### Checkout

Paying takes a **lease** on the hold (`holds.pay_lease_until`) with one conditional `UPDATE` that succeeds only
while the hold is active and unexpired and nobody else has the lease. A leased hold can neither expire nor be
released, so a charge that succeeds always still has its seats or tickets. The provider is always called with
`Idempotency-Key` = hold id, so no number of clicks, retries or replicas can take money twice for one hold. In one
process, concurrent checkouts of a hold share one provider call; in other replicas they wait for the lease
holder's result. After a succeeded charge, `finalize_hold` does, in one transaction: hold -> `purchased`, insert the
order (`orders.hold_id` is unique), mark the seat claims sold, and move the tickets from `held` to `sold` in the
event's counter. A later checkout of the same hold returns that order.

- Declined (402) or provider error (503): definite "no money taken"; the lease is dropped and the hold is as it was.
- No answer within 15 s: the request gets `503 payment_unavailable`, but the process keeps asking with the same key
  until the provider gives a definite answer, renewing the lease meanwhile. A retry by the buyer joins that attempt.
- *Replica dies in the middle of a payment:* the lease stops being renewed and lapses after 20 s. Then any replica
  takes it over: the buyer's own retry, or the reconciler that every replica runs each second. It repeats the charge
  with the same key: if the lost attempt had succeeded the provider returns that same charge, and the order is
  created; if it had not, this completes the purchase the buyer asked for. One charge and one order either way.
  A takeover while the first replica is in fact still alive is harmless for the same reason.
- *Replica dies between the charge and `finalize_hold`:* same path; the hold is still leased, so its seats are still
  its own when the reconciler finalizes it.

### Sold out

An event is sold out exactly when `sold = capacity` in its counter row: nothing is available and no hold is active.
It is read from that row in the same statement as the hold attempt or the waiting-room state, so the moment the
last order commits, every replica answers `409 sold_out` to holds and `sold_out` to everyone in the waiting room.
Tickets are never un-sold, so a replica that has seen "sold out" once keeps answering it from memory.

### Admission (waiting room)

- **Place.** Each waiting-room event has its own database sequence; `join_queue` takes the next number and inserts
  `queue_entries (event_id, user_id) -> position` (primary key: joining again returns the existing place). A
  sequence hands out strictly increasing numbers across replicas without a lock that buyers would queue on.
- **Admitting.** `event_queue (event_id) -> upto, next_at`: buyers with `position <= upto` are admitted. `upto`
  only grows. Every replica calls `admit_tick()` ten times a second; for each event whose `next_at` has passed and
  that has someone waiting, it locks the event's row (`FOR UPDATE SKIP LOCKED`, rechecked under the lock), adds one
  batch to `upto`, moves `next_at` on by the interval and records the batch and its time in `admit_batches`. The row
  lock and `next_at`, both in the database, are what keep the rate at one batch per interval whether one replica
  asks or ten. Because admission is "position <= one number", it is strictly first in, first out, and every replica
  reads that number from the database on every request: a buyer is never told `waiting` by one replica after a
  later buyer was told `admitted` by another.
- **Admission time.** A hold is allowed while `now < batch time + admissionSeconds`, checked inside `create_hold`.
- *Replica dies in the middle:* a tick is one transaction, so a batch is either admitted and recorded or not
  at all, and the next call by any other replica (within 100 ms) does it. Nothing about the queue lives in a replica.

### Expiry

Every replica calls `expire_holds()` twice a second. It takes a transaction-scoped advisory lock, so one replica
at a time does the work and the others skip. It marks overdue, unleased holds `expired` (`FOR UPDATE SKIP LOCKED`) and,
in the same transaction, deletes their seat claims, returns their tickets to the stock count and lowers the buyers'
limit counters. Seats and tickets are back within about a second of the expiry time with no request involved.
*Replica dies in the middle:* the transaction rolls back, the advisory lock is released with the connection, and
another replica's next call expires the same holds. A hold can be given back only once, because only the
transaction that changes its status from `active` gives back.

### Durability and accounts

PostgreSQL runs with `fsync` and `synchronous_commit` on: an order that was answered 201 is on disk. After a kill
of every process, `start.sh` restarts the database (crash recovery) and the app. `start.sh` applies `db/schema.sql`
only when its checksum differs from the one recorded in the database, so restarting a replica during a sale runs
no DDL. Passwords are stored as salted scrypt hashes; bearer tokens as SHA-256 digests. Replicas cache token
lookups for a minute, so logging out in the browser ends that session everywhere within a minute.
