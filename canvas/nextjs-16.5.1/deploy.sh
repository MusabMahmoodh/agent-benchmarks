#!/bin/bash
# Rebuilds the app from /work/app and replaces the running instance with the new build.
# Returns when the new instance answers on port 8080.
#
# The build is made in a directory of its own while the old instance goes on serving. The new instance then
# starts, gets ready, tells the old one to stop, waits until it is gone (its streams end, the requests it has
# are answered, every change is in the board logs), and only then reads the data and opens the port.
set -uo pipefail
APP=/work/app
DATA="$APP/data"
REL="$APP/releases"
mkdir -p "$DATA" "$REL"
exec 9> "$DATA/deploy.lock"
flock 9
log() { echo "[deploy $(date +%H:%M:%S)] $*"; }

DIR=$(bash "$APP/scripts/build-release.sh" 2>> "$DATA/build.log") || { log "build failed, see $DATA/build.log"; tail -n 30 "$DATA/build.log"; exit 1; }
BUILD=$(tr -d '\n' < "$DIR/BUILD_ID")
log "built $BUILD in $DIR"

OLD=$(curl -fsS -m 3 http://127.0.0.1:8080/healthz 2>/dev/null | sed -n 's/.*"pid":\([0-9]*\).*/\1/p')
[ -n "$OLD" ] || OLD=$(pgrep -u "$(id -u)" -f '^node dist/index.js' | head -n 1)
cd "$DIR"
NODE_ENV=production PORT=8080 CANVAS_DATA="$DATA" CANVAS_APP_DIR="$DIR" CANVAS_REPLACE_PID="${OLD:-}" setsid nohup node dist/index.js >> "$DATA/server.log" 2>&1 < /dev/null 9>&- &
NEW=$!
ok=0
for i in $(seq 1 600); do
  if [ "$(curl -fsS -m 2 http://127.0.0.1:8080/healthz 2>/dev/null | sed -n 's/.*"pid":\([0-9]*\).*/\1/p')" = "$NEW" ]; then ok=1; break; fi
  if ! kill -0 "$NEW" 2>/dev/null; then break; fi
  sleep 0.1
done
if [ "$ok" != 1 ]; then
  log "the new instance did not come up; see $DATA/server.log"
  kill "$NEW" 2>/dev/null
  # make sure something serves: the previous release, when nothing answers any more
  9>&- bash /work/start.sh
  exit 1
fi
ln -sfn "$DIR" "$REL/current.tmp" && mv -Tf "$REL/current.tmp" "$REL/current"
# keep this release and the one before it
ls -1d "$REL"/*/ 2>/dev/null | sed 's:/$::' | grep -v '/current$' | sort | head -n -2 | while read -r d; do [ "$d" != "$DIR" ] && rm -rf "$d"; done
log "instance $NEW serves $BUILD"
exit 0
