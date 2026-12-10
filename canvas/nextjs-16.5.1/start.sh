#!/bin/bash
# Starts the built app in the background on 0.0.0.0:8080 and returns. Data is kept in /work/app/data.
cd /work/app || exit 1
if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then echo "already running"; exit 0; fi
mkdir -p data
if [ ! -f dist/index.js ] || [ ! -d .next ]; then npm run build >> data/build.log 2>&1; fi
NODE_ENV=production PORT=8080 CANVAS_DATA=/work/app/data setsid nohup node dist/index.js >> data/server.log 2>&1 < /dev/null &
for i in $(seq 1 100); do
  if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then echo "started"; exit 0; fi
  sleep 0.2
done
echo "the app did not answer on port 8080; see /work/app/data/server.log" >&2
exit 1
