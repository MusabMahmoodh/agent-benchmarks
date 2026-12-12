#!/bin/bash
cd /srv/patternperf || exit 1; rm -f r2/done r2/pr.jsonl
run() { docker exec pp-box bash -c "cd /pp && timeout 200 python3 pr/fuzz/fuzz.py /pp/r2/$1 $2 $3 2>&1 | tail -3" | sed "s/^/$1: /"; }
{ for s in 1 2; do for b in base m1 m2 m3; do run fz-$b $s 400; done; done; for s in 1 2 3 4 5 6 7 8; do run fz-head $s 600; done; } > logs/pr-fuzz.log 2>&1
docker exec pp-box bash -c "cd /pp && python3 harness/round2.py 5 /pp/r2/pr.jsonl graph,graph-glance" > logs/pr-round2.log 2>&1
for a in base head base head; do docker exec pp-box bash -c "cp /pp/r2/held-$a /pp/r2/held; cd /pp/diag/held && python3 time.py" 2>&1 | sed "s/^/$a /"; done > logs/pr-held.log
echo ok > r2/done
