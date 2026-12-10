#!/bin/bash
# samples haproxy server status and healthz latency per replica once a second
t0=$(date +%s)
while true; do
  now=$(( $(date +%s) - t0 ))
  st=$(echo "show stat" | socat stdio /tmp/drop-haproxy.sock 2>/dev/null | awk -F, '$1=="b" && $2 ~ /^r/ {printf "%s:%s:cur=%s:q=%s ", $2, $18, $5, $3}')
  hz=""
  for p in 8081 8082 8083; do hz="$hz $p=$(curl -s -o /dev/null -m 5 -w '%{time_total}' http://127.0.0.1:$p/healthz)"; done
  echo "t=$now $st |$hz"
  sleep 1
done
