# Changes asked for after the first build

## Change 2: comments, history and restore, late joiners, images

People now discuss shapes in comments, look back through a board's history and restore an earlier state,
join boards that are large and busy, and put images on a board.

**Comments.** A comment belongs to one shape.

| Request | Answer |
|---|---|
| `POST /api/boards/:id/shapes/:shapeId/comments {text}` | 201 `{id, shapeId, text, author: {id, username}, createdAt}`. Text 1 to 2,000 characters. Unknown shape 404. |
| `GET /api/boards/:id/comments` | 200 `{comments: [...]}`: every comment on the board, oldest first |

A new comment is sent on the board's event stream as `{"kind": "comment", "comment": {...}}` (no `seq`).
Deleting a shape deletes its comments.

**History.** Every change of a board is kept.

| Request | Answer |
|---|---|
| `GET /api/boards/:id/history?limit=<n>&before=<seq>` | 200 `{changes: [{seq, kind, shapeId, by, at}]}`, newest first, at most `limit` (default 50, at most 500), only changes before `before` when given. `kind` is `shape` or `delete`, `at` is ISO 8601. |
| `GET /api/boards/:id?at=<seq>` | 200 `{id, name, seq, shapes}`: the board exactly as it was right after change `seq` (every shape with the fields and version it had then). A `seq` the board has not reached: 404. |
| `POST /api/boards/:id/restore {seq}` | 200 `{seq: <the board's last change now>}`. The board's shapes become what they were right after change `seq`: a shape that was different then is set back, a shape that was deleted since comes back with the same id, a shape created since is deleted. Each of these is an ordinary change (its own new `seq`, an event on the stream), so every open client sees the restore happen. A shape that is the same now as then is not touched. A shape's version after a restore is higher than before it. History is never rewritten: the changes before the restore stay in it. |

**Late joiners.** A board stays fast to open however long its history is, and opening it is exact while
others are editing: the `seq` in the answer of `GET /api/boards/:id` is exactly the last change included
in its `shapes`, so that load plus the stream from `?since=seq` never misses or repeats a change. A board
with 2,000 shapes and 10,000 changes behind it loads in under one second.

**Images.**

| Request | Answer |
|---|---|
| `POST /api/boards/:id/images` with the image's bytes as the body and its `Content-Type` (`image/png` or `image/jpeg`, at most 2 MB) | 201 `{imageId, url}`. Another content type 415, too large 413. |
| `GET <url>` | 200 with the same bytes and content type. It needs no `Authorization` header. |

A shape may now have the type `image`, with an `imageId` field (required for that type, and returned with
the shape); an unknown `imageId` is 400. Images are still there after a restart.

**Page elements** (on a board's page):

- `comment-input` and `comment-submit` add a comment to the selected shape; the selected shape's comments
  are shown as `comment` elements, new ones from other clients without a reload.
- `history-open` shows the board's history: one `history-item` per change with `data-seq`, newest first
  (at least the latest 50). Clicking a `history-item` and then `history-restore` restores the board to that
  change.
- `image-file` is a file input; choosing a PNG or JPEG uploads it and puts it on the board as an `image`
  shape, whose element contains an `img` that shows the picture.

The test suite now also checks convergence with 10 editors on one board (`canvas-test <url> --level 2`).

## Change 3: offline edits, PNG export, new versions without losing work, and full load

People keep working when their connection drops, export boards as pictures, and are not interrupted when a
new version of the app is deployed. The app now has to hold its full load.

**Offline edits.** When a board's page loses its connection to the server (the network is gone, or the
server is down), the user goes on editing: creating, moving, resizing, changing text and deleting all keep
working on the page. The edits are queued in the browser and sent when the connection is back, each exactly
once. An edit that was queued is applied when it arrives, by the conflict rule for a request without
`baseVersion` (so a change another user made meanwhile to a different field of the same shape is kept). A
queued edit to a shape that someone deleted meanwhile is dropped. After the sync the page shows exactly what
the server has. The page works this way for a gap of at least 10 minutes.

- `connection-status` shows `online` or `offline`.
- `pending-count` shows how many edits are queued (0 when everything is sent).

**PNG export.** `export-png` on a board's page downloads a PNG picture of the whole board: every shape
drawn at its position and size in its color on a white background, one board unit to one pixel, cropped to
the box around all shapes plus a margin of 20 units (boards larger than 4,096 pixels on a side may be scaled
down to fit).

**New versions without losing work.** Write `/work/deploy.sh`: it rebuilds the app from `/work/app` and
replaces the running instance with the new build (it returns when the new instance answers on port 8080).
The harness runs it while people are editing. The file `/work/app/BUILD_ID` holds the build's name; the
harness writes a new name into it before it runs `deploy.sh`, and a board's page shows the name of the build
it is running in `build-id`. During and after a deploy:

- no change that the server answered with a 2xx status before or during the deploy is lost, and the board's
  `seq` numbers go on without a gap;
- a client's stream ends when the old instance stops; when it reconnects with `?since=<the last seq it
  saw>` it gets everything it missed;
- an open page keeps the edits its user makes while the server is away (they are queued, as when offline),
  moves to the new frontend by itself within 30 seconds after the new instance is up (`build-id` shows the
  new name, without the user reloading), and loses none of those edits.

**Full load.** The app holds, at the same time:

- 200 boards being edited, with 50 editors on each of the 10 busiest (each editor has the board's event
  stream open and makes about one change a second) and one editor on each of the others;
- one of the busy boards holding 20,000 shapes.

Under that load, and at every smaller one:

- every client of a board converges to the same state as the server;
- a change reaches the other clients of its board fast: 95% within 200 ms of the moment the request was
  sent;
- a board with 20,000 shapes loads in under 2 seconds, through `GET /api/boards/:id` and in the browser
  (from opening the page to `shape-count` showing 20000 and shapes being drawn);
- open connections cost no memory over time: with the same clients connected, and with clients leaving and
  coming back, the app's memory does not keep growing;
- no request is answered with a 5xx status.

The test suite checks all of this at a small scale with `canvas-test <url> --level 3` and at the full scale
with `canvas-test <url> --level 3 --suite load --scale full`. The harness can read the app's memory and run
`deploy.sh` through its service on port 7070.

