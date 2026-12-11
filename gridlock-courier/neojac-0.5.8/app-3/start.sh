#!/bin/sh
# Start the built Gridlock Courier app in the background on 127.0.0.1:8080.
APP_DIR=/work/app
BIN="$APP_DIR/dist/gridlock-linux-x86_64/gridlock"
mkdir -p "$APP_DIR/data"
cd "$APP_DIR/dist/gridlock-linux-x86_64" || exit 1
JAC_GRIDLOCK_LISTEN=127.0.0.1:8080 JAC_GRIDLOCK_DATA="$APP_DIR/data" \
  nohup setsid "$BIN" >> "$APP_DIR/server.log" 2>&1 < /dev/null &
echo $! > "$APP_DIR/server.pid"
i=0
while [ $i -lt 60 ]; do
  if curl -fsS -o /dev/null http://127.0.0.1:8080/healthz 2>/dev/null; then exit 0; fi
  i=$((i+1)); sleep 0.5
done
echo "app did not answer on 127.0.0.1:8080" >&2
exit 1
