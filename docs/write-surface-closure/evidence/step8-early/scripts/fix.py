# upward closure over every reference (compiler probe closure.py) plus trait-dispatch edges, to a fixpoint. usage: fix.py <S.tsv> <edges-out>
import sys,subprocess,collections,os
S,out=sys.argv[1:3]; X=os.path.dirname(os.path.abspath(__file__))
C='docs/write-surface-closure/evidence/cycle-6/derive/closure.py'
impl=collections.defaultdict(list); sites=collections.defaultdict(list)
for l in open(X+'/dispatch/impls.tsv'):
    t,m,at,name,ty,kind=l.rstrip('\n').split('\t')
    if kind=='src': impl[at].append((t,m,name))
for l in open(X+'/dispatch/sites.tsv'):
    f=l.rstrip('\n').split('\t')
    if f[8]=='src': sites[(f[1],f[2])].append((f[4],f[5],f[0]))
seen={}; edges=set()
new=[tuple(l.rstrip('\n').split('\t')[:3]) for l in open(S)]
new=[(p+':'+n,nm) for p,n,nm in new]; r=0
while new:
    r+=1
    for k,n in new: seen.setdefault(k,n)
    sf=X+'/tmp/seeds.tsv'
    with open(sf,'w') as o:
        for k,n in new:
            p,l=k.split(':'); o.write(f'{p}\t{l}\t{n}\n')
    res=subprocess.run(['python3','-B',C,'HEAD',sf,'all','src/'],capture_output=True,text=True)
    if res.stderr.strip(): print(res.stderr.strip()[:500])
    fr=set(k for k,_ in new)
    for l in res.stdout.split('\n'):
        if not l: continue
        f=l.split('\t'); edges.add((f[0],f[2],f[6],'call'))
        if f[2] not in seen: seen[f[2]]=f[3]
        fr.add(f[2])
    nxt={}
    for k in list(seen):
        for t,m,name in impl.get(k,()):
            for ek,en,site in sites[(t,m)]:
                edges.add((k,ek,site,f'dispatch {t}::{m}'))
                if ek not in seen: nxt[ek]=en
    new=sorted(nxt.items()); print('round',r,'seen',len(seen),'new by dispatch',len(new))
with open(out,'w') as o:
    for a,b,s,k in sorted(edges): o.write('\t'.join([a,seen.get(a,'?'),b,seen.get(b,'?'),s,k])+'\n')
print('declarations',len(seen),'edges',len(edges))
