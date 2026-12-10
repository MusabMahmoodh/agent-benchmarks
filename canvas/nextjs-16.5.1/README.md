# Canvas: a shared whiteboard

A whiteboard many people edit at once. Next.js (TypeScript) serves the pages; a small custom Node server
in front of it (`server/`) answers the JSON API and the event streams and holds the boards.

## Build and run

```
cd /work/app
npm install
/work/deploy.sh      # builds a release and replaces the running instance with it (or starts the first one)
/work/start.sh       # starts the newest release in the background on 0.0.0.0:8080, when nothing is running
```

A build never happens in place. `scripts/build-release.sh` copies the sources to `releases/<time>/`, runs
`next build` and `tsc` there (the release uses `/work/app/node_modules`) and prints the directory;
`releases/current` is a link to the release that runs. `start.sh` returns once `GET /healthz` answers (and
builds a release first if there is none). Environment: `PORT` (8080), `CANVAS_DATA` (the data directory,
`/work/app/data`), `CANVAS_APP_DIR` (the release directory), `ADMIN_TOKEN_FILE` (`/work/ADMIN_TOKEN`). The app
needs no other service.

## Layout

- `server/index.ts`: HTTP server, routing, validation, the shape operations, start and stop (the handoff
  between two instances). Everything that is not `/api/*` or `/healthz` goes to Next.js.
- `server/store.ts`: users, tokens, boards, the per-board change log, snapshots, event streams.
- `app/`, `components/`, `lib/`: the browser UI. `lib/boardStore.ts` is the browser's copy of a board:
  load, event stream, and the queue of the user's own edits. `lib/exportPng.ts` draws the PNG export.

## Storage

- `data/meta.log`: one JSON line per account, token (stored as a SHA-256 hash) and board. Passwords are
  hashed with scrypt and a per-user salt.
- `data/boards/<id>.log`: one JSON line per change of the board, which is exactly the event sent on the
  stream (`seq`, the whole shape after the change or the deleted id, who, `opId`, time).
  `data/boards/<id>.snap` is a snapshot (shapes, `seq`, byte offset in the log) written every 5,000
  changes, so that a board with a long history loads from the snapshot plus the lines after it.
- A change is appended to the log with a synchronous write before the request is answered and before the
  event is sent, so a change that was acknowledged or seen by anyone is on disk when the process is
  killed and restarted. Boards are read into memory when first used and dropped again when nobody has
  had them open for five minutes.

## Comments, history, restore, images (change 2)

- **Comments** are lines in the board's log too (`{"kind":"comment",...}`, no `seq`), kept in memory per
  board and in the snapshot. They go out on the event stream as `comment` events; deleting a shape (also
  by a restore) drops its comments.
- **History** is the board's log. A sparse index (`seq` -> byte offset, every 256 changes, kept in the
  snapshot) finds any range of it, so `GET /api/boards/:id/history` reads only the lines it answers with.
- **An old state** (`GET /api/boards/:id?at=<seq>`): each snapshot that is replaced stays on disk as a
  checkpoint (`data/boards/<id>.ck<seq>`); the state at `seq` is the nearest checkpoint before it plus
  the log lines up to `seq`, at most about 5,000 lines however long the history is.
- **Restore** (`POST /api/boards/:id/restore {seq}`) compares the state at `seq` with the board now, field
  by field without the version, and makes one ordinary change per shape that differs: frames first, then
  the other shapes (set back with version + 1, or created again with the same id and a version above
  any the shape ever had), then the shapes made since are deleted. All of it happens in one synchronous
  step, so no other edit lands in the middle, and it is appended to the history like any other change.
- **Late joiners**: `GET /api/boards/:id` is answered from memory in one synchronous step, so its `seq`
  is exactly the last change in `shapes`; a cold board loads from its snapshot plus the log after it.
- **Images** are stored as `data/images/<imageId>` with a line in `data/meta.log` (id, content type) and
  served at `/api/boards/<id>/images/<imageId>` without a token, so an `<img>` can show them.

## Live updates

`GET /api/boards/:id/events` is a server-sent event stream. `hello` carries the board's `seq`; with
`?since=n` the changes after `n` are sent first (from an in-memory tail of the last changes, or from the
log file for older ones, while changes made in the meantime wait in order), then the stream goes on
live. A stream whose client stops reading is cut when 16 MB are waiting; the client reconnects with
`?since`. The browser applies events strictly in `seq` order, reloads the board if it ever sees a hole,
and reconnects with the last `seq` it saw. If a proxy holds the stream back (no `hello` within 3 s) the
page falls back to loading the board every 1.5 s.

In the browser the user's own edits are drawn at once and put in a queue that is sent one request at a
time, in order; a request without an answer is sent again (creates carry a client-chosen id, so a repeat
creates nothing twice). A move or resize is sent when the drag ends.

## Offline edits, PNG export, deploys, load (change 3)

- **Offline edits.** The page never waits for the server to show an edit: every create, move, resize, text
  change and delete goes into the store's queue and is drawn on top of the server's shapes. The queue is sent
  one request at a time, in order; while there is no answer (no network, no server) the head of the queue is
  tried again every second and at once when the stream is back. `connection-status` is `online` while the
  event stream is open and `offline` otherwise (the browser's own `offline` event cuts the stream at once);
  `pending-count` is the length of the queue. Queued changes are sent as `PATCH` without `baseVersion`, so
  they apply field by field and a peer's change to another field stays; a queued edit to a shape that was
  deleted meanwhile gets 404 and is dropped. When the stream reconnects with `?since=<last seq>` the page
  gets what it missed, and once the queue is empty it shows the server's shapes alone.
- **Exactly once.** Every queued edit has an `opId` and is sent with the header `X-Op-Once`. The server
  remembers the `opId`s of each board's last few thousand changes (they are in the log and the snapshot, so
  also across a restart); a request with that header whose `opId` was already applied is answered with the
  shape as it is and changes nothing. Creates carry a client-made id as well. Without the header an `opId`
  is only passed on in the events, as before.
- **PNG export** (`export-png`) is drawn in the browser on a canvas from the page's shapes: white
  background, frames first, every shape at its position and size in its color, one unit to one pixel,
  cropped to the box around all shapes plus 20 units, scaled down when a side would pass 4,096 pixels.
- **Deploys.** `/work/deploy.sh` builds a new release next to the running one (the old instance serves
  meanwhile), then starts the new instance. That one prepares Next.js, sends the old instance `SIGTERM` and
  waits until the process is gone; only then does it read the data and open the port. The old instance, on
  `SIGTERM`, stops accepting connections, answers the requests it already has, ends every event stream and
  exits. So only one process ever writes the data, every change that was answered is in the log the new
  instance reads (`seq` goes on from there), and the gap without a server is well under a second. Clients
  whose stream ended reconnect with `?since`. If the build fails, or the new instance does not come up,
  the old release keeps (or is started again and) serving.
- **The page and a new build.** `BUILD_ID` is compiled into the frontend (`build-id`) and `GET /healthz`
  answers `{ok, build, pid}`. The page asks whenever its stream (re)connects and every 5 seconds; when the
  server runs another build, the page reloads itself onto it: after the user has been idle for 3 seconds,
  at the latest 20 seconds after it noticed. The queue of unsent edits is kept in `sessionStorage`, so the
  reloaded page goes on sending it; an edit that was in flight is sent again with the same `opId`.
- **Load.** One process holds the boards; a change is one synchronous step (apply, append to the log, write
  the event to each stream of the board). Per open stream the server keeps only the response object; the
  per-board memory (the last 2,048 changes as strings, the recent `opId`s) is bounded, and boards nobody
  has open are dropped from memory after five minutes. A large board is snapshotted less often (every
  max(5,000, number of shapes) changes), because a snapshot costs time in proportion to the board.

## Conflict rule

All changes to a board are applied by one server process, one after the other: the part of a request
that checks and changes shapes runs synchronously, so two requests are never interleaved, and "at the
same instant" always becomes "one, then the other". Each change gets the board's next `seq` and raises
the shape's `version` by one in that same step.

- A `PATCH` **without `baseVersion`** always applies. It sets only the fields it names and leaves the
  others as they are (last writer wins, field by field). If two clients change different fields of one
  shape at once, both changes are kept; if they change the same field, the request the server took
  second wins that field. Both raise the version, so the shape ends two versions higher.
- A `PATCH` **with `baseVersion`** applies only if the shape's version still equals `baseVersion` at the
  moment the server takes the request. Otherwise the answer is `409 {"error": "conflict", "shape": ...}`
  with the shape as it is now, and nothing changes. Of several such requests with the same `baseVersion`,
  the first one taken applies and raises the version, so all the others see a different version and get
  409: exactly one wins.
- Moving a frame moves its shapes in the same step (one change each, right after the frame's own);
  deleting a frame first takes its shapes out of the frame (one change each), then deletes it. Nothing
  else can come between these changes.
- A change to a shape that was deleted is answered 404; a create with an id that is already on the
  board changes nothing and answers 200 with the shape as it is.

Why every client ends up with the same board: the server never sends a client "what to do", it sends the
result. Every event carries the whole shape after the change (or the id that was deleted) and the
change's `seq`. The server's order of changes is the only order there is; every stream delivers every
change exactly once in that order, to the client that made it too, and a client that reconnects asks for
everything after the last `seq` it has. A client therefore just replaces its copy of the shape with the
one in the event. Clients do not merge anything themselves, so they cannot merge differently: whoever
has applied the events up to `seq` n holds exactly the board the server had after change n. The browser
shows its own unanswered edits on top of that copy only until the server has answered them; after that
it shows the server's shapes alone.
