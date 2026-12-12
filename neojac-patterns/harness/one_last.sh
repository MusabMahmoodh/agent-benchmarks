#!/bin/bash
P=/srv/patternperf; rm -f $P/logs/ONE-DONE; until [ -f $P/logs/BATCH-DONE ]; do sleep 5; done
docker exec pp-box bash /pp/harness/one.sh > $P/logs/one.log 2>&1; echo "ONE-DONE $(date -u)" > $P/logs/ONE-DONE
