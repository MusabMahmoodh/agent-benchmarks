#!/bin/bash
# Starts the Ledger app in the background and returns once it answers on 0.0.0.0:8080.
# The app is several copies of one program (dist/ledger-linux-x86_64), all on the same SQLite
# database: six answer requests (local ports 8101-8106) behind haproxy on port 8080; one, the writer
# (port 8099, LEDGER_ROLE=writer), applies every request that moves money, in batches, for the six;
# and one (port 8100, LEDGER_ROLE=maintenance) checkpoints the database and runs the scheduled
# reconciliation.
# Whatever part is not answering is started; parts that already answer are left alone.
APP=/work/app
BIN="$APP/dist/ledger-linux-x86_64"
PORTS="8101 8102 8103 8104 8105 8106"
export PATH="$HOME/.local/bin:$PATH"
cd "$APP" || exit 1
mkdir -p "$APP/data"

up() { curl -sf -m 2 "http://127.0.0.1:$1/healthz" >/dev/null 2>&1; }

if [ ! -x "$BIN" ]; then
  neojac build ledger >> /tmp/ledger-build.log 2>&1 || exit 1
fi

start_copy() {
  port=$1; shift
  env "$@" \
    LEDGER_DB="$APP/data/ledger.db" \
    LEDGER_ADMIN_TOKEN_FILE=/work/ADMIN_TOKEN \
    JAC_LEDGER_LISTEN="127.0.0.1:$port" \
    JAC_LEDGER_DATA="$APP/data/jac-$port" \
    setsid nohup "$BIN" >> "$APP/data/server-$port.log" 2>&1 < /dev/null &
}

if ! up 8099; then
  start_copy 8099 JAC_TICKS_OFF=all LEDGER_ROLE=writer
fi
if ! up 8100; then
  start_copy 8100 LEDGER_ROLE=maintenance
fi
for port in $PORTS; do
  if ! up "$port"; then
    start_copy "$port" JAC_TICKS_OFF=all LEDGER_ROLE=serve LEDGER_WRITER=127.0.0.1:8098
  fi
done

if ! up 8080; then
  setsid nohup haproxy -f "$APP/deploy/haproxy.cfg" -db >> "$APP/data/haproxy.log" 2>&1 < /dev/null &
fi

for i in $(seq 1 150); do
  all=1
  for port in 8099 8100 $PORTS 8080; do
    up "$port" || { all=0; break; }
  done
  [ "$all" = 1 ] && exit 0
  sleep 0.2
done
# serving through at least one copy is enough to answer; report what is missing
if up 8080; then
  echo "ledger: some app processes did not answer" >&2
  exit 0
fi
echo "ledger did not answer on port 8080" >&2
exit 1
