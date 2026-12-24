# Merges the rows of the three lanes by row (each against its merge base with 8dddaca0), then
# lists rows kept as compute rows whose basis lacks appendix F or P2 / the P2 output.
import re,subprocess
g=lambda *a: subprocess.run(['git',*a],capture_output=True,text=True).stdout
def rows(r,f): return {m.group(1):l for l in g('show',f'{r}:docs/write-surface-closure/{f}').split('\n') if (m:=re.match(r'\| ([A-Z]{2}-\d+) \|',l))}
P='claude/charming-noyce-71b73c'; H='8dddaca0'; res={}
for f in ('population.md','population-additions.md'):
    m=rows(H,f)
    for br in (P+'-lane-b',P+'-lane-c'):
        mb=g('merge-base',H,br).strip(); b=rows(mb,f)
        for k,l in rows(br,f).items():
            if l!=b.get(k): m[k]=l
    res.update(m)
ctx=[];other=[]
for k,l in res.items():
    i=l.rfind('裁定：第'); t=l[i:] if i>=0 else l
    if '| 由声明驱动的框架写 |' not in l: continue
    if '附录 F' in t: continue
    if 'authorize_computation_write' in t or 'TR-159 至 TR-162' in t:
        (ctx if re.search('借|交给|TR-159 至 TR-162',t) else other).append(k)
print('rows',len(res)); print('no appendix F, speaks of a context handed on:',' '.join(ctx)); print('no appendix F, other:',' '.join(other))
for k,l in res.items():
    if '参数收 `ERStorage`' in l: print('ERStorage consumers:',k,re.findall('参数收 `ERStorage`.{0,60}',l)[0])
