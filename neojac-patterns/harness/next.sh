#!/bin/bash
# In pp-box, detached, after the matrix: follow-up builds, stall diagnosis, extra cells, micro tests.
export PP_NEOJAC="0.6.6 65c0e3b8ad9b"; L=/pp/logs; rm -f $L/NEXT-DONE
until [ -f $L/ALL-DONE ]; do sleep 5; done
{ VARIANTS=S4 bash /pp/harness/build_all.sh
for t in T2 T5; do (cd /pp/diag/$t && neojac build api > build.log 2>&1; echo "$t rc=$?"); done
cd /pp/diag && neojac run sync.jac
cd /pp/micro && neojac build micro.jac -o micro-build > $L/micro-build.log 2>&1; echo "micro rc=$?"; neojac build micro.jac -o micro-release --release >> $L/micro-build.log 2>&1; echo "micro release rc=$?"
sleep 10; } > $L/next.log 2>&1
python3 /pp/harness/parity.py G0:call S4:call >> $L/next.log 2>&1
for x in "S0 /pp/sample/S0" "T60 /pp/sample/S1" "T5 /pp/diag/T5" "T2 /pp/diag/T2"; do set -- $x; python3 /pp/harness/stall.py $1 $2/dist/api-linux-x86_64 15 >> $L/stall.log 2>&1; done
python3 /pp/harness/matrix.py extra 3 >> $L/matrix.log 2>&1
for i in 1 2 3; do (cd /pp/micro; ./micro-build; echo ---; ./micro-release; echo ---; python3 micro.py) > /pp/results/micro-$i.txt 2>&1; done
echo "NEXT-DONE $(date -u)" > $L/NEXT-DONE
