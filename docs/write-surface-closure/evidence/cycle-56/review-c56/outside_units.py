"""The units (top level declarations of the baseline) that hold a hunk of residual.diff and are in no unit list of the second class; for each: the lines, and the
baseline assertions of it that are not there word for word any more (assertions.tsv). Those with one belong to the second class by the text this review proposes. (repository root)"""
import re,subprocess,collections,runpy,io,contextlib,sys
b=io.StringIO()
with contextlib.redirect_stdout(b): runpy.run_path(sys.argv[1])
E='docs/write-surface-closure/evidence/cycle-56/contract-3/'
gone=collections.defaultdict(list)
for l in open(E+'assertions.tsv',encoding='utf-8'):
    if not l.startswith('#'):
        f,n,a,w,*_=l.rstrip('\n').split('\t'); gone[f].append((a,w))
G='create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation|atomic_increment|atomic_compare_and_set'
base={}
U=collections.OrderedDict()
for l in b.getvalue().split('\n'):
    m=re.match(r'(\S+) (\d+)-(\d+) \|',l)
    if not m: continue
    f,a,z=m[1],int(m[2]),int(m[3])
    if f not in base: base[f]=subprocess.run(['git','show','e225a67:'+f],capture_output=True,text=True).stdout.split('\n')
    L=base[f]; s=next((i for i in range(min(a,len(L))-1,-1,-1) if L[i]=='///|'),0)
    e=next((i for i in range(s+1,len(L)) if L[i]=='///|'),len(L))
    U.setdefault((f,s+1,e),[]).append((a,z))
squash=lambda s: re.sub(r',(?=[)\]}])','',re.sub(r'\s','',s))
k=0
for (f,s,e),h in U.items():
    t=squash(''.join(base[f][s-1:e])); g=[(a,w) for a,w in gone[f] if squash(a) in t]
    head=next((x for x in base[f][s:e] if x and not x.startswith(('//','#'))),'')
    k+=bool(g)
    print(f"{'ASSERTION' if g else 'no assertion':12} {f} {s}-{e} hunks {len(h)} | {head[:110]}")
    for a,w in g: print('                 ',w[:12],a[:130])
print(len(U),'units, with an assertion gone',k)
# the rows R4-01 to R4-12: all there, each group with a disposition of the contract, the lines those of one declaration of the baseline
KIND=('留在测试支撑入口','迁到交互派发','迁到保留的入口','随写面删除','留在加闸的入口')
D=open('docs/write-surface-closure/test-changes.md',encoding='utf-8').read(); R=[[c.strip() for c in l.split('|')[1:-1]] for l in re.findall(r'^\| R4-\d+ .*$',D,re.M)]
bad=[f'R4-{i:02} has no row' for i in range(1,13) if not any(r[0]==f'R4-{i:02}' for r in R)]
for r in R:
    L=subprocess.run(['git','show','e225a67:'+r[1].strip('`')],capture_output=True,text=True).stdout.split('\n'); a,b=map(int,r[3].split('–'))
    if L[a-1]!='///|' or '///|' in L[a:b] or (b<len(L)-1 and L[b]!='///|'): bad.append(f'{r[0]}: {r[3]} is not one declaration')
    if r[5] not in KIND or not r[4] or not r[6] or not r[7]: bad.append(f'{r[0]}: no disposition, group, reason or decision')
for b in bad: print('FAIL',b)
print('rows R4:',len(R),'failures',len(bad)); sys.exit(bool(bad or k))
