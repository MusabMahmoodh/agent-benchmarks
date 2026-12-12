import json, pathlib
from statistics import median
c={}
for l in open(pathlib.Path(__file__).parent.parent/'results/apps.jsonl'):
    r=json.loads(l); c.setdefault((r['arm'],r['job'],r['conc']),[]).append(r)
print(sum(map(len,c.values())),'runs',len(c),'cells')
for k,v in c.items():
    g=[r['drive'] for r in v if 'drive' in r]
    print(*k,'n',len(g),'rps',*([round(f([d['rps'] for d in g])) for f in (min,median,max)] if g else ['none']),'p99',g and median(d['p99'] for d in g),'max',g and max(d['max'] for d in g),'err',sum(d['err']+d.get('other',0) for d in g),'pss',median(r.get('pss_mb',0) for r in v),'procs',{r.get('procs') for r in v},[r['error'][:150] for r in v if 'error' in r][:1], g and g[0].get('by_status'))
