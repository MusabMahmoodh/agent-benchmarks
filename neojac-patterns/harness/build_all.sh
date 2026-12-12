#!/bin/bash
# In pp-box: build every sample variant (debug build, and --release into dist-release), report failures.
cd /pp/sample || exit 1
for v in ${VARIANTS:-G0 G1 G2 S0 S1 S2 S3 R1 R2}; do
  ( cd "/pp/sample/$v" || exit 1
    t=$(date +%s); neojac build api > build.log 2>&1; rc=$?
    echo "$v build rc=$rc $(( $(date +%s) - t ))s"; [ $rc = 0 ] || tail -15 build.log
    if [ "${RELEASE:-0}" = 1 ] && [ $rc = 0 ]; then
      t=$(date +%s); neojac build api -o dist-release/api-linux-x86_64 --release > build-release.log 2>&1; rc=$?
      echo "$v release rc=$rc $(( $(date +%s) - t ))s"; [ $rc = 0 ] || tail -15 build-release.log
    fi )
done
