#!/bin/sh
# Starts the built Gridlock Courier app in the background on 127.0.0.1:8080.
cd /work/app || exit 1
mkdir -p /work/app/data
NODE_ENV=production DATA_DIR=/work/app/data nohup ./node_modules/.bin/next start -H 127.0.0.1 -p 8080 >> /work/app/server.log 2>&1 < /dev/null &
echo $! > /work/app/server.pid
# wait until it answers
i=0
while [ $i -lt 60 ]; do
  if curl -fs http://127.0.0.1:8080/healthz >/dev/null 2>&1; then exit 0; fi
  i=$((i+1)); sleep 0.5
done
exit 0
