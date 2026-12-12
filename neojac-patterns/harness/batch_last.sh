#!/bin/bash
# On the host, detached: the corrected batching cells after the chain.
P=/srv/patternperf; rm -f $P/logs/BATCH-DONE $P/results/batch.jsonl
until [ -f $P/logs/CHAIN-DONE ]; do sleep 5; done
docker exec -e PP_NEOJAC="0.6.6 65c0e3b8ad9b" pp-box python3 /pp/harness/matrix.py batch 3 > $P/logs/batch.log 2>&1
echo "BATCH-DONE $(date -u)" > $P/logs/BATCH-DONE
