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

-- All-or-nothing hold: claims every seat or none, in one statement and one round trip.
-- p_seats must be sorted (the caller sorts) so that two overlapping holds never deadlock.
-- Returns NULL when a seat is taken. A refused hold writes nothing (the cheap, common case at an on-sale is
-- answered by the read-only check; a lost race is undone by aborting the statement).
CREATE OR REPLACE FUNCTION create_hold(p_id text, p_user bigint, p_event integer, p_seats integer[], p_amount integer, p_seconds integer)
RETURNS timestamptz LANGUAGE plpgsql AS $$
DECLARE
  n integer;
  exp timestamptz;
BEGIN
  IF EXISTS (SELECT 1 FROM seat_claims WHERE event_id = p_event AND seat_no = ANY (p_seats)) THEN
    RETURN NULL;
  END IF;
  INSERT INTO seat_claims (event_id, seat_no, hold_id, user_id)
    SELECT p_event, s, p_id, p_user FROM unnest(p_seats) AS s ORDER BY s
    ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> coalesce(array_length(p_seats, 1), 0) THEN
    RAISE EXCEPTION 'seat taken' USING ERRCODE = 'DR409';
  END IF;
  exp := clock_timestamp() + make_interval(secs => p_seconds);
  INSERT INTO holds (id, user_id, event_id, seats, amount_cents, expires_at)
    VALUES (p_id, p_user, p_event, p_seats, p_amount, exp);
  RETURN exp;
END $$;

SELECT pg_advisory_unlock(727001);
