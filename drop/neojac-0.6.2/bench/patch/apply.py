import re,sys
src='/work/app/impl/core.impl.jac'
s=open(src).read()
new=open('/work/bench/patch/new_impls.jac').read()
def blocks(t):
    parts=re.split(r'(?m)^(?=impl )',t)
    out=[]
    for p in parts:
        m=re.match(r'impl (\w+)',p)
        out.append((m.group(1) if m else None,p))
    return out
old=blocks(s); nb=blocks(new)
names=[n for n,_ in old]
newmap={n:p for n,p in nb if n}
res=[]; used=set()
for n,p in old:
    if n in newmap:
        res.append(newmap[n].rstrip('\n')+'\n\n'); used.add(n)
    else: res.append(p)
out=''.join(res).rstrip('\n')+'\n'
# insert new ones not present: before create_hold-ish; just append in order
extra=[p for n,p in nb if n and n not in used]
out=out+'\n'+''.join(e.rstrip('\n')+'\n\n' for e in extra).rstrip('\n')+'\n'
open(src,'w').write(out)
print('replaced',sorted(used)); print('added',[n for n,p in nb if n and n not in used])
