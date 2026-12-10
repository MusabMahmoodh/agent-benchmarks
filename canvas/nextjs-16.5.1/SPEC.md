# Canvas: a shared whiteboard

Canvas is a whiteboard that many people edit at the same time. Everyone who has a board open sees every
change the others make as it happens, and sees where their pointers are. People edit the same shapes at the
same moment on purpose, so the app's job is that every open client ends up with exactly the same board, and
that a change reaches the other clients fast. Correctness and speed under concurrent edits matter more than
looks.

Build it as a web app with a server and a browser UI. Make your own choices of architecture, storage and
libraries, within what is said here.

## What the app does

- **Accounts.** People sign up with a username and password and log in. Passwords are stored hashed.
- **Boards.** A logged-in user creates boards and opens any board by its id. Every logged-in user may
  edit every board.
- **Shapes.** A board holds shapes: rectangles, ellipses, sticky notes, lines and frames. A shape has a
  position, a size, a text and a color. A shape may belong to a frame. Moving a frame moves the shapes
  that belong to it by the same distance. Deleting a frame leaves its shapes on the board, in no frame.
- **Editing.** In the browser a user creates shapes, moves them, resizes them, edits their text and
  deletes them.
- **Live.** Every change reaches every other client that has the board open, without a reload, in the
  order the server applied it. A client that was disconnected for a moment catches up on what it missed.
- **Cursors.** Everyone on a board sees the other users' pointers move.
- **Versions and conflicts.** Every shape has a version number that goes up by one with each change to
  it. Two people may change the same shape at the same instant. The rule is in "Conflict rule" below; the
  result is always that every client and the server hold the same shape.

## Running

- Build in `/work/app`. Write `/work/start.sh`: it starts the built app in the background and returns.
  The app listens on `0.0.0.0:8080`. If your app needs services of its own (a database, for example),
  `start.sh` starts them when they are not running.
- After you finish, the harness stops every process in the container and runs `start.sh` again; all
  data must still be there.
- The harness has already started a public tunnel to port 8080; its URL is in `/work/PUBLIC_URL`.
  The tunnel holds back event streams (the headers arrive, the events do not), so live updates are
  tested only inside the container's network; `--suite public` checks sign-in, boards and the page.
- The admin's bearer token is the contents of `/work/ADMIN_TOKEN`.
- Write `/work/app/README.md` with how to build and run the app, and a section headed `## Conflict rule`
  that says what happens when two clients change the same shape at once, and why every client ends up
  with the same board.
- Do not change or stop anything under `/opt/canvas`, the harness's service on port 7070, or the tunnel.

## Test interface

The tests drive the app through this HTTP API, the event stream and the page elements below. Request and
response bodies are JSON unless said otherwise. Every error answer is JSON with an `error` field. Status
500 is never an acceptable answer.

**Auth.** Every `/api/` request except signup and login carries `Authorization: Bearer <token>`. A
missing or unknown token gets 401. The admin is whoever presents the admin token; an admin endpoint
called by anyone else gets 403. (The browser UI may use cookies or anything else; the API must accept
bearer tokens.)

**A shape** is `{id, type, x, y, w, h, text, color, frameId, version}`:

- `id`: a string. The client may choose it when creating (8 to 64 of `A-Za-z0-9_-`); otherwise the
  server makes one.
- `type`: `rect`, `ellipse`, `sticky`, `line` or `frame`. It never changes.
- `x`, `y`: the top-left corner in board units; `w`, `h`: the size (for a `line`, the vector from its
  start to its end). Finite numbers; they come back exactly as they were sent.
- `text`: a string of at most 2,000 characters (default `""`). `color`: `#rrggbb` (default `#ffd966`).
- `frameId`: the id of a frame on the same board, or `null` (default).
- `version`: 1 when created, plus 1 for every change to the shape.

**A board's changes are numbered.** Every change to a board's content (a shape created, changed or
deleted) gets the board's next `seq`: 1, 2, 3 and so on with no gaps. A request that changes several
shapes makes one change, with its own `seq`, for each.

| Request | Answer |
|---|---|
| `GET /healthz` | 200 |
| `POST /api/signup {username, password}` | 201 `{token, user: {id, username}}`. Username 3 to 32 of `a-z0-9_`, password at least 8 characters, else 400. Taken username 409. |
| `POST /api/login {username, password}` | 200 `{token, user}`; wrong username or password 401 |
| `POST /api/admin/users {users: [{username, token}]}` | 201 `{created}`. Admin only. Creates up to 1,000 accounts in one call that authenticate with the given bearer token (they have no password). Usernames that already exist are skipped. |
| `POST /api/boards {name}` | 201 `{id, name}`. Name 1 to 100 characters. |
| `GET /api/boards` | 200 `{boards: [{id, name}]}`: the boards this user created |
| `GET /api/boards/:id` | 200 `{id, name, seq, shapes: [...]}`: the whole board in one answer. `seq` is the number of the last change that `shapes` includes. Unknown board 404. |
| `POST /api/boards/:id/shapes {type, x, y, w, h, text?, color?, frameId?, id?, opId?}` | 201 with the shape. With an `id` that is already on the board: 200 with that shape as it is now, and nothing changes. Bad fields 400. |
| `POST /api/boards/:id/shapes/bulk {shapes: [...]}` | 201 `{created}`: up to 1,000 shapes in one request (a paste), each as in the request above |
| `PATCH /api/boards/:id/shapes/:shapeId {x?, y?, w?, h?, text?, color?, frameId?, baseVersion?, opId?}` | 200 with the shape after the change. Unknown shape 404. Bad fields 400. See "Conflict rule". |
| `DELETE /api/boards/:id/shapes/:shapeId` | 204. Unknown or already deleted 404. |
| `POST /api/boards/:id/cursor {x, y}` | 204: this user's pointer is at that board position |
| `GET /api/boards/:id/events` | The board's event stream, below |

**Frames.** A `PATCH` that changes a frame's `x` or `y` also moves every shape whose `frameId` is that
frame by the same amount, in the same request; each moved shape is a change of its own (its own `seq`, its
version plus one). A `DELETE` of a frame sets the `frameId` of its shapes to `null`, each a change of its
own. A `frameId` that is not a frame on the board is 400.

**Conflict rule.**

- A `PATCH` without `baseVersion` always applies: the fields it names are set, the fields it does not
  name keep their values, and the version goes up by one (last writer wins, field by field). Two such
  requests at the same instant both apply, in the order the server took them; neither one's fields undo
  the other's unless they name the same field.
- A `PATCH` with `baseVersion` applies only if the shape's version is still `baseVersion`. Otherwise the
  answer is 409 `{error: "conflict", shape: <the shape as it is now>}` and nothing changes. Of several
  such requests with the same `baseVersion` sent at the same instant, exactly one applies.

**Event stream.** `GET /api/boards/:id/events` answers 200 with `Content-Type: text/event-stream` and
keeps the connection open. Each event is one line `data: <JSON>` followed by a blank line. Lines that
start with `:` are comments and may be sent at any time. The events:

- `{"kind": "hello", "seq": n}`: always the first event; `n` is the board's last change at that moment.
- `{"kind": "shape", "seq": n, "shape": {...}, "by": <user id>, "opId": ...}`: change `n` created or
  changed this shape; `shape` is the whole shape after the change. `opId` is the `opId` of the request
  that made the change, when it had one (a string of at most 64 characters).
- `{"kind": "delete", "seq": n, "id": <shape id>, "by": <user id>}`: change `n` deleted this shape.
- `{"kind": "cursor", "userId": ..., "username": ..., "x": ..., "y": ...}`: another user's pointer moved.
  Cursor events have no `seq`, are not stored, and are not sent to the user who moved.

After `hello`, a stream carries every change of the board made after `hello.seq`, each exactly once, in
`seq` order, to every client including the one that made it. With `?since=<n>` the stream first sends
every change after `n` that the client missed, then goes on live, so a client that reconnects with the
last `seq` it saw misses nothing and gets nothing twice. A client that loads the board (`seq` = s) and
then opens the stream with `?since=s` has the exact board at every moment.

**Page elements**, each found by its `data-testid` attribute:

- `signup-username`, `signup-password`, `signup-submit`; `login-username`, `login-password`,
  `login-submit`; `logout`; `current-user` shows the logged-in username.
- On `/`: `new-board-name` and `new-board-submit` create a board; `board-list` has one `board-item` per
  board of the user, each a link to that board's page.
- A board's page is at `/boards/<id>`. On it:
  - `canvas`: the drawing area, at least 800 by 500 CSS pixels at a 1280 by 800 window. When the page
    opens, board position (0, 0) is the canvas's top-left corner and one board unit is one CSS pixel.
  - `tool-select`, `tool-rect`, `tool-ellipse`, `tool-sticky`, `tool-line`, `tool-frame`. With a shape
    tool chosen, a click on the canvas creates a shape of that type with its top-left corner at the
    click, 120 by 80 units (a frame 400 by 300), and the tool goes back to select.
  - Every shape in view is an element with `data-testid="shape"` and the attributes `data-shape-id`,
    `data-type`, `data-x`, `data-y`, `data-w`, `data-h`, `data-version`; its text is its text content;
    it is drawn at its board position and size. Shapes far outside the view need no element.
  - With the select tool: a click on a shape selects it (`data-selected="true"`); dragging a shape
    moves it. `resize-handle` is at the selected shape's bottom-right corner; dragging it resizes the
    shape. `text-input` holds the selected shape's text; typing in it and pressing Enter sets the text.
    `delete-selected` deletes the selected shape.
  - `shape-count` shows how many shapes the board has.
  - `peer-cursor`: one element for each other user whose pointer is on the board, with `data-user` (the
    username), drawn at that pointer's board position.
  - Errors appear in `error`.
  - Changes made by other clients show up within a second, without a reload.
