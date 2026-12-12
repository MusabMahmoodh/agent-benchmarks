#!/bin/bash
# In pp-box: 8 threads, one process, 10 s: neojac, neojac with a Lock around the transaction, CPython; 5 runs each.
cd /pp/diag && neojac build one.jac -o bin/one && neojac build one_lock.jac -o bin/one_lock || exit 1
mkdir -p /pp/data/one && cd /pp/data/one || exit 1; sleep 5
for i in 1 2 3 4 5; do for p in "/pp/diag/bin/one" "/pp/diag/bin/one_lock" "python3 /pp/diag/one.py"; do rm -f one.db*; echo "run $i $p: $($p 2>&1 | tail -1)"; done; done; rm -rf /pp/data/one; echo ONE-DONE
