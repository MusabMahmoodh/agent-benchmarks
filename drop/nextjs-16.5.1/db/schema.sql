-- Idempotent schema. Applied by start.sh under an advisory lock.
SELECT pg_advisory_lock(727001);

CREATE TABLE IF NOT EXISTS users (
  id         bigserial PRIMARY KEY,
  username   text NOT NULL UNIQUE,
  pw_hash    text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Bearer tokens are stored as SHA-256 digests (hex), never in clear.
CREATE TABLE IF NOT EXISTS tokens (
  token_hash text PRIMARY KEY,
  user_id    bigint NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS venues (
  id         serial PRIMARY KEY,
  name       text NOT NULL,
  sections   jsonb NOT NULL,          -- [{name, rows, seatsPerRow}]
  seat_count integer NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS events (
  id           serial PRIMARY KEY,
  venue_id     integer NOT NULL REFERENCES venues(id),
  name         text NOT NULL,
  starts_at    timestamptz NOT NULL,
  price_cents  integer NOT NULL CHECK (price_cents >= 0),
  hold_seconds integer NOT NULL CHECK (hold_seconds > 0),
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS holds (
  id               text PRIMARY KEY,
  user_id          bigint NOT NULL REFERENCES users(id),
  event_id         integer NOT NULL REFERENCES events(id),
  seats            integer[] NOT NULL,   -- seat numbers inside the venue
  amount_cents     integer NOT NULL,
  status           text NOT NULL DEFAULT 'active' CHECK (status IN ('active','expired','released','purchased')),
  expires_at       timestamptz NOT NULL,
  -- non-null: a payment attempt is in flight (or its outcome is unknown); the hold cannot expire or be released
  pay_lease_until  timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS holds_active_expiry ON holds (expires_at) WHERE status = 'active';
CREATE INDEX IF NOT EXISTS holds_active_lease ON holds (pay_lease_until) WHERE status = 'active' AND pay_lease_until IS NOT NULL;
CREATE INDEX IF NOT EXISTS holds_user_active ON holds (user_id) WHERE status = 'active';

-- One row per seat that is NOT available. The primary key is what makes a seat impossible to hold or sell twice.
CREATE TABLE IF NOT EXISTS seat_claims (
  event_id integer NOT NULL,
  seat_no  integer NOT NULL,
  hold_id  text NOT NULL REFERENCES holds(id) DEFERRABLE INITIALLY DEFERRED,
  user_id  bigint NOT NULL,
  sold     boolean NOT NULL DEFAULT false,
  PRIMARY KEY (event_id, seat_no)
);
CREATE INDEX IF NOT EXISTS seat_claims_hold ON seat_claims (hold_id);

CREATE TABLE IF NOT EXISTS orders (
  id           text PRIMARY KEY,
  hold_id      text NOT NULL UNIQUE REFERENCES holds(id),
  user_id      bigint NOT NULL REFERENCES users(id),
  event_id     integer NOT NULL REFERENCES events(id),
  seats        integer[] NOT NULL,
  amount_cents integer NOT NULL,
  charge_id    text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS orders_user ON orders (user_id, created_at);

-- ---------------------------------------------------------------------------------------------------------------
-- Change 2: general admission, purchase limits, waiting room
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE events ADD COLUMN IF NOT EXISTS mode text NOT NULL DEFAULT 'reserved' CHECK (mode IN ('reserved','ga'));
ALTER TABLE events ADD COLUMN IF NOT EXISTS stock integer;
ALTER TABLE events ADD COLUMN IF NOT EXISTS per_user_limit integer NOT NULL DEFAULT 8;
ALTER TABLE events ADD COLUMN IF NOT EXISTS queue boolean NOT NULL DEFAULT false;
ALTER TABLE events ADD COLUMN IF NOT EXISTS admit_batch_size integer NOT NULL DEFAULT 100;
ALTER TABLE events ADD COLUMN IF NOT EXISTS admit_interval_ms integer NOT NULL DEFAULT 1000;
ALTER TABLE events ADD COLUMN IF NOT EXISTS admission_seconds integer NOT NULL DEFAULT 600;
ALTER TABLE events ALTER COLUMN venue_id DROP NOT NULL;
ALTER TABLE holds ADD COLUMN IF NOT EXISTS quantity integer;   -- tickets in the hold (seats for reserved events)
ALTER TABLE orders ADD COLUMN IF NOT EXISTS quantity integer;

-- One row per event. capacity = seats of the venue (reserved) or the stock (ga); it never changes.
-- ga: held and sold are THE stock count; the CHECK makes overselling impossible whatever the code does.
-- reserved: only sold is kept here (held seats are the unsold rows of seat_claims).
-- The event is sold out exactly when sold = capacity, and stays so.
CREATE TABLE IF NOT EXISTS event_counters (
  event_id integer PRIMARY KEY REFERENCES events(id),
  capacity integer NOT NULL,
  held     integer NOT NULL DEFAULT 0,
  sold     integer NOT NULL DEFAULT 0,
  CHECK (held >= 0 AND sold >= 0 AND held + sold <= capacity)
);

-- Tickets a buyer has for an event: actively held + bought. The purchase limit is checked and raised on this row.
CREATE TABLE IF NOT EXISTS user_tickets (
  event_id integer NOT NULL,
  user_id  bigint NOT NULL,
  n        integer NOT NULL CHECK (n >= 0),
  PRIMARY KEY (event_id, user_id)
);

-- Waiting room. A buyer's place is a number from the event's own sequence (queue_pos_<event id>).
-- Buyers with position <= upto are admitted; upto only ever grows, one batch per interval (admit_tick).
CREATE TABLE IF NOT EXISTS event_queue (
  event_id integer PRIMARY KEY REFERENCES events(id),
  upto     bigint NOT NULL DEFAULT 0,
  next_at  timestamptz NOT NULL DEFAULT now()    -- the earliest time of the next batch
);
CREATE TABLE IF NOT EXISTS queue_entries (
  event_id  integer NOT NULL,
  user_id   bigint NOT NULL,
  position  bigint NOT NULL,
  joined_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (event_id, user_id),
  UNIQUE (event_id, position)
);
-- One row per admitted batch: positions up to `upto` were admitted at `at` (the start of their admission time).
CREATE TABLE IF NOT EXISTS admit_batches (
  event_id integer NOT NULL,
  upto     bigint NOT NULL,
  at       timestamptz NOT NULL,
  PRIMARY KEY (event_id, upto)
);

CREATE TABLE IF NOT EXISTS schema_state (k text PRIMARY KEY, v text NOT NULL);

-- one-time backfill for data written before change 2
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM schema_state WHERE k = 'backfill2') THEN RETURN; END IF;
  UPDATE holds SET quantity = cardinality(seats) WHERE quantity IS NULL;
  UPDATE orders SET quantity = cardinality(seats) WHERE quantity IS NULL;
  INSERT INTO event_counters (event_id, capacity, held, sold)
    SELECT e.id, v.seat_count, 0, coalesce((SELECT sum(o.quantity) FROM orders o WHERE o.event_id = e.id), 0)
      FROM events e JOIN venues v ON v.id = e.venue_id
    ON CONFLICT DO NOTHING;
  INSERT INTO user_tickets (event_id, user_id, n)
    SELECT event_id, user_id, sum(quantity) FROM holds WHERE status IN ('active','purchased') GROUP BY 1, 2
    ON CONFLICT DO NOTHING;
  INSERT INTO schema_state VALUES ('backfill2', now()::text);
END $$;

DROP FUNCTION IF EXISTS create_hold(text, bigint, integer, integer[], integer, integer);

-- Creates a hold, all or nothing, in one statement (= one transaction, one round trip).
-- code: 'ok' | 'sold_out' | 'not_admitted' | 'limit_exceeded' | 'unavailable'. Anything but 'ok' leaves no trace.
-- The event's settings are passed in by the caller (they never change after the event is created).
-- Lock order, here and everywhere else: hold row, user_tickets row, seat_claims (in seat order), event_counters row.
CREATE OR REPLACE FUNCTION create_hold(p_id text, p_user bigint, p_event integer, p_ga boolean, p_seats integer[], p_qty integer,
                                       p_amount integer, p_seconds integer, p_limit integer, p_queue boolean, p_adm_seconds integer,
                                       OUT code text, OUT exp timestamptz)
LANGUAGE plpgsql AS $$
DECLARE
  k event_counters%ROWTYPE;
  pos bigint;
  adm timestamptz;
  n integer;
BEGIN
  SELECT * INTO k FROM event_counters WHERE event_id = p_event;
  IF k.sold >= k.capacity THEN code := 'sold_out'; RETURN; END IF;

  IF p_queue THEN
    SELECT position INTO pos FROM queue_entries WHERE event_id = p_event AND user_id = p_user;
    IF pos IS NULL THEN code := 'not_admitted'; RETURN; END IF;
    SELECT b.at INTO adm FROM admit_batches b WHERE b.event_id = p_event AND b.upto >= pos ORDER BY b.upto LIMIT 1;
    IF adm IS NULL OR adm + make_interval(secs => p_adm_seconds) <= clock_timestamp() THEN code := 'not_admitted'; RETURN; END IF;
  END IF;

  -- read-only refusals first: at an on-sale almost every request loses, and a loser should write nothing
  IF p_ga THEN
    IF k.held + k.sold + p_qty > k.capacity THEN code := 'unavailable'; RETURN; END IF;
  ELSIF EXISTS (SELECT 1 FROM seat_claims WHERE event_id = p_event AND seat_no = ANY (p_seats)) THEN
    code := 'unavailable'; RETURN;
  END IF;
  IF p_qty > p_limit OR coalesce((SELECT u.n FROM user_tickets u WHERE u.event_id = p_event AND u.user_id = p_user), 0) + p_qty > p_limit THEN
    code := 'limit_exceeded'; RETURN;
  END IF;

  -- purchase limit: check-and-add under the row lock of this buyer's counter, so parallel requests of one buyer
  -- (through any replicas) are serialized here and can never add up to more than the limit
  INSERT INTO user_tickets AS u (event_id, user_id, n) VALUES (p_event, p_user, p_qty)
    ON CONFLICT (event_id, user_id) DO UPDATE SET n = u.n + p_qty WHERE u.n + p_qty <= p_limit;
  IF NOT FOUND THEN code := 'limit_exceeded'; RETURN; END IF;

  IF p_ga THEN
    -- stock: conditional add under the row lock of the event's counter
    UPDATE event_counters c SET held = c.held + p_qty WHERE c.event_id = p_event AND c.held + c.sold + p_qty <= c.capacity;
    IF NOT FOUND THEN
      UPDATE user_tickets u SET n = u.n - p_qty WHERE u.event_id = p_event AND u.user_id = p_user;
      code := CASE WHEN (SELECT c.sold >= c.capacity FROM event_counters c WHERE c.event_id = p_event) THEN 'sold_out' ELSE 'unavailable' END;
      RETURN;
    END IF;
  ELSE
    INSERT INTO seat_claims (event_id, seat_no, hold_id, user_id)
      SELECT p_event, s, p_id, p_user FROM unnest(p_seats) AS s ORDER BY s
      ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> p_qty THEN   -- lost the race for a seat: give back what was taken
      DELETE FROM seat_claims WHERE hold_id = p_id;
      UPDATE user_tickets u SET n = u.n - p_qty WHERE u.event_id = p_event AND u.user_id = p_user;
      code := 'unavailable'; RETURN;
    END IF;
  END IF;

  exp := clock_timestamp() + make_interval(secs => p_seconds);
  INSERT INTO holds (id, user_id, event_id, seats, quantity, amount_cents, expires_at)
    VALUES (p_id, p_user, p_event, p_seats, p_qty, p_amount, exp);
  code := 'ok';
END $$;

-- Gives back what ended holds had taken: the buyers' limit counters, the seats, the ga stock. Same lock order as above.
CREATE OR REPLACE FUNCTION give_back(p_ids text[], p_users bigint[], p_events integer[], p_qtys integer[]) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE user_tickets u SET n = u.n - s.q
    FROM (SELECT e, us, sum(q)::int AS q FROM unnest(p_events, p_users, p_qtys) AS t(e, us, q) GROUP BY e, us) s
   WHERE u.event_id = s.e AND u.user_id = s.us;
  DELETE FROM seat_claims c WHERE c.hold_id = ANY (p_ids) AND NOT c.sold;
  UPDATE event_counters c SET held = c.held - s.q
    FROM (SELECT t.e, sum(t.q)::int AS q FROM unnest(p_events, p_qtys) AS t(e, q) JOIN events ev ON ev.id = t.e AND ev.mode = 'ga' GROUP BY t.e) s
   WHERE c.event_id = s.e;
END $$;

-- 'done' when released now; otherwise the hold's status ('active' = a payment is in flight), NULL = no such hold.
CREATE OR REPLACE FUNCTION release_hold(p_id text, p_user bigint) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE ev integer; qty integer;
BEGIN
  UPDATE holds SET status = 'released' WHERE id = p_id AND user_id = p_user AND status = 'active' AND pay_lease_until IS NULL
    RETURNING event_id, quantity INTO ev, qty;
  IF FOUND THEN
    PERFORM give_back(ARRAY[p_id], ARRAY[p_user], ARRAY[ev], ARRAY[qty]);
    RETURN 'done';
  END IF;
  RETURN (SELECT status FROM holds WHERE id = p_id AND user_id = p_user);
END $$;

-- Expires overdue holds. One replica at a time (advisory lock held to the end of the transaction); the others skip.
CREATE OR REPLACE FUNCTION expire_holds() RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE ids text[]; us bigint[]; es integer[]; qs integer[];
BEGIN
  IF NOT pg_try_advisory_xact_lock(727002) THEN RETURN 0; END IF;
  WITH ex AS (
    UPDATE holds SET status = 'expired'
     WHERE id IN (SELECT id FROM holds WHERE status = 'active' AND expires_at <= clock_timestamp() AND pay_lease_until IS NULL
                   ORDER BY expires_at LIMIT 2000 FOR UPDATE SKIP LOCKED)
       AND status = 'active' AND pay_lease_until IS NULL
    RETURNING id, user_id, event_id, quantity)
  SELECT array_agg(id), array_agg(user_id), array_agg(event_id), array_agg(quantity) INTO ids, us, es, qs FROM ex;
  IF ids IS NULL THEN RETURN 0; END IF;
  PERFORM give_back(ids, us, es, qs);
  RETURN cardinality(ids);
END $$;

-- finalize_hold (after a succeeded charge) is defined below with the tickets, in the change 3 part.

-- Joins the waiting room (or returns the existing place).
CREATE OR REPLACE FUNCTION join_queue(p_event integer, p_user bigint) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE p bigint;
BEGIN
  SELECT position INTO p FROM queue_entries WHERE event_id = p_event AND user_id = p_user;
  IF FOUND THEN RETURN p; END IF;
  p := nextval(('queue_pos_' || p_event)::regclass);
  INSERT INTO queue_entries (event_id, user_id, position) VALUES (p_event, p_user, p) ON CONFLICT (event_id, user_id) DO NOTHING;
  IF NOT FOUND THEN SELECT position INTO p FROM queue_entries WHERE event_id = p_event AND user_id = p_user; END IF;
  RETURN p;
END $$;

-- Admission. Called by every replica several times a second; an event's batch is admitted by whichever replica gets
-- the row lock of its event_queue row first after next_at, and next_at then moves on by the event's interval,
-- so the rate is one batch per interval whatever the number of replicas.
CREATE OR REPLACE FUNCTION admit_tick() RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE r record; last bigint; nu bigint; n integer := 0; iv interval;
BEGIN
  FOR r IN
    SELECT q.event_id, q.upto, q.next_at, e.admit_batch_size AS b, e.admit_interval_ms AS ms
      FROM event_queue q JOIN events e ON e.id = q.event_id
     WHERE q.next_at <= clock_timestamp()
       AND EXISTS (SELECT 1 FROM queue_entries w WHERE w.event_id = q.event_id AND w.position > q.upto)
       AND NOT EXISTS (SELECT 1 FROM event_counters c WHERE c.event_id = q.event_id AND c.sold >= c.capacity)
       FOR UPDATE OF q SKIP LOCKED
  LOOP
    SELECT max(position) INTO last FROM queue_entries WHERE event_id = r.event_id;
    IF last IS NULL OR last <= r.upto OR r.next_at > clock_timestamp() THEN CONTINUE; END IF;
    nu := LEAST(r.upto + r.b, last);
    iv := make_interval(secs => r.ms / 1000.0);
    UPDATE event_queue SET upto = nu,
           next_at = CASE WHEN next_at + iv <= clock_timestamp() THEN clock_timestamp() + iv ELSE next_at + iv END
     WHERE event_id = r.event_id;
    INSERT INTO admit_batches (event_id, upto, at) VALUES (r.event_id, nu, clock_timestamp());
    n := n + 1;
  END LOOP;
  RETURN n;
END $$;

-- ---------------------------------------------------------------------------------------------------------------
-- Change 3: tickets and resale
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE events ADD COLUMN IF NOT EXISTS resale_cap_percent integer NOT NULL DEFAULT 120;

-- One row per bought seat / general-admission ticket. owner_id is THE owner; it changes only in resale_finalize.
CREATE TABLE IF NOT EXISTS tickets (
  id         text PRIMARY KEY,
  event_id   integer NOT NULL,
  seat_no    integer,                 -- NULL for general admission
  owner_id   bigint NOT NULL,
  order_id   text NOT NULL,           -- the order that created the ticket
  face_cents integer NOT NULL,        -- the face price: what the event charged for it
  listing_id text,                    -- the open listing of this ticket, if any
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tickets_owner ON tickets (owner_id);
CREATE INDEX IF NOT EXISTS tickets_order ON tickets (order_id);

-- A listing is open, sold or withdrawn. While a buyer pays, buyer_id and pay_lease_until are set (the lease).
CREATE TABLE IF NOT EXISTS listings (
  id              text PRIMARY KEY,
  ticket_id       text NOT NULL REFERENCES tickets(id),
  event_id        integer NOT NULL,
  seller_id       bigint NOT NULL,
  price_cents     integer NOT NULL CHECK (price_cents >= 0),
  status          text NOT NULL DEFAULT 'open' CHECK (status IN ('open','sold','withdrawn')),
  buyer_id        bigint,
  pay_lease_until timestamptz,
  order_id        text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  CHECK ((buyer_id IS NULL) = (pay_lease_until IS NULL) OR status = 'sold')
);
-- a ticket has at most one open listing, whatever the code does
CREATE UNIQUE INDEX IF NOT EXISTS listings_open_ticket ON listings (ticket_id) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS listings_event_open ON listings (event_id) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS listings_open_lease ON listings (pay_lease_until) WHERE status = 'open' AND pay_lease_until IS NOT NULL;

-- a resale purchase is an order too: no hold, one ticket, one listing
ALTER TABLE orders ALTER COLUMN hold_id DROP NOT NULL;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS listing_id text;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS ticket_id text;
CREATE UNIQUE INDEX IF NOT EXISTS orders_listing ON orders (listing_id);

-- one-time backfill: tickets for orders made before change 3
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM schema_state WHERE k = 'backfill3') THEN RETURN; END IF;
  INSERT INTO tickets (id, event_id, seat_no, owner_id, order_id, face_cents, created_at)
    SELECT 'tkt_' || replace(gen_random_uuid()::text, '-', ''), o.event_id, s.seat_no, o.user_id, o.id,
           o.amount_cents / GREATEST(coalesce(o.quantity, cardinality(o.seats)), 1), o.created_at
      FROM orders o
      CROSS JOIN LATERAL (SELECT u AS seat_no FROM unnest(o.seats) AS u
                          UNION ALL
                          SELECT NULL FROM generate_series(1, CASE WHEN cardinality(o.seats) = 0 THEN coalesce(o.quantity, 0) ELSE 0 END)) s
     WHERE o.listing_id IS NULL AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.order_id = o.id);
  INSERT INTO schema_state VALUES ('backfill3', now()::text);
END $$;

-- After a succeeded charge: hold -> purchased, the order, one ticket per seat, seats sold, counters. Idempotent.
CREATE OR REPLACE FUNCTION finalize_hold(p_id text, p_order text, p_charge text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE h holds%ROWTYPE; ga boolean;
BEGIN
  UPDATE holds SET status = 'purchased', pay_lease_until = NULL WHERE id = p_id AND status = 'active' RETURNING * INTO h;
  IF NOT FOUND THEN RETURN; END IF;
  INSERT INTO orders (id, hold_id, user_id, event_id, seats, quantity, amount_cents, charge_id)
    VALUES (p_order, p_id, h.user_id, h.event_id, h.seats, h.quantity, h.amount_cents, p_charge)
    ON CONFLICT (hold_id) DO NOTHING;
  IF FOUND THEN
    INSERT INTO tickets (id, event_id, seat_no, owner_id, order_id, face_cents)
      SELECT 'tkt_' || replace(gen_random_uuid()::text, '-', ''), h.event_id, s.seat_no, h.user_id, p_order, h.amount_cents / GREATEST(h.quantity, 1)
        FROM (SELECT u AS seat_no FROM unnest(h.seats) AS u
              UNION ALL
              SELECT NULL FROM generate_series(1, CASE WHEN cardinality(h.seats) = 0 THEN h.quantity ELSE 0 END)) s;
  END IF;
  UPDATE seat_claims SET sold = true WHERE hold_id = p_id;
  SELECT mode = 'ga' INTO ga FROM events WHERE id = h.event_id;
  UPDATE event_counters c SET sold = c.sold + h.quantity, held = c.held - CASE WHEN ga THEN h.quantity ELSE 0 END WHERE c.event_id = h.event_id;
END $$;

-- Resale lock order: listing row, ticket row, user_tickets row. (Creating a listing locks the ticket and inserts a new
-- listing row, which nobody else can hold.) Holds never touch listings or tickets, so the two orders cannot cross.

-- Lists a ticket. 'ok' | 'not_found' (not this user's ticket) | 'above_cap' | 'already_listed'.
CREATE OR REPLACE FUNCTION list_ticket(p_id text, p_ticket text, p_user bigint, p_price integer, p_cap_percent integer) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE t tickets%ROWTYPE;
BEGIN
  -- the row lock serializes listing against a second listing and against the sale of the ticket
  SELECT * INTO t FROM tickets WHERE id = p_ticket AND owner_id = p_user FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF p_price::bigint * 100 > t.face_cents::bigint * p_cap_percent THEN RETURN 'above_cap'; END IF;
  IF t.listing_id IS NOT NULL THEN RETURN 'already_listed'; END IF;
  INSERT INTO listings (id, ticket_id, event_id, seller_id, price_cents) VALUES (p_id, p_ticket, t.event_id, p_user, p_price);
  UPDATE tickets SET listing_id = p_id WHERE id = p_ticket;
  RETURN 'ok';
END $$;

-- 'done' | 'not_found' (no such listing of this seller) | 'sold' | 'paying' (a buyer's payment is in flight).
CREATE OR REPLACE FUNCTION withdraw_listing(p_id text, p_user bigint) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE l listings%ROWTYPE;
BEGIN
  SELECT * INTO l FROM listings WHERE id = p_id AND seller_id = p_user FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF l.status = 'withdrawn' THEN RETURN 'done'; END IF;
  IF l.status = 'sold' THEN RETURN 'sold'; END IF;
  IF l.buyer_id IS NOT NULL THEN RETURN 'paying'; END IF;
  UPDATE listings SET status = 'withdrawn' WHERE id = p_id;
  UPDATE tickets SET listing_id = NULL WHERE id = l.ticket_id AND listing_id = p_id;
  RETURN 'done';
END $$;

-- Takes the listing for one buyer before the charge: the lease, and the buyer's purchase-limit count.
-- 'ok' | 'not_found' | 'sold' | 'own_listing' | 'limit_exceeded' | 'busy' (somebody's payment is in flight).
CREATE OR REPLACE FUNCTION resale_reserve(p_id text, p_buyer bigint, p_limit integer, OUT code text, OUT price integer)
LANGUAGE plpgsql AS $$
DECLARE l listings%ROWTYPE;
BEGIN
  -- every buyer of this listing, through any replica, queues on this row lock: one of them gets the lease
  SELECT * INTO l FROM listings WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN code := 'not_found'; RETURN; END IF;
  IF l.status <> 'open' THEN code := 'sold'; RETURN; END IF;
  IF l.seller_id = p_buyer THEN code := 'own_listing'; RETURN; END IF;
  price := l.price_cents;
  IF l.buyer_id IS NOT NULL THEN
    -- a lapsed lease means "outcome unknown": only the same buyer's attempt (same idempotency key) may continue it
    IF l.buyer_id = p_buyer AND l.pay_lease_until < clock_timestamp() THEN
      UPDATE listings SET pay_lease_until = clock_timestamp() + interval '20 seconds' WHERE id = p_id;
      code := 'ok'; RETURN;
    END IF;
    code := 'busy'; RETURN;
  END IF;
  INSERT INTO user_tickets AS u (event_id, user_id, n) VALUES (l.event_id, p_buyer, 1)
    ON CONFLICT (event_id, user_id) DO UPDATE SET n = u.n + 1 WHERE u.n + 1 <= p_limit;
  IF NOT FOUND OR p_limit < 1 THEN code := 'limit_exceeded'; RETURN; END IF;
  UPDATE listings SET buyer_id = p_buyer, pay_lease_until = clock_timestamp() + interval '20 seconds' WHERE id = p_id;
  code := 'ok';
END $$;

-- A definite "no money taken": the listing is open to everyone again and the buyer's limit count goes back.
CREATE OR REPLACE FUNCTION resale_release(p_id text, p_buyer bigint) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE ev integer;
BEGIN
  UPDATE listings SET buyer_id = NULL, pay_lease_until = NULL WHERE id = p_id AND status = 'open' AND buyer_id = p_buyer
    RETURNING event_id INTO ev;
  IF FOUND THEN UPDATE user_tickets u SET n = GREATEST(u.n - 1, 0) WHERE u.event_id = ev AND u.user_id = p_buyer; END IF;
END $$;

-- After a succeeded charge: listing -> sold, the ticket to the buyer, the order, the seller's limit count. Idempotent.
CREATE OR REPLACE FUNCTION resale_finalize(p_id text, p_order text, p_charge text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE l listings%ROWTYPE; seat integer;
BEGIN
  UPDATE listings SET status = 'sold', pay_lease_until = NULL, order_id = p_order WHERE id = p_id AND status = 'open' AND buyer_id IS NOT NULL
    RETURNING * INTO l;
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE tickets SET owner_id = l.buyer_id, listing_id = NULL WHERE id = l.ticket_id RETURNING seat_no INTO seat;
  INSERT INTO orders (id, hold_id, listing_id, ticket_id, user_id, event_id, seats, quantity, amount_cents, charge_id)
    VALUES (p_order, NULL, p_id, l.ticket_id, l.buyer_id, l.event_id, CASE WHEN seat IS NULL THEN '{}'::integer[] ELSE ARRAY[seat] END, 1, l.price_cents, p_charge);
  UPDATE user_tickets u SET n = GREATEST(u.n - 1, 0) WHERE u.event_id = l.event_id AND u.user_id = l.seller_id;
END $$;

SELECT pg_advisory_unlock(727001);
