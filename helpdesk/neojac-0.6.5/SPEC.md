# Helpdesk: a support desk with an AI assistant

Helpdesk is where customers ask for help and a support team answers. Customers open tickets. For every new
ticket an AI assistant reads the help articles that fit it and drafts an answer, so that an agent of the
support team can send it with one click or write their own. The assistant is a language model that takes a
long time to answer (20 to 60 seconds in production), so many tickets wait on it at once: the app must stay
fast for everyone while those calls are in flight.

Build it as a web app with a server and a browser UI. Make your own choices of architecture, storage and
libraries, within what is said here.

## What the app does

- **Accounts.** Customers sign up with a username, an email address and a password, and log in. Support
  agents are created by the admin. Passwords are stored hashed.
- **Help articles.** Agents write, change and delete help articles (a title, a body and tags).
- **Tickets.** A customer opens a ticket with a subject and a message. The customer and the support team
  then write messages on it. A customer sees only their own tickets; agents see every ticket.
- **Email.** A ticket can also arrive by email: the mail provider posts each incoming email to the app.
- **The assistant's draft.** When a ticket is opened, the app picks the help articles that fit it and asks
  the model for an answer. The answer becomes the ticket's draft, which only agents see. An agent sends the
  draft as a reply, or writes their own. Opening a ticket never waits for the model.
- **Inbox.** Agents work from an inbox of tickets, newest first, which shows new tickets without a reload.

## The model

The harness runs the model for you. It is an OpenAI-style chat completions endpoint:

- `POST <base>/chat/completions`, where `<base>` is the contents of `/work/LLM_URL` (now
  `http://llm:9090/v1`), with `Authorization: Bearer <contents of /work/LLM_KEY>` and a body
  `{"model": "helpdesk-mock", "messages": [{"role": ..., "content": ...}, ...]}`. Any OpenAI-compatible
  client works.
- The answer's `choices[0].message.content` is a JSON string `{"answer": <text>, "confidence": <0 to 1>}`.
  The draft's text is `answer`, exactly as given.
- A call takes from one second to a minute. Many calls may be in flight at once; the model has no limit on
  that. The app must handle at least 100 tickets waiting on the model at the same time without getting
  slower for anyone.
- What the request must contain: the ticket's subject and message exactly as the customer wrote them, and
  the full title and body of each article the app picked for it. Anything else you add is up to you.

**Picking articles.** The articles that fit a ticket are the ones that share the most words with its
subject and message, counting words of three or more letters, compared without case. Take at most three,
and only articles that share at least one word. A ticket with no fitting article is still drafted, with no
articles.

## Running

- Build in `/work/app`. Write `/work/start.sh`: it starts the built app in the background and returns.
  The app listens on `0.0.0.0:8080`. If your app needs services of its own (a database, for example),
  `start.sh` starts them when they are not running.
- After you finish, the harness stops every process in the container and runs `start.sh` again; all
  data must still be there.
- The harness has already started a public tunnel to port 8080; its URL is in `/work/PUBLIC_URL`.
- The admin's bearer token is the contents of `/work/ADMIN_TOKEN`.
- Write `/work/app/README.md` with how to build and run the app.
- Do not change or stop anything under `/opt/helpdesk`, the model, or the tunnel.

## Test interface

The tests drive the app through this HTTP API and the page elements below. Request and response bodies are
JSON. Every error answer is JSON with an `error` field. Status 500 is never an acceptable answer.

**Auth.** Every `/api/` request except signup and login carries `Authorization: Bearer <token>`. A missing
or unknown token gets 401. The admin is whoever presents the admin token; an admin endpoint called by
anyone else gets 403. An agent-only endpoint called by a customer gets 403. (The browser UI may use cookies
or anything else; the API must accept bearer tokens.)

**A user** is `{id, username, role}`, where `role` is `customer` or `agent`.

**An article** is `{id, title, body, tags}`: title 1 to 200 characters, body 1 to 20,000, tags a list of
strings (default `[]`).

**A ticket** is `{id, subject, body, status, customerId, assigneeId, createdAt, updatedAt, messages,
draft}`:

- `subject`: 1 to 200 characters; `body`: 1 to 10,000 characters (the customer's first message).
- `status`: `open` (waiting on the support team), `pending` (waiting on the customer) or `resolved`.
  A new ticket is `open`.
- `assigneeId`: an agent's user id or `null`.
- `createdAt`, `updatedAt`: ISO 8601 times.
- `messages`: `[{id, authorId, role, text, createdAt}]` in the order written, not counting `body`. `role` is
  the author's role.
- `draft`: `{status, text, articleIds, error}`. `status` is `pending` while the model is working, `ready`
  when `text` holds the answer, or `failed` when the call failed (`error` says why). `articleIds` are the
  articles the app sent with the request, best fitting first. A customer never sees the draft: for them
  `draft` is `null`.

| Request | Answer |
|---|---|
| `GET /healthz` | 200 |
| `POST /api/signup {username, email, password}` | 201 `{token, user}` with role `customer`. Username 3 to 32 of `a-z0-9_`, a valid email, password at least 8 characters, else 400. Taken username or email 409. |
| `POST /api/login {username, password}` | 200 `{token, user}`; wrong username or password 401 |
| `GET /api/me` | 200 `{user}` |
| `POST /api/admin/users {users: [{username, token, role, email?, password?}]}` | 201 `{created}`. Admin only. Creates up to 1,000 accounts in one call that authenticate with the given bearer token, and, when `password` is given, can also log in with it. `role` is `customer` or `agent`. Usernames that already exist are skipped. |
| `POST /api/articles {title, body, tags?}` | 201 with the article. Agents only. Bad fields 400. |
| `GET /api/articles` | 200 `{articles}`. Agents only. |
| `GET /api/articles/:id` | 200 with the article; unknown 404. Agents only. |
| `PATCH /api/articles/:id {title?, body?, tags?}` | 200 with the article. Agents only. |
| `DELETE /api/articles/:id` | 204. Agents only. |
| `POST /api/tickets {subject, body}` | 201 with the ticket. Customers only. It answers at once: the draft is `pending` and the model is called afterwards. Bad fields 400. |
| `GET /api/tickets?status=&assignee=&limit=` | 200 `{tickets}`: the tickets without `messages` and `draft`, newest first (by `createdAt`). A customer gets only their own; an agent gets all. `status` filters by status; `assignee` is `me`, `none` or a user id; `limit` 1 to 200, default 50. |
| `GET /api/tickets/:id` | 200 with the ticket. Another customer's ticket is 404 for a customer. |
| `POST /api/tickets/:id/messages {text}` | 201 with the message. The ticket's customer or any agent. Text 1 to 10,000 characters. An agent's message sets the status to `pending`; the customer's sets it to `open`. |
| `POST /api/tickets/:id/send-draft` | 201 with the message: the draft's text, sent as this agent's message (as above). Agents only. A draft that is not `ready` is 409. |
| `PATCH /api/tickets/:id {status?, assigneeId?}` | 200 with the ticket. Agents only. `assigneeId` must be an agent or `null`, else 400. |
| `POST /api/inbound/email {from, subject, text}` | 201 with the ticket. Called by the mail provider with the header `X-Webhook-Token: <admin token>`; without it or with another value, 401. The ticket's customer is the account with that email address; a sender with no account gets one (role `customer`, no password), so that two emails from one sender belong to one customer. The ticket is drafted like any other. |

**Page elements**, each found by its `data-testid` attribute:

- `signup-username`, `signup-email`, `signup-password`, `signup-submit`; `login-username`,
  `login-password`, `login-submit`; `logout`; `current-user` shows the logged-in username.
- A customer's home page `/`: `new-ticket-subject`, `new-ticket-body` and `new-ticket-submit` open a
  ticket; `ticket-list` has one `ticket-item` per ticket of theirs, each a link to its page, with
  `data-ticket-id`.
- An agent's inbox at `/inbox`: one `inbox-item` per ticket, newest first, each a link to its page, with
  `data-ticket-id` and `data-status`. A new ticket shows up within three seconds, without a reload.
- A ticket's page at `/tickets/<id>`: `ticket-subject`; one `message` element per message, in order, each
  showing its text; `reply-input` and `reply-submit` send a message. For an agent also: `draft`, with
  `data-status` and the draft's text once it is ready (it updates without a reload), and `send-draft`.
- Errors appear in `error`.
