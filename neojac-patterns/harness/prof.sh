#!/bin/bash
# On the host: start a built binary in pp-box with N transfers, time balance, perf it. usage: prof.sh <binary in /pp> <hist> [perf]
P=/srv/patternperf; B=$1; N=$2
docker exec pp-box bash -c "rm -rf /pp/data/prof; mkdir -p /pp/data/prof"
docker exec -d -e JAC_API_LISTEN=127.0.0.1:18990 -e JAC_API_DATA=/pp/data/prof -e JAC_TICKS_OFF=all pp-box bash -c "echo \$\$ > /pp/data/prof.pid; exec /pp/$B > /pp/logs/prof-server.log 2>&1"
cat > $P/harness/prof_client.py <<'PY'
import json,sys,time,urllib.request
from statistics import median
def c(f,**a):
    r=urllib.request.Request("http://127.0.0.1:18990/__jac/call/api/svc/"+f,json.dumps({"args":a}).encode(),{"content-type":"application/json"}); return json.loads(urllib.request.urlopen(r,timeout=600).read())["data"]
m,n=sys.argv[1],int(sys.argv[2])
if m=="seed":
    for _ in range(100):
        try: c("ping"); break
        except Exception: time.sleep(.1)
    c("setup",n=100,start=1000000)
    for i in range(0,n,10000): c("seed",first=i,count=min(10000,n-i),n=100)
    print("audit",c("audit"))
else:
    t0=time.time(); v=[]
    while time.time()-t0<n:
        t=time.perf_counter(); c("balance",aid="a7"); v.append((time.perf_counter()-t)*1000)
    print("balance ms min/median/max",*(round(x,2) for x in (min(v),median(v),max(v))),"n",len(v))
PY
docker exec pp-box python3 /pp/harness/prof_client.py seed $N
if [ "${3:-}" = perf ]; then
  pid=$(pgrep -f "^/pp/$B" | head -1)
  docker exec pp-box python3 /pp/harness/prof_client.py run 12 & sleep 1
  sudo perf record -q -F 499 -g -p $pid -o $P/logs/perf.data -- sleep 9 >/dev/null 2>&1; wait
  sudo perf report -i $P/logs/perf.data --no-children -g none --stdio 2>/dev/null | grep -v "^#" | grep . | head -45 | cut -c1-150
  sudo rm -f $P/logs/perf.data
else docker exec pp-box python3 /pp/harness/prof_client.py run 6; fi
docker exec pp-box bash -c 'kill $(cat /pp/data/prof.pid)'
