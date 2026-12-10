#!/bin/bash
# Starts one instance of Drop in the background on $PORT (default 8080) and returns.
# Starts the shared PostgreSQL server first when it is not running. Never stops anything.
set -u
PORT="${PORT:-8080}"
APP=/work/app
PG=/work/pg
PGBIN="$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)"
export PATH="$PGBIN:/usr/local/bin:$PATH"
export PGHOST="$PG/run" PGPORT=5433 PGDATABASE=drop
mkdir -p "$PG/run" /work/logs

# several instances may start at once: one of them brings the database up, the others wait
exec 9>"$PG/start.lock"
flock 9
if ! pg_isready -q -h "$PGHOST" -p "$PGPORT"; then
  if [ ! -f "$PG/data/PG_VERSION" ]; then
    initdb -D "$PG/data" -E UTF8 --locale=C.UTF-8 -A trust >>/work/logs/postgres-init.log 2>&1
    cat >>"$PG/data/postgresql.conf" <<CONF
listen_addresses = ''
unix_socket_directories = '$PG/run'
port = $PGPORT
max_connections = 300
shared_buffers = 512MB
synchronous_commit = on
fsync = on
checkpoint_timeout = 10min
max_wal_size = 4GB
log_min_messages = warning
CONF
  fi
  setsid pg_ctl -D "$PG/data" -l /work/logs/postgres.log -w -t 120 start 9>&- </dev/null >>/work/logs/postgres-init.log 2>&1
  for i in $(seq 1 120); do pg_isready -q -h "$PGHOST" -p "$PGPORT" && break; sleep 0.5; done
fi
psql -d postgres -Atqc "SELECT 1 FROM pg_database WHERE datname='drop'" | grep -q 1 || createdb drop
# apply the schema only when this version of it has not been applied yet (a replica restarted during a sale must not run DDL)
SCHEMA_SUM="$(md5sum < "$APP/db/schema.sql" | cut -d' ' -f1)"
if [ "$(psql -Atqc "SELECT v FROM schema_state WHERE k='schema_md5'" 2>/dev/null)" != "$SCHEMA_SUM" ]; then
  psql -q -v ON_ERROR_STOP=1 -f "$APP/db/schema.sql" >/dev/null 2>>/work/logs/schema.log &&
    psql -q -c "INSERT INTO schema_state VALUES ('schema_md5','$SCHEMA_SUM') ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v" >/dev/null 2>>/work/logs/schema.log
fi
if [ ! -f "$APP/.next/BUILD_ID" ] || [ ! -f "$APP/dist/server.js" ]; then (cd "$APP" && npm run build >>/work/logs/build.log 2>&1); fi
flock -u 9
exec 9>&-

cd "$APP"
NODE_ENV=production PORT="$PORT" HOSTNAME=0.0.0.0 setsid nohup node dist/server.js \
  >>"/work/logs/app-$PORT.log" 2>&1 </dev/null &
exit 0
