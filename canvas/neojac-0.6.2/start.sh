#!/bin/bash
cd /work/app || exit 1
if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
    exit 0
fi
if [ ! -x dist/canvas ] || [ ! -d dist/site ]; then
    bash ./build.sh >> /work/app/build.log 2>&1 || exit 1
fi
mkdir -p data
CANVAS_LISTEN=0.0.0.0:8080 CANVAS_DATA=/work/app/data CANVAS_SITE=/work/app/dist/site \
    nohup setsid ./dist/canvas >> /work/app/data/server.log 2>&1 < /dev/null &
for i in $(seq 1 100); do
    if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
        exit 0
    fi
    sleep 0.1
done
echo "canvas did not start; see /work/app/data/server.log" >&2
exit 1
