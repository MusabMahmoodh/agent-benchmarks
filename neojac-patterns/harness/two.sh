#!/bin/bash
# In pp-box: the one-file deadlock repro, one process then two, neojac and CPython, 3 runs each.
cd /pp/diag && neojac build two.jac -o bin/two || exit 1
mkdir -p /pp/data/two && cd /pp/data/two || exit 1
for i in 1 2 3; do for p in "/pp/diag/bin/two" "python3 /pp/diag/two.py"; do
  rm -f two.db*; echo "run $i one process  $p: $($p)"
  rm -f two.db*; $p > a.txt & $p > b.txt & wait; echo "run $i two processes $p: A $(cat a.txt) | B $(cat b.txt)"
done; done; rm -rf /pp/data/two; echo TWO-DONE
