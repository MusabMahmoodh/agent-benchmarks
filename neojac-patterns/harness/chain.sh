#!/bin/bash
# On the host, detached: corrected batching cells, the one-file deadlock repro, then the apps.
P=/srv/patternperf; rm -f $P/logs/CHAIN-DONE
docker exec -e PP_NEOJAC="0.6.6 65c0e3b8ad9b" pp-box bash -c 'VARIANTS="S3 S4" bash /pp/harness/build_all.sh; rm -rf /pp/sample/S3/.jac /pp/sample/S4/.jac; sleep 8; python3 /pp/harness/parity.py G0:call S3:call S4:call; python3 /pp/harness/matrix.py batch 3; bash /pp/harness/two.sh' > $P/logs/final.log 2>&1
python3 $P/harness/apps_run.py > $P/logs/apps.log 2>&1
echo "CHAIN-DONE $(date -u)" > $P/logs/CHAIN-DONE
