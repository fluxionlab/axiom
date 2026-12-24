#!/usr/bin/env python3
# Do the four things a basis says for D-19 agree with one another and with the code of the target commit?
# From the tables of the derivation and the source, for every guarded write declaration: the request kinds it asks the rule about, and the
# rows of appendix F whose write method it calls. Then, for every row classed 由声明驱动的框架写 or 内核跨包管道:
#   MISSING      one of the four is not there (P1 / owner / P2 / F), whatever the reason: each such row needs a reason
#   KINDS        the kinds named after P2 are not those of the declarations named (by name or by row id)
#   F            an appendix-F row is cited whose kind is not among the kinds named, or a kind named has rows with objects and none is cited
#   F-NONE       「没有」 is written although a cited row has objects decided by the declaration, or the reverse
#   P2 without the kinds by name: to be read, the check has nothing to compare
# usage (repository root): agree.py <rows.json from rows_here.py> <tables> <p1 log> <population.md> <src commit>
import json,re,sys,collections,subprocess
T=json.load(open(sys.argv[1]));t,p1,pop,rev=sys.argv[2:6]
KIND=['EntityRows','RelationLinks','RecordColumns','GroupHost','GlobalValue','InternalState','Timer','ProcessFence']
g=lambda *a:subprocess.run(['git',*a],capture_output=True,text=True,check=True).stdout
G={}
for l in open(p1,encoding='utf-8'):
    a=l.rstrip('\n').split('\t')
    if a[0]=='GUARDED': G.setdefault(a[1],a[2])
down=collections.defaultdict(set);name={}
for l in open(f'{t}/all-edges2.tsv',encoding='utf-8'):
    a=l.rstrip('\n').split('\t');down[a[2]].add(a[0]);name[a[0]]=a[1];name[a[2]]=a[3]
G={k:(name.get(k,v) if v=='?' else v) for k,v in G.items()}
F={}  # method -> (id, has objects decided by the declaration)
for l in open(pop,encoding='utf-8').read().split('\n## 附录 F.')[1].split('\n## 附录 G.')[0].split('\n'):
    if l.startswith('| `'):
        c=l[2:].split(' | ');F[c[0].strip('`').split('::')[-1]]=(c[1] if c[1].startswith('SW') else c[0].strip('`'),c[5].strip(),c[6])
src={}
def text(pos):
    f,n=pos.rsplit(':',1);n=int(n)
    L=src.setdefault(f,g('show',f'{rev}:{f}').split('\n'))
    e=next((i for i in range(n,len(L)) if L[i].startswith('///|')),len(L))
    return '\n'.join(L[n-1:e])
info={}
for p,n in G.items():
    b=text(p);k={x for x in KIND if re.search(r'\b'+x+r'\(',b)}
    if 'own_state_key' in b: k|={'InternalState'}
    if 'authorize_output_write' in b: k|={'RecordColumns','GlobalValue'}
    w={F[m][0] for m in F if re.search(r'\b'+m+r'\(',b)}
    info[n.split('::')[-1]]=(k,w)
if '-v' in sys.argv:
    for n,(k,w) in sorted(info.items()): print('  ',n,sorted(k),sorted(w))
info.setdefault('change_global_value_in_tx',(set(),set()))
for n in('set_owned_global_value','write_migration_scalar_value_in_tx'):
    if n in info: info[n][1].add('SW-034')     # through ERStorage::change_global_value_in_tx, whose write set is that of SW-034 (HX-193)
del info['change_global_value_in_tx']
obj={v[0]:not re.match('无',v[1]) for v in F.values()}
if '-v' in sys.argv: print('   rows of F with objects:',sorted(k for k,v in obj.items() if v))
kindsof=collections.defaultdict(set)
for k,w in info.values():
    for x in w: kindsof[x]|=k
def cur(b): i=b.rfind('裁定：第');return b[i:] if i>=0 else b
sym={k:r['sym'].strip('`').split('::')[-1] for k,r in T.items()}
def ids(s):
    s=re.sub(r'(TR|HX|SC)-(\d+) 至 (?:\1-)?(\d+)',lambda m:'、'.join(f'{m[1]}-{i:03d}' for i in range(int(m[2]),int(m[3])+1)),s)
    return set(re.findall(r'(?:TR|HX)-\d{3}',s))
out=collections.defaultdict(list)
for k,r in T.items():
    if r['cls'] not in('由声明驱动的框架写','内核跨包管道'): continue
    b=cur(r['basis']);S=b.split('。')
    miss=[n for n,p in(('P1',r'P1 的输出|p1\.txt|b3\.txt|GUARDED|P1 '),('属主','属主'),('P2',r'P2|p2-'),('F','附录 F')) if not re.search(p,b)]
    if miss: out['MISSING '+','.join(miss)].append(k)
    gs=[s for s in S if 'GUARDED' in s]
    named=set()
    for s in gs:
        named|={x for x in info if re.search(r'\b'+re.escape(x)+r'\b',s)}|{sym[i] for i in ids(s) if i in sym and sym[i] in info}
        if re.search('十六个写方法',s): named|={n for p,n0 in G.items() for n in [n0.split('::')[-1]] if n0.startswith('ComputationContext::') and n!='ensure_group_host_by_key' and n!='advance_external_process_fence'}
    if '本行列为 GUARDED' in b: named.add(sym[k])
    a3=not named and 'b3.txt' in b
    if a3: named={x for x in info if re.search(r'`(?:\w+::)?'+re.escape(x)+'`',b)}   # batch A3 names them where it says what each writes
    if a3 and '回调能用上下文不带能力的写方法' in b: named|={n0.split('::')[-1] for n0 in G.values() if n0.startswith('ComputationContext::') and not n0.endswith(('::ensure_group_host_by_key','::advance_external_process_fence'))}
    kinds={x for s in S if re.search('P2|探针',s) for x in KIND if x in s}
    want=set().union(*[info[n][0] for n in named]) if named else set()
    if named and kinds and kinds!=want: out['KINDS'].append((k,'named and not by the declarations:',sorted(kinds-want),'the declarations ask and not named:',sorted(want-kinds)))
    if re.search(r'P2|p2-',b) and not kinds and not re.search('P2 不|没有属主',b): out['P2 without the kinds by name'].append(k)
    fs=[s for s in S if '附录 F' in s or '生命周期后果' in s]
    cited=set()
    for s in fs:
        s=re.sub(r'SW-(\d+) 至 (?:SW-)?(\d+)',lambda m:'、'.join(f'SW-{i:03d}' for i in range(int(m[1]),int(m[2])+1)),s)
        cited|=set(re.findall(r'SW-\d{3}',s))|{x for x in obj if not x.startswith('SW') and re.search(r'\b'+x+r'\b',s)}
    use=kinds or want
    if cited and use:
        over={x for x in cited if x in kindsof and not kindsof[x]&use}
        w=set().union(*[info[n][1] for n in named]) if named else set()
        need={x for x in w if obj.get(x) and x not in cited}
        if over: out['F cited outside the kinds'].append((k,sorted(over)))
        if need: out['F of a named declaration not cited'].append((k,sorted(need)))
        none=any(re.search('生命周期后果[：:]?没有',s) for s in fs)
        if none and any(obj.get(x) for x in cited): out['F-NONE'].append((k,sorted(x for x in cited if obj.get(x))))
for a,v in sorted(out.items()):
    print('==',a,len(v))
    for x in (v if isinstance(v[0],tuple) else [' '.join(v)]): print('   ',*(x if isinstance(x,tuple) else [x]))
