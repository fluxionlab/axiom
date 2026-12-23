# Lists the rows of the class 由声明驱动的框架写 for which b3.txt says that a write of a computation is reached (columns "stops reached", 6 on), and
# whose basis lacks P2 or appendix F. usage (repository root): reached.py
import re,subprocess
B=open('docs/write-surface-closure/evidence/cycle-54/lane-a/b3/b3.txt',encoding='utf-8').read().split('\n')
C={}
for f in ('population','population-additions'):
    for l in open(f'docs/write-surface-closure/{f}.md',encoding='utf-8'):
        m=re.match(r'\| ([A-Z]{2}-\d+) \|',l)
        if m: c=l[2:-3].split(' | '); C[m[1]]=(c[2],c[5],l[l.rfind('裁定：第'):])
for l in B:
    c=l.split('\t'); 
    if not re.match(r'[A-Z]{2}-\d+$',c[0]) or c[0] not in C: continue
    s,k,t=C[c[0]]
    if not k.startswith('由声明驱动') : continue
    if 'P2' in t and '附录 F' in t: continue
    if re.search('ComputationContext::|apply_computation_output',c[4] if len(c)>4 else ''): print(c[0],c[1],s[:80],'|',c[-1][:120])
