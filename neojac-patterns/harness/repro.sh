#!/bin/bash
# In pp-box: the Ledger probe app, 100 accounts, 1,500 transfers sent, 8 and 64 in flight, 3 runs each.
cd /pp/probe/ledgerapp || exit 1; neojac build api > /pp/logs/probe-build.log 2>&1 || { tail -5 /pp/logs/probe-build.log; exit 1; }
cp /pp/probe/drive.mjs /pp/harness/probe-drive.mjs; U=http://127.0.0.1:18441
call() { curl -s -m 120 -X POST "$U/__jac/call/api/bank/$1" -H "content-type: application/json" -d "{\"args\":$2}"; }
for rep in 1 2 3; do for conc in 8 64; do
  rm -rf /pp/data/probe; JAC_API_LISTEN=127.0.0.1:18441 JAC_API_DATA=/pp/data/probe dist/api-linux-x86_64 >> /pp/logs/probe.log 2>&1 & A=$!
  for _ in $(seq 100); do call ping "{}" >/dev/null && break; sleep 0.1; done
  call setup '{"n":100,"start":1000}' >/dev/null
  echo "rep=$rep conc=$conc $(node /pp/harness/probe-drive.mjs $U 1500 $conc 100 10 0 0 /pp/logs/ack) $(call audit '{}')"
  kill $A; wait $A 2>/dev/null
done; done
