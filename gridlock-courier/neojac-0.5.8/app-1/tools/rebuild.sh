#!/bin/sh
set -e
export PATH=$HOME/.local/bin:$PATH
cd /work/app
neojac fmt . >/dev/null
neojac check web
neojac build web --release 2>&1 | tail -3
if [ -f logs/server.pid ]; then kill $(cat logs/server.pid) 2>/dev/null || true; sleep 0.5; fi
/work/start.sh
