import sys,re
from collections import Counter
up,new=None,None
for f in sys.argv[1:]:
    t=open(f).read(); name=re.search(r'######## (.*)',t).group(1)
    a=t.split('## END upgraded\n')[1].split('  ## the lines once')[0].split('## END new\n')[0]; b=t.split('## END new\n')[1]
    n=lambda l: re.sub(r'rec_\d+','rec',l)
    def key(l):
        l=n(l)
        if l.startswith('  S'): return l
        h,r=l.split(': ',1); return h+': '+' '.join(sorted(re.split(r' (?=\w+=)',r)))
    A=Counter(key(l) for l in a.split('\n') if re.match('  [RS] ',l)); B=Counter(key(l) for l in b.split('\n') if re.match('  [RS] ',l))
    print('=====',name,'lines',sum(A.values()),sum(B.values()))
    for l in sorted((A-B).elements()): print('  only upgraded:',l[4:500])
    for l in sorted((B-A).elements()): print('  only new     :',l[4:500])
