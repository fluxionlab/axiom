#!/usr/bin/env python3
# Is there a public declaration that reaches a sink, a place that hands out a handle, or a rebinding method, without a row?
# usage (repository root): members.py <rows.json from rows_here.py> <tables of the derivation> <M4>
# A name is looked up in the symbol column; one that is not there is printed, and has to be explained or registered.
import json,re,subprocess,sys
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
# Calls of a name imported with using: the probe stops at the line of the import, so the callers in the importing package are looked for here
# (design contract 1 B (5), N-48; HX-131 has to come out).
rev=sys.argv[3];g=lambda *a:subprocess.run(['git',*a],capture_output=True,text=True,check=True).stdout
reach={x for a in rd('all-edges2.tsv') for x in((a[0].rsplit('/',1)[0],a[1]),(a[2].rsplit('/',1)[0],a[3])) if '::' not in x[1] and ' ' not in x[1]}
F=[f for f in g('ls-tree','-r','--name-only',rev,'src').split() if f.endswith('.mbt') and not f.endswith(('_test.mbt','_wbtest.mbt'))]
decl=[]                                               # (package, name, public, body without comments, file:line)
imp={}                                                # package -> {name here: (package it is from, name there)}
for f in F:
    pk=f.rsplit('/',1)[0];n=1
    for b in g('show',f'{rev}:{f}').split('///|'):
        code=re.sub(r'(?m)^\s*//.*$','',b)
        for m in re.finditer(r'(?m)^(?:pub )?using @([\w/]+) \{([^}]*)\}',code):
            for x in m[2].split(','):
                x=x.strip()
                if x and not x.startswith(('type ','trait ')):
                    a=re.split(r'\s+as\s+',x);imp.setdefault(pk,{})[a[-1]]=(f'src/{m[1]}',a[0])
        m=re.search(r'(?m)^(pub(?:\(\w+\))? )?(?:async )?fn(?:\[[^\]]*\])? ([\w:]+)',code)
        if m: decl.append((pk,m[2],bool(m[1]),code[m.end():],f'{f}:{n+b[:0].count(chr(10))}'))
        n+=b.count('\n')
for pk,names in sorted(imp.items()):
    live={x for x,o in names.items() if o in reach};seen=set()
    while live:
        new={d for d in decl if d[0]==pk and d not in seen and any(re.search(r'(?<![\w@.:])'+re.escape(x)+r'\(',d[3]) for x in live)}
        seen|=new;live={d[1] for d in new if not d[2] and '::' not in d[1]}
    print('using in',pk,'names that reach a sink',sum(o in reach for o in names.values()),'public callers',[(d[1],'has a row' if d[1] in syms else 'NO ROW') for d in sorted(seen) if d[2]],'private callers',[d[1] for d in sorted(seen) if not d[2]])
