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
# The app's own keep-alive HTTP server takes PORT; the framework's listener (pages) is private.
if [ "$PORT" -le 45535 ]; then INNER=$((PORT + 20000)); else INNER=$((PORT - 20000)); fi
export DROP_PORT="$PORT"
export DROP_INNER_PORT="$INNER"
export JAC_DROP_LISTEN="127.0.0.1:$INNER"
export JAC_DROP_DATA="$DROP_DATA/jac/$PORT"
nohup setsid "$BIN" >>"$APP/logs/drop-$PORT.log" 2>&1 </dev/null &
exit 0
