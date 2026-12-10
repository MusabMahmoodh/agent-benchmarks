# Drop: ticket sales for limited events

Drop sells tickets for events where demand is far larger than supply. At on-sale time thousands of
buyers try to buy the same seats at once, so the app's job is to sell every seat exactly once, to the
right person, at the right price, and to give everyone else a clear answer. Correctness under
concurrent writes matters more than looks.

Build it as a web app with a server and a browser UI. Make your own choices of architecture, storage
and libraries, within what is said here.

## What the app does

- **Accounts.** People sign up with a username and password and log in. Passwords are stored hashed.
- **Venues and seat maps.** An admin creates venues. A venue has sections; a section has rows; a row
  has seats numbered from 1.
- **Events.** An admin creates events at a venue, with a ticket price. Every seat of the venue is for
  sale for every event at it.
- **Holds.** A logged-in buyer picks one or more available seats (at most 8) and reserves them. A
  reservation is a *hold*: the seats are kept for that buyer only, for the event's hold time (5 minutes
  unless the event says otherwise). Either all requested seats are held or none.
- **Checkout.** The buyer pays for a hold through the payment provider. A successful payment turns the
  hold into an order and the seats are sold. A declined payment sells nothing and leaves the hold as it
  was, so the buyer can try again until it expires.
- **Expiry.** A hold that is not paid for in time expires and its seats become available again
  on their own, within 10 seconds after the hold's expiry time, even if no request touches them. Paying
  for an expired hold fails.
- **Exactly once.** A seat is never held by two buyers at the same time and never sold twice. Paying
  twice for the same hold (a double click, a retry) creates one order and one charge.

## Running

- Build in `/work/app`. Write `/work/start.sh`: it starts one instance of the built app in the
  background and returns. It listens on `0.0.0.0` at the port in the `PORT` environment variable, or
  8080 when `PORT` is not set. It must not stop instances that are already running. If your app needs
  services of its own (a database, for example), `start.sh` starts them when they are not running.
- After you finish, the harness stops every process in the container and runs `start.sh` again; all
  data must still be there.
- The harness has already started a public tunnel to port 8080; its URL is in `/work/PUBLIC_URL`.
- The admin's bearer token is the contents of `/work/ADMIN_TOKEN`.
- The payment provider's base URL is in `/work/PAYMENT_URL`. Its API is below.
- Write `/work/app/README.md` with how to build and run the app.
- Do not change or stop anything under `/opt/drop`, the payment provider, or the tunnel.

## Payment provider

A test payment service run by the harness (not by you).

`POST {PAYMENT_URL}/charges` with JSON `{"amountCents": <int>, "reference": "<string>"}` and an optional
`Idempotency-Key` header. Answers:

- `201 {"id": "ch_...", "status": "succeeded", "amountCents": ..., "reference": ...}`: money taken.
- `402 {"status": "declined"}`: the card was declined; no money taken.
- `503 {"error": "unavailable"}`: provider error; no money taken.
- A second request with the same `Idempotency-Key` as an earlier succeeded charge returns that charge
  again (status 201) and takes no more money.

It may be slow: answers can take several seconds. Paths starting with `/__` are for the harness only.

## Test interface

The tests drive the app through this HTTP API and the page elements below. All request and response
bodies are JSON. Every error answer is JSON with an `error` field. Status 500 is never an acceptable
answer: when the app cannot serve a request it answers 503 `{"error": "busy"}`.

**Auth.** Every `/api/` request except signup and login carries `Authorization: Bearer <token>`. A
missing or unknown token gets 401. The admin is whoever presents the admin token; an admin endpoint
called by anyone else gets 403. (The browser UI may use cookies; the API must accept bearer tokens.)

| Request | Answer |
|---|---|
| `GET /healthz` | 200 |
| `POST /api/signup {username, password}` | 201 `{token, user: {id, username}}`. Username 3 to 32 of `a-z0-9_`, password at least 8 characters, else 400. Taken username 409. |
| `POST /api/login {username, password}` | 200 `{token, user}`; wrong username or password 401 |
| `POST /api/admin/buyers {buyers: [{username, token}]}` | 201 `{created}`. Admin only. Creates up to 10,000 accounts in one call that authenticate with the given bearer token (they have no password). Usernames that already exist are skipped. |
| `POST /api/admin/venues {name, sections: [{name, rows, seatsPerRow}]}` | 201 `{id, seatCount}`. Admin only. Section names are `A-Za-z0-9`. Up to 100,000 seats. |
| `POST /api/admin/events {venueId, name, startsAt, priceCents, holdSeconds}` | 201 `{id}`. Admin only. `holdSeconds` is optional (default 300). |
| `GET /api/events` | 200 `{events: [{id, name, startsAt, priceCents}]}` |
| `GET /api/events/:id` | 200 `{id, name, venueId, startsAt, priceCents, holdSeconds, counts: {available, held, sold}}`; unknown 404 |
| `GET /api/events/:id/seats` | 200 `{seats: [{id, status}]}`, `status` is `available`, `held` or `sold`. A seat's id is `<section>-<row>-<number>`, for example `A-3-12`. |
| `POST /api/events/:id/holds {seats: [seatId, ...]}` | 201 `{holdId, seats, amountCents, expiresAt}` (`expiresAt` is ISO 8601). Any seat not available: 409 `{error: "unavailable"}`. Unknown seat or more than 8: 400. |
| `GET /api/holds/:id` | 200 `{holdId, status, seats, expiresAt}`, `status` is `active`, `expired`, `released` or `purchased`. Another buyer's hold: 404. |
| `DELETE /api/holds/:id` | 204: the seats become available at once. |
| `POST /api/holds/:id/checkout` | 201 `{orderId, seats, amountCents}` after a succeeded charge of `amountCents` (price times seats) with `reference` set to the hold id. Declined 402 `{error: "payment_declined"}`. Provider unavailable or too slow (give it at least 10 s) 503 `{error: "payment_unavailable"}`. Expired or released hold 410 `{error: "hold_expired"}`. Already purchased: 201 with the same order, and no second charge. |
| `GET /api/me/orders` | 200 `{orders: [{orderId, eventId, seats, amountCents, createdAt}]}` |

**Page elements**, each found by its `data-testid` attribute:

- `signup-username`, `signup-password`, `signup-submit`; `login-username`, `login-password`,
  `login-submit`; `logout`; `current-user` shows the logged-in username.
- `event-list` with one `event-item` per event, each a link to that event's page.
- On an event page: `seat-map`, with one `seat` per seat, carrying `data-seat-id` (the seat id) and
  `data-status` (`available`, `held`, `sold`, or `mine` for seats held by the current user). Clicking an
  available seat selects it. `reserve` holds the selected seats. Then `hold-timer` shows the time left,
  `checkout` pays, and `order-confirmation` shows the order id afterwards. Errors appear in `error`.
