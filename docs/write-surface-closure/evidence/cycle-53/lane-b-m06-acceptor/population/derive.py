import json,re,subprocess,sys
from collections import defaultdict,OrderedDict
root=sys.argv[1]
sites=[]
names=r'(create_facts_batch|create_fact|update_fact|delete_fact|create_relation|update_relation|delete_relation|run_in_storage_transaction)'
unk=[]
for rnd in range(1,12):
    p=subprocess.run(['moon','check','--target','native','--output-json'],cwd=root,capture_output=True,text=True)
    errs=[]
    for l in p.stdout.splitlines():
        try:d=json.loads(l)
        except: continue
        if d.get('level')=='error': errs.append(d)
    print('round',rnd,'errors',len(errs),p.stderr.strip().splitlines()[-2:])
    todo=defaultdict(set);other=[]
    for d in errs:
        m=re.search(r"has no (?:method|field|property|label).*?"+names,d['message'].replace('\n',' ')) or re.search(names,d['message'])
        if not m: other.append(d);continue
        a,b=d['loc'].split('-');l,c=map(int,a.split(':'));el,ec=map(int,b.split(':'))
        todo[d['path']].add((l,c,el,ec,m.group(1)))
    n=0
    for path,ps in todo.items():
        L=open(path).read().split('\n')
        for (l,c,el,ec,nm) in sorted(ps,reverse=True):
            # find .name( from l..el
            done=False
            for i in range(el-1,l-2,-1):
                s=L[i]; hi=ec if i==el-1 else len(s)+1
                k=[x.start() for x in re.finditer(r'(?<![A-Za-z_])'+nm+r'\(?',s) if x.start()<hi]
                if k:
                    j=k[-1]; L[i]=s[:j]+'zzq_'+s[j:]; done=True
                    sites.append((path[len(root)+1:],i+1,nm)); n+=1;break
            if not done: unk.append((path,l,c,nm))
        open(path,'w').write('\n'.join(L))
    if other: print(' other',len(other),[ (o['path'][-50:],o['loc'],o['message'][:150]) for o in other[:6]])
    if n==0: break
print('unk',unk); print('sites',len(sites))
json.dump(sites,open('pop/sites.json','w'))
