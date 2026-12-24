#!/usr/bin/env python3
# Retained rows without a citation of appendix F, against whether they reach a write method of the storage (not through a guarded declaration)
# usage: storage_writes.py <rows.json> <tables> <p1 log>
import json,re,sys,collections
T=json.load(open(sys.argv[1]));t=sys.argv[2]
down=collections.defaultdict(set);nm=collections.defaultdict(set);name={}
for f in('all-edges2.tsv','s5-edges.tsv'):
  for l in open(f'{t}/{f}',encoding='utf-8'):
    a=l.rstrip('\n').split('\t')
    if len(a)<4: continue
    down[a[2]].add(a[0]);nm[a[3]].add(a[2]);nm[a[1]].add(a[0]);name[a[0]]=a[1];name[a[2]]=a[3]
G={a.split('\t')[1] for a in open(sys.argv[3],encoding='utf-8') if a.startswith('GUARDED')}
for k,r in T.items():
    if r['cls']!='由声明驱动的框架写': continue
    b=r['basis'];b=b[b.rfind('裁定：第'):] if '裁定：第' in b else b
    if '附录 F' in b: continue
    s=r['sym'].strip('`').split('(')[0].strip().replace('for AsyncComputationEngine','for ControllerBoundHook')
    ps=nm.get(s) or set();st,seen=list(ps),set(ps)
    while st:
        x=st.pop()
        if x in G or x.startswith('src/storage/'): continue
        for y in down.get(x,()):
            if y not in seen: seen.add(y);st.append(y)
    w=sorted({name[x] for x in seen if x.startswith('src/storage/')})
    if w: print(k,s[:80],w, '| SW cited:',re.findall(r'SW-\d+',b)[:4])
