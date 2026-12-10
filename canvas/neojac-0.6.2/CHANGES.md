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

