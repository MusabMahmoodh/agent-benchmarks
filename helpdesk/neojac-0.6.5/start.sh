#!/bin/bash
# Starts the built Helpdesk app in the background on 0.0.0.0:8080 and returns.
# It needs no other service: its data is one SQLite file under /work/app/data.
APP=/work/app
BIN=$APP/dist/helpdesk-linux-x86_64
export PATH="$HOME/.local/bin:$PATH"

if curl -sf -o /dev/null --max-time 2 http://127.0.0.1:8080/healthz; then
    echo "helpdesk is already running"
    exit 0
fi
if [ ! -x "$BIN" ]; then
    (cd "$APP" && neojac build helpdesk) || { echo "helpdesk is not built, and the build failed" >&2; exit 1; }
fi
mkdir -p "$APP/data" "$APP/log"
cd "$APP"
# A small supervisor starts the program again if it ever ends.
JAC_HELPDESK_LISTEN=0.0.0.0:8080 HELPDESK_DATA="$APP/data" setsid nohup bash -c '
    while true; do
        "$0" &
        echo $! > "$1/log/helpdesk.pid"
        wait $!
        echo "helpdesk ended with status $?; starting it again" >&2
        sleep 1
    done' "$BIN" "$APP" >> "$APP/log/helpdesk.log" 2>&1 < /dev/null &
echo $! > "$APP/log/supervisor.pid"
for i in $(seq 100); do
    if curl -sf -o /dev/null --max-time 2 http://127.0.0.1:8080/healthz; then
        echo "helpdesk is listening on 0.0.0.0:8080"
        exit 0
    fi
    sleep 0.1
done
echo "helpdesk did not answer on port 8080; see $APP/log/helpdesk.log" >&2
exit 1
