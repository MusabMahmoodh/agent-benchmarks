#!/bin/bash
# On the host, detached: after the apps, the corrected batching variants, then the deadlock repro.
P=/srv/patternperf; rm -f $P/logs/FINAL-DONE
until [ -f $P/logs/LAST-DONE ]; do sleep 5; done
docker exec -e PP_NEOJAC="0.6.6 65c0e3b8ad9b" pp-box bash -c 'VARIANTS="S3 S4" bash /pp/harness/build_all.sh; sleep 8; python3 /pp/harness/parity.py G0:call S3:call S4:call; python3 /pp/harness/matrix.py batch 3; bash /pp/harness/two.sh' > $P/logs/final.log 2>&1
echo "FINAL-DONE $(date -u)" > $P/logs/FINAL-DONE
