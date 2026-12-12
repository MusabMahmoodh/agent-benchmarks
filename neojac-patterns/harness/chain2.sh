#!/bin/bash
P=/srv/patternperf; cd $P || exit 1; rm -f logs/CHAIN2-DONE; X="docker exec pp-box"
$X python3 /pp/harness/round2.py 5 /pp/results/round2.jsonl > logs/round2.log 2>&1
$X bash /pp/harness/one.sh > logs/one-067.log 2>&1
$X bash -c "cd /pp/diag && neojac build concat.jac -o bin/concat && for i in 1 2 3; do bin/concat; python3 concat.py; done" > logs/concat-067.log 2>&1
$X bash -c "rm -rf /pp/sample/D4*; VARIANTS='S2 S4' bash /pp/harness/build_all.sh; for r in 1 2 3; do for v in S2 S4; do python3 /pp/harness/cell.py --variant \$v --op transfer --conc 64 --n t8 --rep \$r --tag b067 --out /pp/results/batch-067.jsonl; done; done" > logs/batch-067.log 2>&1
$X bash /pp/harness/batchsize.sh > logs/batchsize-067.log 2>&1
$X bash -c "python3 -m venv /pp/kv && /pp/kv/bin/pip -q install kuzu && /pp/kv/bin/python /pp/harness/graphdb.py 10000 && /pp/kv/bin/python /pp/harness/graphdb.py 100" > logs/graphdb.log 2>&1
date -u > logs/CHAIN2-DONE
