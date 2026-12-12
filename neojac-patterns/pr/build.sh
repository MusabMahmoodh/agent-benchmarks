#!/bin/bash
# On the host: base = the release's own stdjac; head = the branch's; m1..m3 = head with one guard removed.
cd /srv/patternperf || exit 1; mkdir -p r2; rm -f logs/pr-build-*
docker exec pp-box bash -c 'cd /pp/pr/fuzz && neojac check svc.jac' 2>&1 | tail -15
C=$(ls -d nj/.cache/neojac/carried/*/rt/stdjac | head -1)
for t in head m1 m2 m3; do rm -rf carried-$t; mkdir -p carried-$t/rt; cp -r $C carried-$t/rt/stdjac; cp pr-src/stdjac/graph.jac carried-$t/rt/stdjac/; cp pr-src/stdjac/impl/graph.impl.jac carried-$t/rt/stdjac/impl/; done
python3 - <<'PY'
import re
def edit(t, old, new):
    p = f"/srv/patternperf/carried-{t}/rt/stdjac/impl/graph.impl.jac"; s = open(p).read(); assert s.count(old) == 1, (t, s.count(old)); open(p, "w").write(s.replace(old, new))
edit("m1", "    _kept[id] = data;\n    if id in _values {\n        del _values[id];\n    }\n", "    _kept[id] = data;\n")
edit("m2", "if was is None or was[-1] != _grants.get(nid) {", "if was is None {")
edit("m3", "        if still_held(_nodes[nid], were) {\n            continue;", "        if len(were) >= 0 {\n            continue;")
PY
b() { docker exec ${3:+-e NEOJAC_CARRIED=/pp/$3} pp-box bash -c "cd /pp/$2 && neojac build api -o /pp/r2/$1" > logs/pr-build-$1.log 2>&1; echo "$1 rc=$?"; }
b fz-base pr/fuzz; b fz-head pr/fuzz carried-head
grep -hE "error|E[0-9]{4}" -A6 logs/pr-build-fz-*.log | head -50
for m in m1 m2 m3; do b fz-$m pr/fuzz carried-$m; done
b r2-now round2/GR; b r2-glance round2/GR carried-head; b held-base diag/held; b held-head diag/held carried-head; b r2-sql round2/SQ
docker exec -e NEOJAC_CARRIED= pp-box bash -c "cd /pp/repo && cp /pp/pr-src/stdjac/graph.jac stdjac/ && cp /pp/pr-src/stdjac/impl/graph.impl.jac stdjac/impl/ && neojac fmt --fix --check stdjac && cd stdjac && neojac check graph.jac"; echo fmtcheck=$?
