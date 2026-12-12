#!/bin/bash
# In pp-box: S4 with a batch-size counter (D4), and with a 3 ms wait before collecting the batch (D4W); 64 clients, 3 runs.
for d in D4 D4W; do mkdir -p /pp/sample/$d; cp /pp/diag/$d/*.jac /pp/sample/$d/; done
VARIANTS="D4 D4W" bash /pp/harness/build_all.sh; sleep 10
for r in 1 2 3; do for d in D4 D4W; do : > /pp/logs/server.log
python3 /pp/harness/cell.py --variant $d --op transfer --conc 64 --n t8 --rep $r --tag batchsize --out /pp/results/batchsize-067.jsonl | grep -o '"rps": [0-9.]*\|STOP.*'
echo "$d rep $r $(grep -a BATCH /pp/logs/server.log | tail -4 | tr '\n' ';')"; done; done; echo BATCHSIZE-DONE
