#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:$PATH"
neojac build canvas -o dist/canvas.new --release
rm -rf dist/site.new
neojac emit-js site -o dist/site.new
rm -rf dist/site.new/.jac dist/site.new/@jac/bundle.json
find dist/site.new -name '*.map' -delete
build_id="$(tr -d '\r\n' < BUILD_ID 2>/dev/null || true)"
[ -n "$build_id" ] || build_id="dev"
printf '%s\n' "$build_id" > dist/site.new/build.txt
BID="$build_id" awk 'BEGIN { id = ENVIRON["BID"]; gsub(/&/, "\\&amp;", id); gsub(/"/, "\\&quot;", id); gsub(/</, "\\&lt;", id); gsub(/>/, "\\&gt;", id) }
    { print } /<meta charset=/ { print "<meta name=\"build-id\" content=\"" id "\">" }' dist/site.new/index.html > dist/site.new/index.html.tmp
mv dist/site.new/index.html.tmp dist/site.new/index.html
grep -q 'name="build-id"' dist/site.new/index.html
rm -rf dist/site
mv dist/site.new dist/site
mv -f dist/canvas.new dist/canvas
echo "built dist/canvas and dist/site"
