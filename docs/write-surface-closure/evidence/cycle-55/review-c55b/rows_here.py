#!/usr/bin/env python3
# The rows of population.md and population-additions.md of the checked-out tree, or of a commit, as JSON.
# usage (repository root): rows_here.py <out.json> [<commit>]
import json,re,subprocess,sys
D='docs/write-surface-closure/';T={}
for f in('population.md','population-additions.md'):
    s=subprocess.run(['git','show',f'{sys.argv[2]}:{D}{f}'],capture_output=True,text=True,check=True).stdout if len(sys.argv)>2 else open(D+f,encoding='utf-8').read()
    for l in s.split('\n'):
        if re.match(r'\| [A-Z]{2}-\d+ \|',l):
            c=l[2:].rstrip(' |').split(' | ')
            if len(c)<7: continue          # appendix H has the id in backquotes; a row without a class has no basis
            assert c[0] not in T,c[0]
            T[c[0]]=dict(file=f,id=c[0],origin=c[1],sym=c[2],pos=c[3],reach=c[4],cls=c[5],basis=' | '.join(c[6:]))
json.dump(T,open(sys.argv[1],'w',encoding='utf-8'),ensure_ascii=False)
print('rows',len(T),'unclassified',[k for k,t in T.items() if t['cls']=='未归类'])
