#!/usr/bin/env python3
# Is there a public declaration that reaches a sink, a place that hands out a handle, or a rebinding method, without a row?
# usage (repository root): members.py <rows.json from rows_here.py> <tables of the derivation>
# A name is looked up in the symbol column; one that is not there is printed, and has to be explained or registered.
import json,re,sys
T=json.load(open(sys.argv[1]));t=sys.argv[2];syms=set()
for r in T.values():
    s=r['sym'].replace('`','');syms|={s,s.split('(')[0].strip(),*re.findall(r'（([^）]+)）',s)}
rd=lambda f:[l.rstrip('\n').split('\t') for l in open(f'{t}/{f}',encoding='utf-8') if l.strip()]
pub={a[2]:(a[3],a[4]) for a in rd('all-edges2.tsv') if a[4]!='priv'}
no=[(p,*x) for p,x in sorted(pub.items()) if x[0] not in syms]
print('public declarations that reach a sink',len(pub),'without a row of that name',len(no))
for x in no: print('  ',*x)
for f in('handout-derived.tsv','rebind-seeds.tsv'):
    L=rd(f);miss=[]
    for a in L:
        n=a[1] if f[0]=='h' else a[2] if len(a)>2 else a[1];m=n.replace('type ','').replace('trait ','')
        if not {n,m,m.split('(')[0]}&syms: miss.append((a[0],n))
    print(f,len(L),'without a row of that name',len(miss))
    for x in miss: print('  ',*x)
# The other direction: a row that says it is not a member must not come out of the derivation.
der={x[0] for x in pub.values()}|{a[1] for a in rd('handout-derived.tsv')}
non=[k for k,r in T.items() if r['cls']=='非人口成员']
print('rows that are not members',len(non),'derived all the same',[(k,T[k]['sym']) for k in non if T[k]['sym'].replace('`','').split('(')[0].split('（')[0].strip() in der])
