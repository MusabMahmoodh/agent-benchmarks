#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:$PATH"
neojac build canvas -o dist/canvas.new --release
rm -rf dist/site.new
neojac emit-js site -o dist/site.new
rm -rf dist/site.new/.jac dist/site.new/@jac/bundle.json
find dist/site.new -name '*.map' -delete
rm -rf dist/site
mv dist/site.new dist/site
mv -f dist/canvas.new dist/canvas
echo "built dist/canvas and dist/site"
