#!/bin/sh
# Starts the built Gridlock Courier app in the background on 127.0.0.1:8080.
APP_DIR=/work/app
BIN="$APP_DIR/dist/web-linux-x86_64/web"
mkdir -p "$APP_DIR/data" "$APP_DIR/logs"
cd "$APP_DIR"
JAC_WEB_LISTEN=127.0.0.1:8080 JAC_WEB_DATA="$APP_DIR/data" \
  nohup setsid "$BIN" >>"$APP_DIR/logs/server.log" 2>&1 </dev/null &
echo $! > "$APP_DIR/logs/server.pid"
i=0
while [ $i -lt 50 ]; do
  if curl -fs -o /dev/null http://127.0.0.1:8080/healthz; then exit 0; fi
  i=$((i+1)); sleep 0.2
done
echo "server did not answer on 127.0.0.1:8080 yet" >&2
exit 0
