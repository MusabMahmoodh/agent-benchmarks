#!/bin/bash
# Rebuilds the app from /work/app and replaces the running instance with the new build.
# The old instance keeps serving while the new one is built; it is stopped only when the
# build succeeded, and it commits every change it has answered before it leaves.
set -euo pipefail
cd /work/app
bash ./build.sh >> /work/app/build.log 2>&1 || { echo "the build failed; the running instance was left alone (see /work/app/build.log)" >&2; exit 1; }
bash ./stop.sh
bash /work/start.sh
for i in $(seq 1 100); do
    if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
        echo "deployed build $(cat /work/app/dist/site/build.txt 2>/dev/null)"
        exit 0
    fi
    sleep 0.1
done
echo "the new instance does not answer on port 8080" >&2
exit 1
