# Lists the rows of the class 由声明驱动的框架写 (lanes B and C merged in by row) by what their basis says: P2 and appendix F, one of them, or neither;
# "rule" marks those that name authorize_computation_write or the write methods. Wider than lane-d-u2-acceptor/scan.py, which lists the rows without appendix F that
# also name the rule. usage (repository root): scan.py [REV | W], W being the working tree.
import re,subprocess,sys
g=lambda *a: subprocess.run(['git',*a],capture_output=True,text=True).stdout
def rows(r,f):
    t=g('show',f'{r}:docs/write-surface-closure/{f}') if r else open('docs/write-surface-closure/'+f,encoding='utf-8').read()
    return {m.group(1):l for l in t.split('\n') if (m:=re.match(r'\| ([A-Z]{2}-\d+) \|',l))}
P='claude/charming-noyce-71b73c'; H=sys.argv[1] if len(sys.argv)>1 else 'HEAD'; H='' if H=='W' else H
base='HEAD' if not H else H
res={};own=set()
for f in ('population.md','population-additions.md'):
    m=rows(H,f); own|=set(m)
    for br in (P+'-lane-b',P+'-lane-c'):
        mb=g('merge-base',base,br).strip(); b=rows(mb,f)
        for k,l in rows(br,f).items():
            if l!=b.get(k):
                if k in m and H=='' and m[k]!=b.get(k): continue
                m[k]=l
    res.update(m)
from collections import defaultdict
o=defaultdict(list)
for k,l in res.items():
    c=l[2:].split(' | ')
    if not c[5].startswith('由声明驱动的框架写'): continue
    i=l.rfind('裁定：第'); t=l[i:] if i>=0 else 'UNADJ'
    if t=='UNADJ': o['unadjudicated'].append(k); continue
    p=bool(re.search('P2|p2-probes|p2-run',t)); f='附录 F' in t
    if p and f: o['both'].append(k)
    else: o[('P2 only' if p else 'F only' if f else 'neither')+(' rule' if 'authorize_computation_write' in t or 'TR-159 至 TR-162' in t else ' norule')+('' if k in own else ' NOTHERE')].append(k)
for a,b in o.items(): print(a,len(b),' '.join(b))
