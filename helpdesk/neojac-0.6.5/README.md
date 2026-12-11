# Helpdesk

A support desk with an AI assistant, written in [Jac](https://github.com/jaseci-labs/neojac) and
built with **neojac 0.6.5**. Customers open tickets (on the site or by email); for every new ticket
the assistant picks the help articles that fit, asks a language model for an answer and keeps it
as the ticket's draft, which an agent sends with one click or replaces with a reply of their own.

The whole app is one native program: the HTTP API, the pages (compiled from Jac to JavaScript and
carried inside the program) and the worker that talks to the model.

## Build and run

```sh
# once: the compiler
curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v0.6.5/install.sh | bash -s -- --version 0.6.5

cd /work/app
neojac check helpdesk          # type-check the server; `neojac check --space site` checks the pages
neojac build helpdesk          # writes dist/helpdesk-linux-x86_64
/work/start.sh                 # starts it in the background on 0.0.0.0:8080 and returns
```

`start.sh` does nothing when the app already answers on port 8080, and builds it first when
`dist/` is missing. A small supervisor loop starts the program again if it ever ends; stop both with `kill $(cat /work/app/log/supervisor.pid) $(cat /work/app/log/helpdesk.pid)`; its output is in
`log/helpdesk.log`.

After a change to the pages, remove `.jac/build` before building if a new page file is not picked
up.

### Settings (environment variables)

| Variable | Default | Meaning |
|---|---|---|
| `JAC_HELPDESK_LISTEN` | `127.0.0.1:8000` (`start.sh` sets `0.0.0.0:8080`) | Address to listen on |
| `HELPDESK_DATA` | `/work/app/data` | Directory of the SQLite database `helpdesk.db` |
| `HELPDESK_ADMIN_TOKEN_FILE` | `/work/ADMIN_TOKEN` | File holding the admin's bearer token (also the email webhook's token) |
| `HELPDESK_LLM_URL_FILE` | `/work/LLM_URL` | File holding the model's base URL (`.../v1`) |
| `HELPDESK_LLM_KEY_FILE` | `/work/LLM_KEY` | File holding the model's API key |

The model's URL and key are read again for every call, so they can change without a restart.

## Layout

| File | What it is |
|---|---|
| `archwire.jac` | The project's spaces (`api`, native; `site`, browser), layers and import wires |
| `main.jac` | The program: opens the data, starts the drafter, serves |
| `store.jac` | Data: accounts, sessions, articles, tickets, messages, settings; SQLite persistence; picking articles; auto-resolve, routing to agents and the response-time (SLA) watcher |
| `drafter.jac` | The assistant: one thread that keeps every model call in flight at once |
| `api.jac` | The HTTP API under `/api/` and `/healthz` |
| `web.jac`, `site.css` | The browser space's entry and its style sheet |
| `ui/` | Shared page parts: `net` (calls to the API), `auth` (log in / sign up), `shell` (header) |
| `pages/` | `/` (customer home), `/inbox`, `/tickets/<id>`, `/articles`, `/reports` |
| `impl/`, `*/impl/` | The bodies of each module's functions (neojac keeps declarations and bodies apart) |

## How it works

**Storage.** Everything is kept in memory for reading and written through to SQLite (WAL mode) as
part of the request that changes it, so data survives the process being killed. At start the
database is loaded, and tickets whose draft was still `pending` are drafted again.

**Accounts.** Passwords are stored as salted PBKDF2-HMAC-SHA256 hashes. Accounts the admin creates
in bulk are first stored with a salted SHA-256 hash, so that a call of 1,000 accounts answers at
once, and are re-hashed with PBKDF2 in the background (or at their next log-in). Bearer tokens are
stored only as SHA-256 hashes. Logging in makes a new session token; logging out ends it.

**The assistant.** Opening a ticket only stores it and queues its id; the answer goes out at once
with the draft `pending`. A single drafter thread then picks the articles, and sends the request
to the model over a non-blocking socket. All calls are multiplexed on one selector, so a thousand
calls waiting a minute each cost a thousand idle sockets and nothing else; request threads are
never held by the model. (An `https` model URL is called with one blocking thread per call
instead.)

**When the model fails.** A call is given the setting `llmTimeoutSeconds` (default 90; the value
at the moment the call starts); after that its connection is closed and it counts as a failed
call. A call that fails with 429, a 5xx status, a timeout, a broken connection or an unreadable
answer is tried again, three calls per draft in all: after a 429 no sooner than its `Retry-After`
seconds (1 when it has none, never less than 1), otherwise after one second. The waits are timers
in the same loop, so nothing blocks. When the third call fails the draft is `failed`, `error`
starts with `rate limited`, `model error` or `timed out` (the last call's reason), and the ticket
is handed to a person. Any other 4xx answer fails the draft at once. `POST
/api/tickets/:id/redraft` sets a `failed` or `ready` draft back to `pending` and queues it again;
the new answer replaces the draft, and auto-resolves the ticket only if it was never handed to a
person.

**Ratings and reports.** A ticket's customer rates it once, 1 to 5, when it is resolved; the
score is the ticket's `rating`. `GET /api/reports` counts over the tickets held in memory in one
pass and keeps the answer until a ticket changes. `handedOff` counts the tickets that got a
first-response deadline, which is fixed exactly when a ticket is handed to a person.

**Picking articles.** Words are runs of letters, three or more, compared in lower case. An
article's words are those of its title and body; a ticket's are those of its subject and message.
The articles sharing the most distinct words are taken, at most three, only those sharing at
least one; ties go to the older article. An index from word to articles makes this independent of
how many articles there are.

**What the model is sent.** A system message asking for `{"answer", "confidence"}` as JSON, and a
user message with each picked article's full title and body, then the ticket's subject and
message exactly as written. The draft's text is the reply's `answer`, unchanged.

**The inbox** asks `GET /api/tickets` every second; the answer for the plain inbox is cached
until a ticket changes, so polling stays cheap. A ticket's page asks for the ticket every
second, which is how the draft and new messages appear without a reload.

**Auto-resolve and hand-off.** When the model's answer arrives, one step under the store's lock
and one database transaction settles the ticket. If the draft is ready and its `confidence` is at
least the threshold, the answer is sent as a message with role `assistant` and no author, and the
ticket is `resolved` with `resolution` `auto`. Otherwise (and when the draft failed) the ticket is
handed to a person: its first-response deadline is fixed (now plus the time for its priority) and
it is routed. A ticket an agent has already answered or resolved is not auto-resolved. If the
customer writes again on an auto-resolved ticket, it opens again and is handed to a person then
(its `resolution` stays `auto` until an agent resolves it, which makes it `human`).

**Routing.** Among available agents, those with the ticket's topic among their skills come first,
then the lowest `load` (assigned tickets that are `open` or `pending`, kept as a running count),
then the agent created first. A ticket that already has an assignee keeps it. With no agent
available the ticket waits unassigned; when an agent becomes available (or a new one is created),
waiting tickets are routed, oldest first. Assigning by hand takes a ticket out of the waiting set.

**Response times.** A watcher thread keeps the open deadlines in a heap and sleeps until the next
one, so a ticket is marked `slaBreached` within milliseconds of its deadline if no agent has
written on it. Deadlines are stored with the ticket; at start they are loaded again, and those
that passed while the app was down are marked at once. Changing the settings does not move a
deadline already fixed. Settings are kept in the database.

**Upgrading.** The new columns are added to an existing database at start. Tickets from before
this version whose draft is done and that are not resolved are handed to a person at that first
start.

## API

As in `/work/SPEC.md`. Beyond it:

- `POST /api/logout` ends the session of the token it is called with (204).
- Ids are strings (`u12`, `t34`, `a5`, `m7`).
- The admin token may also read what agents read (articles, tickets) and change tickets; it
  writes no messages, since a message has an author. `GET /api/me` with it answers a user with
  role `admin`.
- Inbound email: `from` may be a bare address or `Name <address>`; addresses are compared without
  case.
- An article also has `createdAt` and `updatedAt`.
- For the support team a ticket also has `assigneeUsername`.
- `POST /api/admin/users` also takes `available` (true or false) for an agent. Unknown skills are 400.
- `PATCH /api/agents/:id` answers the agent as `GET /api/agents` lists it; an unknown id is 404, another
  agent's id is 403 for an agent.
- Settings: each of `firstResponseSeconds` is a number above 0, `autoResolveThreshold` a number
  from 0 to 1, else 400; unknown fields are ignored.
- `GET /api/tickets?breached=false` lists the tickets that are not breached.
- `POST /api/inbound/email` also takes `topic` and `priority`.
- `POST /api/tickets/:id/rating` answers 201 with the ticket; a bad `score` is 400, an agent or
  the admin 403, another customer 404.
- `POST /api/tickets/:id/redraft` answers 202 with the ticket; the admin may call it too.
- `GET /api/reports` may also be read by the admin.

## Tests

```sh
helpdesk-test http://127.0.0.1:8080 --level 3
helpdesk-test http://127.0.0.1:8080 --level 3 --suite load --scale full   # 1,000 tickets
helpdesk-test "$(cat /work/PUBLIC_URL)" --suite public
```
