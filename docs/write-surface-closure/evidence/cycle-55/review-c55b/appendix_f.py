#!/usr/bin/env python3
# Appendix F of population.md against another tree: the derived reach column, computed from that tree's tables, compared with
# the column in the file; and the storage write methods of the tree that have no row. usage: appendix_f.py <tables dir> <population.md> <mbti of storage>
import re,sys,collections
T,P,M=sys.argv[1:4]
rd=lambda f:[l.rstrip('\n').split('\t') for l in open(f'{T}/{f}',encoding='utf-8') if l.strip()]
down=collections.defaultdict(set);name={}
for f in('storage-edges.tsv','writeset-edges.tsv'):
    for e in rd(f):
        name[e[0]]=e[1];name[e[2]]=e[3]
        if e[2].startswith('src/storage/'): down[e[2]].add(e[0])
seed={f'{a}:{b}':c.replace('ERStorage::','') for f in('storage-seeds.tsv','writeset-seeds.tsv') for a,b,c in(x[:3] for x in rd(f))}
for k,v in seed.items(): name.setdefault(k,'ERStorage::'+v)
loc=collections.defaultdict(list)
for k,v in name.items():
    if k.startswith('src/storage/'): loc[v].append(k)
def reach(l):
    st,seen=[l],{l}
    while st:
        for y in down.get(st.pop(),()):
            if y not in seen: seen.add(y);st.append(y)
    return sorted({seed[s] for s in seen if s in seed})
S2={'insert_entity_row_in_tx':'ERStorage::create_in_tx','insert_entity_rows_in_tx':'ERStorage::create_batch_in_tx','insert_relation_link_in_tx':'ERStorage::create_relation_in_tx','upsert_entity_row_by_key_in_tx':'ERStorage::upsert_by_key_in_tx','ensure_entity_row_by_key_in_tx':'ERStorage::ensure_record_by_key_in_tx'}
t=open(P,encoding='utf-8').read().split('\n## 附录 F.')[1].split('\n## 附录 G.')[0]
F={}
for l in t.split('\n'):
    if l.startswith('| `'):
        c=l[2:].split(' | ');F[c[0].strip('`')]=(c[1],sorted(x.strip() for x in c[3].split(',')))
d=0
for k,(i,r) in F.items():
    s=S2.get(k,k);ls=loc.get(s,[])
    n=reach(ls[0]) if len(ls)==1 else ['?? '+str(ls)]
    if n!=r: d+=1;print(i,k,'| new',sorted(set(n)-set(r)),'| gone',sorted(set(r)-set(n)))
print('rows',len(F),'reach differs',d)
caps=[m for l in open(M,encoding='utf-8') if '@kernel.Cap' in l and (m:=re.search(r'(ERStorage::\w+)',l))]
caps={m.group(1) for m in caps}
print('methods with a capability and no row:',{m:reach(loc[m][0]) if loc.get(m) else 'not in the edges' for m in sorted(caps-set(F))})
print('rows with no method with a capability:',sorted(k for k in F if k.startswith('ERS') and k not in caps))
