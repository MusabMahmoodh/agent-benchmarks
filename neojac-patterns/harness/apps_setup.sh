#!/bin/bash
# On the host: extract the archived benchmark apps into patternperf/apps and build them on this install.
set -u
P=/srv/patternperf; mkdir -p "$P/apps"; cd "$P/apps" || exit 1
ex() { mkdir -p "$1" && tar xzf "$2" -C "$1" && chmod -R a+rwX "$1"; }
ex l1 /srv/ledgerbench/runs/l-n1/L1/source.tgz
ex l3 /srv/ledgerbench/runs/l-n1/L3/source.tgz
ex canvas /srv/canvasbench/runs/c-n1/L3/source.tgz
ex drop /srv/dropbench/runs/d-n1/L3/source.tgz
for a in l1 l3 canvas drop; do head -c 24 /dev/urandom | base64 | tr -d '/+=\n' > "$a/ADMIN_TOKEN"; done
b() {  # name command
  docker rm -f pp-app >/dev/null 2>&1
  docker run -d --name pp-app --init --cpus 6 --memory 8g --ulimit nofile=65536:65536 -u agent -e HOME=/pp/nj -e NEOJAC_CACHE_DIR=/pp/cache \
    -e PATH=/pp/nj/.local/bin:/usr/local/bin:/usr/bin:/bin -v "$P:/pp" -v "$P/apps/$1:/work" ledgerbench:1 sleep infinity >/dev/null
  t=$(date +%s); docker exec -w /work/app pp-app bash -c "$2" > "$P/logs/build-$1.log" 2>&1; echo "$1 build rc=$? $(( $(date +%s)-t ))s"; tail -8 "$P/logs/build-$1.log"; ls -la "$P/apps/$1/app/dist" 2>&1 | tail -4
}
b l1 "neojac build ledger"; b l3 "neojac build ledger"; b canvas "bash build.sh"; b drop "neojac build drop --release"
docker rm -f pp-app >/dev/null 2>&1
echo "APPS-BUILT"; df -h / | tail -1
