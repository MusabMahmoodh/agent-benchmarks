#!/bin/bash
# dev helper: restart the built app on :8080 with a scratch data directory
pgrep -x helpdesk-linux- | xargs -r kill; sleep 0.3
cd /work/app
JAC_HELPDESK_LISTEN=0.0.0.0:8080 HELPDESK_DATA=${HELPDESK_DATA:-/tmp/hd2} setsid ./dist/helpdesk-linux-x86_64 > /tmp/app.log 2>&1 < /dev/null &
for i in $(seq 50); do curl -sf localhost:8080/healthz >/dev/null && break; sleep 0.1; done
cat /tmp/app.log
