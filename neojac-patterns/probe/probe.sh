#!/usr/bin/env bash
# Ledger probe on the pinned neojac: lost updates, crash safety, throughput vs accounts in memory. Runs on the rig.
set -u
P=/srv/ledgerbench/probe; cd "$P/ledgerapp" || exit 1
BIN=$P/ledgerapp/dist/api-linux-x86_64; PORT=18441; URL=http://127.0.0.1:$PORT
call() { curl -s -m 60 -X POST "$URL/__jac/call/api/bank/$1" -H 'content-type: application/json' -d "{\"args\":$2}"; }
up() { JAC_API_LISTEN=127.0.0.1:$PORT JAC_API_DATA=$P/data "$BIN" >> "$P/app.log" 2>&1 & APP=$!; for _ in $(seq 50); do call ping '{}' >/dev/null 2>&1 && return 0; sleep 0.2; done; echo "no start"; return 1; }
down() { kill "$APP" 2>/dev/null; wait "$APP" 2>/dev/null; }
drive() { docker run --rm --network host -v "$P:/opt/canvas/probe" --name ledgerprobe-drive canvasbench:1 node /opt/canvas/probe/drive.mjs "$URL" "$@"; }
fresh() { rm -rf "$P/data"; up; }
scen() {  # name accounts hot locked pause n conc
  local name=$1 acc=$2 hot=$3 lk=$4 pa=$5 n=$6 conc=$7
  fresh || return; call setup "{\"n\":$acc,\"start\":1000}" >/dev/null
  local res; res=$(drive "$n" "$conc" "$acc" "$hot" "$lk" "$pa" /opt/canvas/probe/ack.$name)
  echo "$name drive=$res audit=$(call audit '{}') expect_total=$((acc*1000)) acked=$(wc -l < $P/ack.$name)"
  down
}
crash() {  # name accounts hot locked pause conc after_s
  local name=$1 acc=$2 hot=$3 lk=$4 pa=$5 conc=$6 after=$7
  fresh || return; call setup "{\"n\":$acc,\"start\":1000}" >/dev/null
  drive 1000000 "$conc" "$acc" "$hot" "$lk" "$pa" /opt/canvas/probe/ack.$name > "$P/crash.$name.out" &
  local D=$!; sleep "$after"; kill -9 "$APP"; sleep 1; docker kill -s TERM ledgerprobe-drive >/dev/null 2>&1; wait $D
  up || return
  echo "$name drive=$(tail -1 $P/crash.$name.out) audit_after_restart=$(call audit '{}') expect_total=$((acc*1000)) acked=$(wc -l < $P/ack.$name)"
  down
}
scen A_plain 100 10 0 0 5000 64
scen B_pause 100 10 0 0.002 3000 64
scen C_locked 100 10 1 0.002 1000 64
scen D_plain_10k 10000 10 0 0 3000 64
crash E_crash_plain 100 10 0 0 64 4
crash F_crash_pause 100 10 0 0.002 64 4
crash G_crash_locked 100 10 1 0 64 4
