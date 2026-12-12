import json, pathlib
from statistics import median
R=pathlib.Path(__file__).parent.parent/'results/round2'
rs=[json.loads(l) for l in open(R/'round2.jsonl')]
for n in (100,10000):
    for op in ('balance','recent','within','transfer'):
        for a in ('graph','graph-glance','graph-letgo','sqlite3'):
            g=[r for r in rs if r['arm']==a and r['accounts']==n]
            v=[r['ops'][op]['p50'] for r in g]; print(n,op,a,'runs',len(v),'p50',min(v),median(v),max(v),'p99',median(r['ops'][op]['p99'] for r in g),'ans',{r['ops'][op]['answers'] for r in g})
    for a in ('graph','graph-glance','graph-letgo','sqlite3'): print(n,a,'rss',median(r['rss_mb'] for r in rs if r['arm']==a and r['accounts']==n),'total',{r['total'] for r in rs if r['arm']==a and r['accounts']==n},'txs_ok',all(r['txs_ok'] for r in rs if r['arm']==a))
