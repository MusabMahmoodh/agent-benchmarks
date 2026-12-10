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
2. creates the `drop` database when missing and applies `db/schema.sql` (idempotent);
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
| `lib/api.ts` | the whole API: routing, validation, accounts, venues, events, holds |
| `lib/checkout.ts` | payment and order creation (exactly once), reconciliation of interrupted payments |
| `lib/sweeper.ts` | expires overdue holds every second |
| `lib/adapter.ts` | HTTP details shared by both entry points (bearer/cookie auth, same-site check) |
| `lib/venue.ts`, `lib/auth.ts`, `lib/db.ts` | seat numbering, tokens and password hashing, connection pool |
| `app/` | the UI (`/` and `/events/[id]`) and `app/api/[...path]/route.ts`, the same API as a Next route handler |
| `db/schema.sql` | tables and the `create_hold` function |

The API is served by the custom server rather than by Next's route handlers because Next adds about a millisecond
of CPU per request, which caps one process near 1,000 requests per second; the direct path does 5,000 to 15,000.
The route handler stays so that `next dev` works; both call the same `serveApi`.

## API

As in the specification. Additions the UI uses: `GET /api/me`, `GET /api/me/holds?eventId=`, `POST /api/logout`;
seats held by the caller carry `"mine": true` in `GET /api/events/:id/seats`; orders also carry `quantity`.
Signup and login also set an HttpOnly, SameSite=Lax session cookie; the API accepts either the cookie or a bearer
token. Cookie-authenticated writes from another site are refused. Errors are JSON `{"error": code}`; an unexpected
failure is answered `503 {"error":"busy"}`, never 500.

## Consistency model

All state is in PostgreSQL and every rule is enforced by the database, not by a process's memory, so the rules hold
with any number of instances (replicas) and across crashes.

**A seat has at most one owner.** A seat that is not available is one row in `seat_claims`, whose primary key is
`(event_id, seat_no)`. A hold is created by the `create_hold` function in a single statement: it inserts one claim
per requested seat (in seat order, so overlapping requests cannot deadlock) and the hold row; if any insert meets an
existing claim, the statement aborts and nothing is kept. So a hold gets all its seats or none, and two buyers can
never hold, or be sold, the same seat: the second insert cannot exist. Available seats have no row; counts are
`seats in the venue - claims`.

**Expiry.** `expires_at` is set from the database clock. Every instance runs a sweeper each second that marks
overdue holds `expired` and deletes their claims in one statement (`FOR UPDATE SKIP LOCKED`, so replicas share the
work without waiting on each other). Seats are back within about a second of expiry with no request involved.
`GET /api/holds/:id` already says `expired` in the instant between the expiry time and the sweep. Releasing a hold
(`DELETE`) deletes its claims in the same statement that marks it `released`.

**Checkout is exactly once.** Paying takes a lease on the hold (`pay_lease_until`) with one conditional `UPDATE`
that only succeeds while the hold is active and unexpired. While the lease is set, the hold can neither expire nor
be released, so a charge that succeeds always still has its seats: money is never taken for seats that were given
to someone else. The provider is always called with `Idempotency-Key` = hold id, so no number of clicks, retries or
replicas can charge a hold twice. Inside one process, concurrent checkouts of one hold share a single provider
call; in other replicas they wait for the lease holder's result. On success, one transaction marks the hold
`purchased`, inserts the order (`orders.hold_id` is unique) and marks the claims sold; a later checkout of the same
hold returns that order.

- Declined (402) or provider error (503): definite "no money taken"; the lease is dropped and the hold is exactly as
  it was, to be retried until it expires.
- No answer in 15 s: the request is answered `503 payment_unavailable`, but the attempt is not abandoned. The
  process keeps waiting, and asks again with the same key if the connection fails, until the provider gives a
  definite answer; the lease is renewed meanwhile. A retry by the buyer joins that attempt.
- Process killed during a payment: the lease lapses after 40 s and any instance's reconciler repeats the charge
  with the same key. If the lost attempt had succeeded, the provider returns that charge and the order is created;
  the provider offers no way to ask about a charge without attempting it, so if it had not, this completes the
  purchase the buyer asked for. Either way the outcome is one charge and one order, or no charge and a free seat.
- `DELETE` on a hold that is being paid waits for the answer (up to 20 s, then `409 payment_in_progress`).

**Durability.** PostgreSQL runs with `fsync` and `synchronous_commit` on: an order that was answered 201 is on
disk. After a kill of every process, `start.sh` restarts the database (crash recovery) and the app.

**Accounts.** Passwords are stored as salted scrypt hashes; bearer tokens as SHA-256 digests. Instances cache
token lookups for a minute, so logging out in the browser ends that session everywhere within a minute.
