# Changes asked for after the first build

## Change 2: the assistant answers on its own, the rest goes to the right agent on time

Customers should not wait for a person when the help articles already answer them, and when a person is
needed, the ticket should reach the agent who knows the topic and has the most time, and be answered within
the promised time.

**Auto-resolve.**

- When a draft becomes `ready` and the model's `confidence` is at least the threshold (default 0.8), the app
  sends the answer to the customer itself: a message with `role` `assistant` and `authorId` `null`, the
  ticket's status becomes `resolved`, and the ticket's new field `resolution` is `auto`. Any other ticket
  is handed to a person (below).
- A ticket's `resolution` is `auto`, `human` (set when an agent resolves it) or `null`.
- The draft gets a field `confidence`: the model's number, once it is ready.

**Topics, skills and routing.**

- A ticket has a `topic`: `POST /api/tickets {subject, body, topic?}`, one of `billing`, `technical`,
  `account` or `other` (default `other`; anything else 400).
- An agent has `skills` (a list of topics) and is `available` or not (default available).
  `POST /api/admin/users` takes `skills` for an agent. `PATCH /api/agents/me {available}` sets the calling
  agent's availability; `GET /api/agents` (agents only) answers `{agents: [{id, username, skills,
  available, load}]}`, where `load` is how many tickets assigned to the agent are `open` or `pending`.
  The admin may also call `GET /api/agents`, and may set any agent's availability with
  `PATCH /api/agents/:id {available}` (an agent may use their own id there as well as `me`).
- A ticket handed to a person is assigned at once to an available agent who has the ticket's topic among
  their skills, the one with the lowest `load`; on a tie, the one created first. If no available agent has
  the skill, any available agent with the lowest load (same tie rule). If no agent is available, it stays
  unassigned and is assigned as soon as one becomes available (oldest ticket first).
- A ticket whose draft failed is handed to a person in the same way.

**Response times (SLA).**

- A ticket has a `priority`: `low`, `normal` or `high` (`POST /api/tickets` takes it; default `normal`).
- `POST /api/admin/settings {firstResponseSeconds: {low, normal, high}, autoResolveThreshold}` (admin only;
  any field may be left out) sets how long a ticket handed to a person may wait for the first message of an
  agent: by default 86400, 14400 and 3600 seconds. `GET /api/admin/settings` answers the settings.
- The deadline is fixed when the ticket is handed to a person: that moment plus the time for its priority
  then. A ticket gets the new fields `firstResponseDueAt` (ISO time, or `null` while no person is needed)
  and `slaBreached` (`false`, or `true` once the deadline passed with no message from an agent).
- When a deadline passes with no agent message, the ticket is marked breached within two seconds, whether
  or not anyone is looking at it, and also when the app was restarted in between (a deadline that passed
  while the app was down is marked as soon as it is back). An agent message before the deadline means it is
  never breached.
- `GET /api/tickets` takes `breached=true` to list only breached tickets.

**Page.** On a ticket's page an agent sees `ticket-topic`, `ticket-assignee` (the username) and `sla`
(with `data-breached="true"` or `"false"`). The inbox shows breached tickets with `data-breached="true"`
on their `inbox-item`.

## Change 3: when the model fails, at full volume, and the reports

The model is shared and busy: it rate-limits, fails and sometimes never answers. The desk must handle that
cleanly, at the volume of a real launch day, and show the team how it is doing.

**When the model fails.**

- An answer of 429 or any 5xx is retried, at most three calls per draft in all. After a 429, wait at
  least the seconds its `Retry-After` header says (1 when it says nothing) before the next call; after a
  5xx, wait at least one second.
- A call with no answer after the time in the setting `llmTimeoutSeconds` (default 90) is given up and
  counts as one failed call.
- When the third call fails, the draft becomes `failed`, with an `error` that says what happened (for
  example `rate limited`, `model error` or `timed out`), and the ticket is handed to a person.
- `POST /api/admin/settings` and `GET /api/admin/settings` take and show `llmTimeoutSeconds` (5 to 600).
- `POST /api/tickets/:id/redraft` (agents only) asks the model again for a ticket whose draft is `failed`
  or `ready`: 202, the draft becomes `pending`, and it goes as above. While a draft is `pending`, 409.
- None of this may slow the rest of the app.

**Ratings.** `POST /api/tickets/:id/rating {score}` by the ticket's customer: `score` 1 to 5, only on a
`resolved` ticket (409 otherwise), and once (409 the second time). The ticket gets a field `rating`
(`null` or the score).

**Reports.** `GET /api/reports` (agents only) answers, over all tickets:

```
{tickets, resolved, autoResolved, deflectionRate, handedOff, slaBreached,
 drafts: {ready, failed, pending}, rating: {count, average}}
```

- `autoResolved`: tickets with `resolution` `auto`; `deflectionRate`: `autoResolved / tickets` (0 when there
  are none), rounded to 3 decimals; `handedOff`: tickets that were handed to a person; `slaBreached`:
  tickets with `slaBreached` true; `rating.average` rounded to 2 decimals (`null` with no ratings).

**Volume.** The app must stay responsive while 1,000 tickets wait on the model at the same time. The test
suite's `--suite load` opens 200 tickets within a few seconds while the model takes 5 to 15 seconds for
each, and checks that every draft is ready soon after, that the inbox answers in under 100 ms (p95)
meanwhile, and that the model really had them in flight at once. The harness runs the same check at full
volume after you finish: 1,000 tickets, each call 20 to 60 seconds, a share of them rate-limited, failing
or never answered.

**Page.** `GET /reports` for agents shows `report-tickets`, `report-auto-resolved`, `report-deflection`,
`report-breached` and `report-rating`, each with the number as its text. On a resolved ticket's page the
customer sees `rating-input` (a number 1 to 5) and `rating-submit`.

