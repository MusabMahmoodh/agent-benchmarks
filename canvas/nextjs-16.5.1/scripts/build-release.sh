#!/bin/bash
# Builds the sources in /work/app into a new directory /work/app/releases/<name> and prints that directory.
# The running instance is not touched: it serves from its own release directory until it is replaced.
set -euo pipefail
APP=/work/app
REL="$APP/releases"
mkdir -p "$REL" "$APP/data"
cd "$APP"
if [ ! -x node_modules/.bin/next ] || [ ! -x node_modules/.bin/tsc ]; then npm ci >&2 || npm install >&2; fi
[ -s BUILD_ID ] || echo "dev" > BUILD_ID
DIR="$REL/$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$DIR"
cp -a app components lib server next.config.ts tsconfig.json tsconfig.server.json package.json next-env.d.ts BUILD_ID "$DIR/"
cd "$DIR"
export NEXT_TELEMETRY_DISABLED=1
if ! { "$APP/node_modules/.bin/next" build && "$APP/node_modules/.bin/tsc" -p tsconfig.server.json; } >&2; then
  echo "the build failed; the running instance was left as it is" >&2
  cd "$APP"; rm -rf "$DIR"; exit 1
fi
rm -rf "$DIR/.next/cache"
echo "$DIR"
