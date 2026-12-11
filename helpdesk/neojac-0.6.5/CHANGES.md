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

