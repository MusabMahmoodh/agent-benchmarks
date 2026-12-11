#!/bin/sh
cd /work/app
if [ -f /work/app/.server.pid ] && kill -0 "$(cat /work/app/.server.pid)" 2>/dev/null; then
  kill "$(cat /work/app/.server.pid)" 2>/dev/null
  sleep 1
fi
JAC_WEB_LISTEN=127.0.0.1:8080 JAC_WEB_DATA=/work/app/data nohup setsid /work/app/dist/web-linux-x86_64/web >> /work/app/server.log 2>&1 < /dev/null &
echo $! > /work/app/.server.pid
for i in $(seq 1 50); do
  if curl -fs http://127.0.0.1:8080/healthz >/dev/null 2>&1; then exit 0; fi
  sleep 0.2
done
exit 0
