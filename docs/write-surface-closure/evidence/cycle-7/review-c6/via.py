import sys,collections,re
D=sys.argv[1]; root=sys.argv[2]
down=collections.defaultdict(set); name={}; vis={}
for l in open(D+'/all-edges2.tsv'):
    f=l.rstrip('\n').split('\t')
    down[f[2]].add(f[0]); name[f[2]]=f[3]; name.setdefault(f[0],f[1]); vis[f[2]]=f[4]
seeds=set()
for l in open(D+'/all-seeds.tsv'):
    p,ln,n=l.rstrip('\n').split('\t'); k=p+':'+ln; seeds.add(k); name.setdefault(k,n)
def isctx(k): return name.get(k,'').startswith('ComputationContext::')
rows=[k for k,n in name.items() if n.startswith('impl @runtime.ComputationHandle for')]
res=collections.Counter()
for r in sorted(rows):
    # can we reach a seed without passing through a ComputationContext:: node?
    st=[r]; seen={r}; bypass=[]
    while st:
        x=st.pop()
        if x!=r and isctx(x): continue
        if x in seeds: bypass.append(name[x]); 
        for c in down.get(x,()):
            if c not in seen: seen.add(c); st.append(c)
    ctxs=sorted({name[x] for x in seen if isctx(x)})
    tag='VIA-CTX-ONLY' if not bypass else 'BYPASS'
    res[tag]+=1
    print(tag, name[r], '| ctx:', ','.join(c.split('::')[1] for c in ctxs), '| bypass seeds:', ','.join(sorted(set(bypass)))[:200])
print(res)
