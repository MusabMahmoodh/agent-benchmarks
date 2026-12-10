#!/bin/bash
# Development helper: rebuild and restart the instance on $PORT (default 8080).
PORT="${PORT:-8080}"
cd /work/app && npm run build >/tmp/build.log 2>&1 || { tail -30 /tmp/build.log; exit 1; }
pid=$(ss -ltnpH "sport = :$PORT" | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u)
[ -n "$pid" ] && kill $pid && sleep 1
PORT=$PORT /work/start.sh
for i in $(seq 1 60); do curl -sf -o /dev/null "http://127.0.0.1:$PORT/healthz" && break; sleep 0.5; done
echo "up on $PORT"
