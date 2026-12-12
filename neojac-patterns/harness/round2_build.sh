#!/bin/bash
# On the host: build the four arms. The two trials differ from "now" only in the stdjac they are built with.
cd /srv/patternperf || exit 1; mkdir -p r2
C=$(ls -d nj/.cache/neojac/carried/*/rt/stdjac | head -1)
for t in glance letgo; do rm -rf carried-$t; mkdir -p carried-$t/rt; cp -r $C carried-$t/rt/stdjac; cp fix/stdjac-$t/graph.jac carried-$t/rt/stdjac/; cp fix/stdjac-$t/impl/graph.impl.jac carried-$t/rt/stdjac/impl/; done
b() { docker exec ${3:+-e NEOJAC_CARRIED=/pp/$3} pp-box bash -c "cd /pp/round2/$2 && neojac build api -o /pp/r2/$1" > logs/r2-build-$1.log 2>&1; echo "$1 rc=$?"; }
b r2-now GR; b r2-glance GR carried-glance; b r2-letgo GR carried-letgo; b r2-sql SQ
grep -hE "error|E[0-9]{4}" logs/r2-build-*.log | head
