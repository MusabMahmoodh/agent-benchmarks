#!/bin/bash
# Starts one instance of Drop in the background and returns.
export PATH="$HOME/.local/bin:$PATH"
PORT="${PORT:-8080}"
APP=/work/app
BIN_DIR="$APP/dist"
cd "$APP" || exit 1
find_bin() {
  if [ -x "$BIN_DIR/drop-linux-x86_64/drop" ]; then echo "$BIN_DIR/drop-linux-x86_64/drop";
  elif [ -f "$BIN_DIR/drop-linux-x86_64" ] && [ -x "$BIN_DIR/drop-linux-x86_64" ]; then echo "$BIN_DIR/drop-linux-x86_64";
  fi
}
BIN="$(find_bin)"
if [ -z "$BIN" ]; then
  neojac build drop --release >/dev/null 2>&1
  BIN="$(find_bin)"
fi
[ -n "$BIN" ] || { echo "drop is not built: run 'neojac build drop --release' in $APP" >&2; exit 1; }
export DROP_DATA="${DROP_DATA:-$APP/data}"
mkdir -p "$DROP_DATA/jac/$PORT" "$APP/logs"
# start.sh never starts a second instance on a port that is served already.
if [ -n "$(ss -ltnH "sport = :$PORT" 2>/dev/null)" ]; then exit 0; fi
# An instance is three processes in one process group. Two serve PORT, which they share
# (SO_REUSEPORT): the app's own keep-alive HTTP server takes PORT, and each one's framework listener
# (pages) is private. The third, the helper, is private too: it builds large seat maps and
# checkpoints the database, so that neither ever makes the serving processes wait. The second
# serving process and the helper end when the first one does. DROP_FRONTS=1 runs one serving process.
if [ "$PORT" -le 45535 ]; then INNER=$((PORT + 20000)); else INNER=$((PORT - 20000)); fi
if [ "$PORT" -le 35535 ]; then INNER2=$((PORT + 22500)); HELPER=$((PORT + 25000)); HINNER=$((PORT + 30000)); else INNER2=$((PORT - 22500)); HELPER=$((PORT - 25000)); HINNER=$((PORT - 30000)); fi
mkdir -p "$DROP_DATA/jac/$PORT-helper" "$DROP_DATA/jac/$PORT-2"
export DROP_PORT="$PORT"
export DROP_INNER_PORT="$INNER"
export DROP_HELPER_PORT="$HELPER"
export JAC_DROP_LISTEN="127.0.0.1:$INNER"
export JAC_DROP_DATA="$DROP_DATA/jac/$PORT"
export BIN HELPER HINNER INNER2
export DROP_FRONTS="${DROP_FRONTS:-2}"
# Each process holds thousands of sockets at once (buyers, and one per payment in flight).
ulimit -n 65536 2>/dev/null || ulimit -n "$(ulimit -Hn)" 2>/dev/null
nohup setsid bash -c '
  DROP_ROLE=helper DROP_BIND=127.0.0.1 DROP_PORT="$HELPER" DROP_INNER_PORT="$HINNER" DROP_HELPER_PORT= \
    JAC_DROP_LISTEN="127.0.0.1:$HINNER" JAC_DROP_DATA="$DROP_DATA/jac/$DROP_PORT-helper" "$BIN" &
  if [ "$DROP_FRONTS" -ge 2 ]; then
    DROP_ROLE=second DROP_INNER_PORT="$INNER2" JAC_DROP_LISTEN="127.0.0.1:$INNER2" \
      JAC_DROP_DATA="$DROP_DATA/jac/$DROP_PORT-2" "$BIN" &
  fi
  exec "$BIN"' >>"$APP/logs/drop-$PORT.log" 2>&1 </dev/null &
exit 0
