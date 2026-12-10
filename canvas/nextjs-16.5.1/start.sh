#!/bin/bash
# Starts the built app in the background on 0.0.0.0:8080 and returns. Data is kept in /work/app/data.
# The app runs from the newest release, /work/app/releases/current (made by /work/deploy.sh); when there is
# none yet, one is built first.
APP=/work/app
DATA="$APP/data"
REL="$APP/releases"
if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then echo "already running"; exit 0; fi
mkdir -p "$DATA" "$REL"
if [ ! -f "$REL/current/dist/index.js" ] || [ ! -d "$REL/current/.next" ]; then
  DIR=$(bash "$APP/scripts/build-release.sh" 2>> "$DATA/build.log") || { echo "the build failed; see $DATA/build.log" >&2; exit 1; }
  ln -sfn "$DIR" "$REL/current.tmp" && mv -Tf "$REL/current.tmp" "$REL/current"
fi
DIR=$(readlink -f "$REL/current")
cd "$DIR" || exit 1
NODE_ENV=production PORT=8080 CANVAS_DATA="$DATA" CANVAS_APP_DIR="$DIR" setsid nohup node dist/index.js >> "$DATA/server.log" 2>&1 < /dev/null &
for i in $(seq 1 300); do
  if curl -fsS -m 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then echo "started"; exit 0; fi
  sleep 0.2
done
echo "the app did not answer on port 8080; see $DATA/server.log" >&2
exit 1
