#!/bin/sh
# Start the built Gridlock Courier app in the background on 127.0.0.1:8080
cd /work/app || exit 1
NODE_ENV=production nohup ./node_modules/.bin/next start -H 127.0.0.1 -p 8080 >> /work/app/server.log 2>&1 &
# wait until it answers
for i in $(seq 1 60); do
  curl -fs -o /dev/null http://127.0.0.1:8080/healthz && exit 0
  sleep 0.5
done
exit 0
