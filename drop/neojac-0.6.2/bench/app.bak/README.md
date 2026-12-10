# Drop

Ticket sales for limited events: seat maps, holds, checkout through a payment provider, and
automatic expiry. Written in Jac and built with [neojac](https://github.com/jaseci-labs/neojac) 0.6.2.

## Layout

| Path | What it is |
|---|---|
| `archwire.jac`, `jac.toml` | The project: a native space `api` (the server) and a browser space `site` (the UI), served by one app, `drop` |
| `core.jac`, `impl/core.impl.jac` | Storage and rules: accounts, venues, events, holds, checkout, expiry, payment recovery |
| `svc.jac`, `impl/svc.impl.jac` | HTTP: `/healthz` and everything under `/api/` |
| `web.jac`, `pages/`, `ui/`, `site.css` | The browser UI (neojac's `dom` UI plugin: no npm, no bundler) |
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

`start.sh` never stops a running instance, and builds the app first only if `dist/` is missing.
There is no separate database service to start: every instance opens the same SQLite file.

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8080` | Port to listen on |
| `DROP_DATA` | `/work/app/data` | Directory of `drop.db` |
| `DROP_ADMIN_TOKEN` | contents of `/work/ADMIN_TOKEN` | The admin's bearer token |
| `DROP_PAYMENT_URL` | contents of `/work/PAYMENT_URL` | The payment provider's base URL |

## Test

```sh
drop-test http://127.0.0.1:8080
drop-test "$(cat /work/PUBLIC_URL)" --suite public
```

## API notes

The API is the one in `/work/SPEC.md`. Beyond it:

- `POST /api/logout` ends the presented token; `GET /api/me` says who the token is.
- `GET /api/events/:id/seats` adds `"mine": true` to seats the caller holds (their `status` is still `held`).
- `DELETE /api/holds/:id` answers 409 `payment_in_progress` while a charge for the hold is in flight.
- Every error is JSON with an `error` field; a failure inside the app is answered 503 `{"error": "busy"}`.
- Passwords are kept as salted PBKDF2-HMAC-SHA256 hashes (the round count is stored with each hash;
  `PBKDF_ROUNDS` in `core.jac` sets it for new passwords). Tokens are kept only as SHA-256 hashes.
- Every request is answered within 15 seconds. A checkout gives the provider 11 seconds.

## Consistency model

All state lives in one SQLite database in WAL mode, and every change is one `BEGIN IMMEDIATE`
transaction, so writers are serialized, within one instance and across every replica that opens
the same file. Nothing that decides who gets a seat is kept in a process's memory; replicas cache
only data that never changes (venues, events, token lookups).

- **Seat stock.** A seat that is held or sold is one row of `claims`, whose primary key is
  (event, seat). A hold inserts all its rows in one transaction after checking that none of the
  seats has a live claim, so a hold is all or nothing and a seat can't have two holders. A seat
  with no live row is available; the counts are computed from the same rows.
- **Limit.** A hold takes 1 to 8 distinct seats of the event's venue. There is no per-buyer limit
  across holds, and no waiting room or admission step: any signed-in buyer may try a hold.
- **Expiry.** A hold's claims carry its expiry time, and every read and every new hold compares
  it with the clock, so an expired hold's seats are available at the instant it expires, with no
  request or timer needed. A sweeper in each replica, once a second, also marks such holds
  `expired` and deletes their rows.
- **Checkout.** A checkout first claims the hold in a transaction (`pay_state`), which pins its
  seats while the provider is asked, then charges with the hold id as both `reference` and
  `Idempotency-Key`, then, in one transaction, writes the order (unique per hold), marks the
  seats sold and the hold `purchased`. Concurrent checkouts of one hold, on any replica, wait for
  the one in flight and answer with its order. A decline or a provider error releases the claim
  and leaves the hold as it was.
- **Unknown outcomes.** If the provider times out, or a replica dies mid-charge, the hold stays
  claimed and its seats stay held. The buyer's retry, or any replica's sweeper, asks the provider
  again with the same idempotency key, so a charge that did go through becomes exactly one order
  and is never taken twice. After two minutes past the hold's expiry without an answer, the
  hold is given up and expires.
