#!/bin/sh
cd /work/app || exit 1
export NODE_ENV=production DATA_DIR=/work/app/data
setsid nohup ./node_modules/.bin/next start -H 127.0.0.1 -p 8080 >> /work/app/server.log 2>&1 < /dev/null &
for i in $(seq 1 60); do
  curl -sf http://127.0.0.1:8080/healthz >/dev/null 2>&1 && exit 0
  sleep 0.5
done
exit 0
