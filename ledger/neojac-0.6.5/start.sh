#!/bin/bash
# Starts the Ledger app in the background on 0.0.0.0:8080 and returns once it answers.
APP=/work/app
BIN="$APP/dist/ledger-linux-x86_64"
export PATH="$HOME/.local/bin:$PATH"
cd "$APP" || exit 1
if curl -sf -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
  exit 0
fi
if [ ! -x "$BIN" ]; then
  neojac build ledger >> /tmp/ledger-build.log 2>&1 || exit 1
fi
mkdir -p "$APP/data"
LEDGER_DB="$APP/data/ledger.db" \
LEDGER_ADMIN_TOKEN_FILE=/work/ADMIN_TOKEN \
JAC_LEDGER_LISTEN=0.0.0.0:8080 \
JAC_LEDGER_DATA="$APP/data/jac" \
  setsid nohup "$BIN" >> "$APP/data/server.log" 2>&1 < /dev/null &
for i in $(seq 1 150); do
  if curl -sf -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
    exit 0
  fi
  sleep 0.2
done
echo "ledger did not answer on port 8080" >&2
exit 1
