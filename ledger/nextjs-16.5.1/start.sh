#!/bin/bash
# Starts the Ledger app (custom Node server: JSON API + Next.js pages) in the background on 0.0.0.0:8080 and returns.
cd /work/app || exit 1
if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then exit 0; fi
if [ ! -f .next/BUILD_ID ] || [ ! -f dist/server.js ]; then npm run build >>/work/app/build.log 2>&1 || exit 1; fi
mkdir -p /work/app/data
export NODE_ENV=production LEDGER_DATA_DIR=/work/app/data ADMIN_TOKEN_FILE=/work/ADMIN_TOKEN NODE_NO_WARNINGS=1 PORT=8080 HOST=0.0.0.0
setsid nohup node --max-old-space-size=4096 dist/server.js >>/work/app/server.log 2>&1 < /dev/null &
for i in $(seq 1 150); do
  curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1 && exit 0
  sleep 0.1
done
exit 0
