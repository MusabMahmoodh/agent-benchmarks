#!/bin/sh
for p in $(pgrep -f "next-server|next start"); do [ "$p" != "$$" ] && kill $p 2>/dev/null; done
sleep 1
/work/start.sh
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8080/healthz
