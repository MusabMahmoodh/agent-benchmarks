#!/bin/bash
# On the host, detached: after the app builds, the batch and string diagnostics, then the apps.
P=/srv/patternperf; rm -f $P/logs/LAST-DONE
for i in $(seq 240); do grep -q APPS-BUILT $P/logs/apps-setup.log && break; sleep 5; done; sleep 10
docker exec pp-box bash -c 'cd /pp/diag; mkdir -p bin; neojac build batch.jac -o bin/batch && neojac build concat.jac -o bin/concat; sleep 5; for i in 1 2 3; do bin/batch; python3 batch.py; done; bin/concat; python3 concat.py; rm -f /pp/data/batch-*' > $P/logs/diag.log 2>&1
python3 $P/harness/apps_run.py > $P/logs/apps.log 2>&1
echo "LAST-DONE $(date -u)" > $P/logs/LAST-DONE
