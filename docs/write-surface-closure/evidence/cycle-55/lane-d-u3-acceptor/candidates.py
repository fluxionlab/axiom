# Rows classed as framework writes driven by declarations or kernel cross-package pipes, at the
# starting commit, that lack one of the four things D-19 asks for; lanes B and C's rows left out.
import re,subprocess,sys
rev=sys.argv[1] if len(sys.argv)>1 else 'f779d767'
g=lambda *a: subprocess.run(['git',*a],capture_output=True,text=True).stdout
other={'SC-002','SC-006','SC-012','OV-005','AD-009','HX-076','TR-072'}|{'HX-%03d'%i for i in [*range(66,71),*range(232,286)]}
n=0
for f in ('population.md','population-additions.md'):
    for l in g('show',f'{rev}:docs/write-surface-closure/{f}').split('\n'):
        if not (m:=re.match(r'\| ([A-Z]{2}-\d+) \| ',l)) or m.group(1) in other: continue
        if '| 由声明驱动的框架写 |' in l: c='D'
        elif '| 内核跨包管道 |' in l: c='K'
        else: continue
        n+=1
        i=l.rfind('裁定：第'); t=l[i:] if i>=0 else l
        has=[k for k,p in (('P1',r'P1 的输出|p1\.txt|b3\.txt|GUARDED|P1 '),('owner','属主'),('P2',r'P2|p2-'),('F','附录 F')) if re.search(p,t)]
        miss=[k for k in ('P1','owner','P2','F') if k not in has]
        if miss: print(m.group(1),c,'lacks',','.join(miss))
print('rows',n)
