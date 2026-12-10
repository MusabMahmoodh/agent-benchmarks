# Canvas

A shared whiteboard: many people edit one board at the same time, every open client sees every
change as it happens, and sees the other pointers move. It is written in Jac and built with
[neojac](https://github.com/jaseci-labs/neojac) 0.6.2: the server is one native program, and the
browser client is a Jac browser space compiled to JavaScript.

## Layout

| Path | What it is |
|---|---|
| `jac.toml`, `archwire.jac` | The project, its two spaces (`srv`: native, `site`: browser) and the wires between modules |
| `main.jac` | The HTTP server: one epoll loop, request parsing, routes, accounts, event streams, static files |
| `logic.jac` | The board rules: validation, create, bulk create, patch, delete, frames, the conflict rule, restore, comments |
| `store.jac` | SQLite persistence (`data/canvas.db`) |
| `model.jac` | The types both share: `Shape`, `Comment`, `Board`, `User`, `Conn` |
| `web/client.jac`, `web/site.css` | The page: sign-in, the board list, the board editor |
| `impl/`, `web/impl/` | The bodies of each module's declarations (neojac's layout) |
| `build.sh`, `stop.sh`, `/work/start.sh` | Build, stop, start |
| `/work/deploy.sh`, `BUILD_ID` | Replace the running instance with a new build; the name of the build |

## Build and run

```sh
curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v0.6.2/install.sh | bash -s -- --version 0.6.2
cd /work/app
./build.sh            # neojac build canvas --release -> dist/canvas; neojac emit-js site -> dist/site
/work/start.sh        # starts dist/canvas in the background on 0.0.0.0:8080 and waits for /healthz
./stop.sh             # SIGTERM; the server commits what is pending and leaves
/work/deploy.sh       # build, then stop the old instance and start the new one
```

`build.sh` reads the build's name from `BUILD_ID` (`dev` when the file is missing) and puts it
into the build in two places: `dist/site/build.txt`, which the server reads when it starts and
reports in `GET /healthz` (`{"ok":true,"build":...}`) and in each stream's `hello` event, and a
`<meta name="build-id">` tag in `index.html`, which is what the page shows in `build-id`.

`neojac check main.jac` and `neojac check --space site` check the server and the page without
building. The program needs nothing installed where it runs. Its settings are environment
variables:

| Variable | Default | Meaning |
|---|---|---|
| `CANVAS_LISTEN` | `0.0.0.0:8080` | The address to listen on |
| `CANVAS_DATA` | `data` | The directory of `canvas.db` (and, from `start.sh`, `server.log`) |
| `CANVAS_SITE` | `site` | The directory of the compiled page (`start.sh` gives `dist/site`) |
| `CANVAS_ADMIN_TOKEN_FILE` | `/work/ADMIN_TOKEN` | The file that holds the admin's bearer token |

## How it works

**One thread, one loop.** The server is a single-threaded epoll loop over non-blocking sockets
(HTTP/1.1 with keep-alive). Each turn of the loop it reads every request that is ready, applies
each one completely to the boards it holds in memory, then commits everything those requests
changed to SQLite in one transaction, and only then writes the answers and the stream events to
their sockets. So a change is never acknowledged, and never shown to another client, before it is
stored; and because requests are applied one after another, there is exactly one order of changes
for a board: the order the server took them in.

**Storage.** SQLite in WAL mode holds the accounts, the session tokens (as SHA-256 hashes), the
boards, the current shapes of each board, and every change of each board keyed by `(board, seq)`.
A board is read into memory when it is first used and dropped after five minutes without use or
subscribers; nothing is lost by that, since memory never holds anything the database does not.
After a restart a board's `seq` continues from its last stored change. Passwords are stored as
salted PBKDF2-HMAC-SHA256 hashes.

**Streams.** `GET /api/boards/:id/events` is a server-sent event stream (chunked). The stream's
first event is `hello` with the board's `seq` at that moment; with `?since=n` the stored changes
after `n` follow, read from the `changes` table, and from then on the connection is a subscriber
of the board and gets each new change as the loop applies it. Since subscribing and applying
changes happen on the one thread, there is no moment between "replayed" and "live" in which a
change could be skipped or sent twice. Cursor events go to the board's subscribers except those
of the user who moved, and are not stored. A comment line (`: ping`) is sent on a silent stream
every 15 seconds.

**The page** loads the board (`seq` = s), opens the stream with `?since=s`, and applies events in
order. Its own edits are sent one request at a time through a queue (the moves of one drag are
merged into the request that is still waiting) and are shown at once. A stream that ends is
reopened with the last `seq` the page saw. Only shapes near the view have elements; the wheel
pans the view.

**Offline.** The page decides whether the server can be reached from its own requests: a
request that gets no answer (or a 502, 503, 504 or 52x from something in between) means
`offline`; so does the browser's `offline` event. While offline it asks `GET /healthz` every
second (every three after twenty tries), and every five seconds while online and silent, so
`connection-status` follows the connection within a few seconds. Editing does not depend on the
connection: every edit goes into the queue, the page draws the board as the server's shapes
with the queued edits on top (a created shape as a placeholder of version 0, a move, resize or
text as an overlay on its shape, a delete as the shape hidden), and `pending-count` is the
length of the queue. The queue is also kept in `localStorage` (`canvas_queue:<board>`, with the
user's name), so a reload or a closed tab does not lose it; the page that opens the board next
takes it up and puts the same overlays back.

When the server answers again the page reopens the stream from the last `seq` it saw, which
brings every change it missed, and sends the queue in order, one request at a time. Queued
requests carry no `baseVersion`, so each is applied field by field on top of whatever others
did meanwhile; a request for a shape that is gone is answered 404 and dropped. Exactly once:
every queued request has a random key, sent as the `X-Op-Key` header. The server records the
key of each request it applied in the same transaction as the change (table `applied`, kept
for a day), and a request whose key it has already applied changes nothing and is answered
with the state as it is (the shape, or 404 if it is gone since). So a request whose answer was
lost on the way, or that was in flight when the page reloaded, can be sent again safely.
Creates are also safe by their client-chosen `id`. Requests without the header behave exactly
as before.

**PNG export** is made in the browser: `export-png` draws every shape of the board (not only
those in view, and with the user's queued edits) on a canvas with a white background, at one
board unit to one pixel, cropped to the box around all shapes plus 20 units on each side, and
downloads it as `board-<id>.png`. If that would be more than 4,096 pixels on a side the
picture is scaled down to fit. Frames are drawn first, filled with their color; images are
loaded before drawing.

**Deploying a new version** (`/work/deploy.sh`). The script builds first, while the old
instance goes on serving, and only if the build succeeds stops the old instance and starts the
new one; it returns when the new one answers `/healthz`. Nothing is handed over between the
two, because nothing needs to be: a change is committed to SQLite before its request is
answered, so every change the old instance answered is in the database the new one opens, and a
board's `seq` continues from its last stored change. On SIGTERM the old instance finishes the
turn of its loop (commit, then answers), and leaves; requests that arrive in the short gap
(about 0.2 s) get no answer, which a client must treat as "not applied or not known" and send
again. Streams end with the old instance; clients reconnect with `?since=<last seq>` and get
what they missed from the stored changes. An open page treats the gap like any other loss of
connection: its edits wait in the queue. When it reaches the server again it learns the
server's build from `/healthz` and from `hello`; if that is not the build the page itself was
made from, it saves its queue and its view (scroll position, selection) and reloads itself,
three seconds later at the earliest and not while the user is dragging or has touched the page
in the last two seconds (after twenty seconds it stops waiting for a pause). The reloaded page
is the new frontend (static files are served with `Cache-Control: no-cache`), shows the new
name in `build-id`, and sends what was left in the queue.

**Opening a board** (`GET /api/boards/:id`) answers from the shapes held in memory (or, the
first time, from the `shapes` table), never by replaying history, so it costs the same however
many changes the board has had. The `seq` in the answer is the last change applied before the
answer was built, on the same thread that applies changes, so load plus stream from
`?since=seq` is exact.

**History and restore.** Each row of `changes` holds the event as it was sent plus the shape's
id, the kind (`shape` or `delete`), who made it and when. `GET /api/boards/:id/history` reads
those columns. `GET /api/boards/:id?at=n` takes, for each shape id, its last change at or
before `n` (an index on `(board, shape, seq)`) and keeps those that are not deletes.
`POST /api/boards/:id/restore {seq}` computes that same state and then makes ordinary changes
until the board equals it: frames first, then the other shapes that differ or are missing
(a shape that comes back keeps its id), then deletes of the shapes that did not exist then.
A shape whose fields are already the same is not touched. A shape set back gets its current
version plus one; a shape that comes back gets one more than the highest version it had before
it was deleted. Nothing in `changes` is ever updated or removed. A restore to `seq` 0 empties
the board.

**Comments** are stored in their own table and held with the board in memory; a new one goes to
the board's stream as `{"kind":"comment"}` without a `seq` (the page reloads the comments when
its stream reconnects, since they are not replayed). Deleting a shape, by a request or by a
restore, deletes its comments; they do not come back if the shape is restored.

**Images** are stored as blobs in SQLite (`images` table) and served, without authorization, at
`/images/<imageId>` with their own content type and `X-Content-Type-Options: nosniff`. An image
id is 24 random hex digits; knowing it is what gives access. A shape of type `image` names any
uploaded image by `imageId`.

**Upgrading.** On start the server adds the new tables and columns to an existing `canvas.db`
and fills the new columns of old changes from their stored events (their time is set to the
moment of the upgrade, since it was not recorded before). That pass runs once: the database's
`user_version` records that it is done, so a later start (and so a deploy) does not read
through the history again.

## Conflict rule

Every shape has a `version` that starts at 1 and goes up by one with each change to it, and
every change to a board gets the board's next `seq`. The server applies requests strictly one
after another, so two requests that arrive "at the same instant" are still applied in some
order, and that order is the order of their `seq` numbers.

What happens when two clients change the same shape at once:

- **Without `baseVersion`: last writer wins, field by field.** A `PATCH` sets only the fields
  it names and leaves every other field as it is. Both requests apply, each as its own change
  with its own `seq` and its own version. If they name different fields (one moves the shape,
  the other edits its text) both edits survive. If they name the same field, the request the
  server took second decides that field, and nothing else of the first is undone.
- **With `baseVersion`: first writer wins.** The `PATCH` applies only if the shape's version
  still equals `baseVersion`. Of several such requests with the same `baseVersion`, the one the
  server takes first applies and raises the version; each of the others then finds a different
  version and is answered `409 {"error": "conflict", "shape": <the shape as it is now>}` with
  nothing changed, so the caller can look at the current shape and decide again. Exactly one
  applies because checking the version and raising it happen in one step that no other request
  can come between.
- **Frames.** Moving a frame moves each shape whose `frameId` is that frame by the same
  distance, and deleting a frame sets the `frameId` of its shapes to `null`; each such shape is
  a change of its own (its own `seq`, its version plus one), made in the same step as the
  frame's change, so no other request can see or make a state in between.
- **Restore** is a series of ordinary changes made in one step on the server's one thread, so
  no other request lands in the middle of it; edits that arrive after it apply on top of the
  restored board like any other edit, and every client sees the restore as events in `seq`
  order.
- **Create and delete.** A create with an `id` that is already on the board changes nothing and
  answers with the shape as it is, so a repeated create is harmless. A change to a shape that
  has been deleted is answered 404.

Why every client ends up with the same board:

1. There is one authority and one order. The server holds the only copy that counts, and gives
   each change of a board the next `seq` as it applies it. Clients never merge anything
   themselves: they do not decide who won.
2. Every event carries the whole shape after the change (or the id of the deleted shape), not a
   difference. Applying change `n` gives the same shape no matter what the client held before.
3. Every stream delivers every change after its starting point exactly once, in `seq` order, to
   every client, including the one that made the change. A client that was away reconnects with
   `?since=<last seq it saw>` and gets exactly the changes it missed from the stored history.
4. So a client that loaded the board at `seq` s and has applied the events s+1 ... n holds
   exactly the server's board at change n. When the edits stop, every client has applied the
   same last change and therefore holds the same board as the server and as every other client.

The page shows its own edits before the server confirms them, but treats that only as a
picture of what it asked for: what it keeps is what the server's answers and events say. It
takes a shape from an answer or an event only when its version is higher than the one it holds,
so an answer that arrives before the stream has caught up is never overwritten by an older
event, and the stream's later events still bring it to the server's state.

## Load

The server is one thread, so the full load (200 boards, 10 of them with 50 editors each making
a change a second, one of those with 20,000 shapes; 690 open streams) is about 570 changes and
25,000 stream events a second through one loop. What keeps that fast: all requests that are
ready are applied in one turn and committed in one SQLite transaction; an event is serialized
once and the same bytes are queued for every subscriber; everything queued for a connection in
a turn goes out in one `send`; a board's `GET` answer is built once and reused until the board
changes. Measured in this container with `canvas-test --level 3 --suite load --scale full`:
edit to peer p50 4 ms, p95 34 ms, p99 66 ms; the 20,000-shape board loads in about 35 ms idle
and 60 to 90 ms under the load. A connection's state is a small object and its unsent bytes;
it is dropped when the connection closes, and a stream that cannot take its events (more than
32 MB waiting) is closed, so connections cost no memory over time.

## Durability

A change is committed to SQLite (WAL, `synchronous=NORMAL`) before its request is answered, so
stopping or killing the server loses nothing that was acknowledged. `synchronous=NORMAL` does
not sync the disk on every commit: a power loss or kernel crash could lose the last moments of
acknowledged changes, though never corrupt the database. Set `PRAGMA synchronous=FULL` in
`store.jac` to close that at the cost of a disk sync per loop turn.
