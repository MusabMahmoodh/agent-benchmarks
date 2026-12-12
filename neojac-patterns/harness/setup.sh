#!/bin/bash
# On the host: private neojac install + cache under /srv/patternperf, one measurement container pp-box.
set -u
P=/srv/patternperf; VER=${VER:-0.6.6}
mkdir -p "$P"/{nj,cache,data,logs,results} || exit 1
docker rm -f pp-box >/dev/null 2>&1
docker run -d --name pp-box --hostname pp --init --cpus 6 --memory 8g --shm-size 1g --ulimit nofile=65536:65536 \
  -u agent -e HOME=/pp/nj -e NEOJAC_CACHE_DIR=/pp/cache -e PATH=/pp/nj/.local/bin:/usr/local/bin:/usr/bin:/bin \
  -v "$P:/pp" ledgerbench:1 sleep infinity >/dev/null || exit 1
docker exec pp-box bash -c "curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v$VER/install.sh | bash -s -- --version $VER" > "$P/logs/install.log" 2>&1 || { tail -5 "$P/logs/install.log"; exit 1; }
docker exec pp-box bash -c 'which neojac; neojac --version' 2>&1 | tee "$P/logs/version.txt"
