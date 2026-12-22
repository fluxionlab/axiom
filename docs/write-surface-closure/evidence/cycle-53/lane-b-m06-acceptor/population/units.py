import json,re
from collections import defaultdict,Counter
S=sorted(set(map(tuple,json.load(open('pop/sites.json')))))
def top(path,line):
    L=open('popt/'+path).read().split('\n')
    for i in range(line-1,-1,-1):
        if re.match(r'^(async |pub |priv )*(test|fn|let|const)\b',L[i]):
            j=i; s=L[i]
            m=re.search(r'test\s+"([^"]*)"',s) or re.search(r'fn(?:\[[^\]]*\])?\s+([\w:]+)',s)
            return i+1,(m.group(1) if m else s)
    return 0,'?'
# receiver kind via the type of the closure param: ask by name then print
U=defaultdict(list)
for p,l,n in S:
    U[(p,)+top(p,l)].append((l,n))
for k,v in sorted(U.items()):
    rec=Counter()
    L=open('popt/'+k[0]).read().split('\n')
    for l,n in v:
        m=re.search(r'([\w.]+)\s*\.\s*zzq_'+n,L[l-1]); 
        r=m.group(1) if m else ('?'+L[l-2].strip()[-20:])
        rec[r+'.'+n]+=1
    print(k[0][4:],k[1],repr(k[2][:70]),dict(rec))
print(len(U),len(S))
