# split the step-(8) rows by the change set of (6b)(6c). run in the scratch tree. usage: python3 -B classify.py
import sys,re,collections,os,subprocess
X=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,'docs/write-surface-closure/evidence/cycle-6/derive')
import wsc_pop, disposition as dp
W='docs/write-surface-closure/'
files=[f for f in subprocess.run(['git','ls-files','src/*.mbt'],capture_output=True,text=True).stdout.split() if not re.search(r'_(wb)?test\.mbt$',f)]
D={f:wsc_pop.decls(f) for f in files}
BY=collections.defaultdict(list)
for f in files:
    for n,nm,vis,k in D[f]: BY[nm].append((f'{f}:{n}',f.rsplit('/',1)[0]))
def find(nm,pkg=None):
    r=BY.get(nm,[]); 
    q=[k for k,p in r if pkg and p==pkg]
    return q or [k for k,p in r]
name={k:nm for nm,l in BY.items() for k,p in l}
# --- change set
SA,SB,SC={}, {}, {}
for l in open(X+'/S0.tsv'):
    p,n,nm,t,why=l.rstrip('\n').split('\t'); (SA if t=='A' else SB)[f'{p}:{n}']=why
up=collections.defaultdict(set)
for f in ('up0.tsv','up1.tsv'):
    if os.path.exists(X+'/'+f):
        for l in open(X+'/'+f):
            a,an,b,bn,site,kind=l.rstrip('\n').split('\t'); up[a].add((b,kind))
def direct(keys): return {b for a in keys for b,k in up[a] if k=='call'}
sig=[k for k in list(SA)+list(SB) if name[k] in('ComputationContext::with_owner_scope','ComputationContext::new','default_handle_id_for_target') or SA.get(k)=='A4-migration-write' or name[k] in('clear_computation_internal_cache_in_tx','try_recompute_abelian_agg_set_sql_in_tx')]
for k in direct(sig):
    if k not in SA: SB.setdefault(k,'B5-caller-of-changed-signature')
csrc=[k for k in SA if SA[k]=='A1-key-literal' and name[k] not in('clear_computation_internal_cache_in_tx','try_recompute_abelian_agg_set_sql_in_tx')]+[k for k in SA if SA[k]=='A2-context']
for k in direct(csrc):
    if k not in SA and k not in SB: SC[k]='C-caller-of-key-helper-or-context-method'
for l in open(X+'/C2.tsv'):
    q,n,nm,t,why=l.rstrip('\n').split('\t'); k=f'{q}:{n}'
    if k not in SA and k not in SB: SC.setdefault(k,why)
tiers={'A':set(SA),'AB':set(SA)|set(SB),'ABC':set(SA)|set(SB)|set(SC)}
def upc(S):
    seen=set(S); st=list(S)
    while st:
        x=st.pop()
        for b,k in up[x]:
            if b not in seen: seen.add(b); st.append(b)
    return seen
UP={t:upc(S) for t,S in tiers.items()}
# --- rows
rows={r['id']:r for r in dp.parse_population(W+'population.md')}; H=dp.parse_appendix(W+'population.md')
todo=[i for i in H if H[i][5]=='M-04 末']
add={}
for l in open(W+'population-additions.md',encoding='utf-8'):
    if re.match(r'\| HX-\d+ \|',l):
        c=dp.split_row(l.rstrip('\n'))
        if c[5]=='未归类': add[c[0]]=c
def own(i):
    if i in add:
        s=re.sub(r'（.*?）$','',add[i][2]).strip('`')
        if i=='HX-146': return find('impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook :: on_setup') and [k for nm in BY if 'AsyncTaskLifecycleHook for ControllerBoundHook' in nm for k in find(nm)]
        if i=='HX-150': return find('type StateMutationFn')
        return find(s)
    r=rows[i]; s=r['sym']; pkg=r['loc'].rsplit('/',1)[0]
    if i in('TR-007','TR-008','TR-009','TR-010'): s=s.replace('for AsyncComputationEngine','for ControllerBoundHook')
    s=re.sub(r'（非 pub.*?）$','',s)
    m=re.match(r'定属主位置（(.+)）$',s) or re.search(r'（(\S+) 内）$',s) or re.match(r'(\S+) 内的',s) 
    if m: return find(m.group(1),pkg)
    if s.startswith('resolve_schema_handles 第'): return find('ComputationRegistry::resolve_schema_handles')
    if i.startswith('OV'): return find('enum '+s.split('::')[0],pkg)
    m=re.match(r'trait (\w+)::',s)
    if m: return find('trait '+m.group(1),pkg)
    if s.startswith('type '): 
        return find(s,pkg) or find(s.replace('type ','typealias '),pkg)
    m=re.match(r'^(\w+)\.(\w+)$',s)
    if m: return find('struct '+m.group(1),pkg)
    return find(s,pkg)
# --- cited declarations
carry={}
for l in open(X+'/carry/rows.tsv'):
    f=l.rstrip('\n').split('\t'); carry[f[0]]=f
def rng(a,b): p=a[:3]; return [f'{p}{n:03d}' for n in range(int(a[3:]),int(b[3:])+1)]
STEP={'TR-006':['TR-038','TR-039'],'TR-127':['TR-167'],'HX-088':rng('TR-025','TR-034'),'HX-089':rng('TR-035','TR-042'),'HX-090':rng('TR-015','TR-019'),'HX-091':rng('TR-022','TR-024')}
CONS=[l.split('\t')[0] for l in open(W+'evidence/cycle-6/derive/storage-consumers.tsv') if l.strip() and not l.startswith('#')]
def cited(i):
    out=set(); unresolved=[]
    if i in add:
        for t in re.findall(r'`([^`]+)`',add[i][6]):
            t=re.sub(r'\(.*$','',t.strip())
            if t in BY: out|=set(find(t))
            elif re.fullmatch(r'[a-z_]+',t):
                c=[nm for nm in BY if nm.endswith('::'+t)]
                if len(c)==1: out|=set(find(c[0]))
        for j in re.findall(r'\b(?:TR|SC|OV|AD|HX)-\d{3}\b',add[i][6]):
            if j!=i and (j in rows or j in add): out|=set(own(j) or [])
        return out
    if '规则 U8' in H[i][6] or '规则 L4' in H[i][6] or i=='HX-080':
        for j in CONS: out|=set(own(j) if j in rows else [])
    if H[i][1]!='未锁定':
        for pkg,nm in re.findall(r'(src(?:/\w+)*)\{(?:fn |type )?([^}]+)\}',carry[i][9]):
            for q in (nm,'struct '+nm,'enum '+nm):
                if q in BY: out|=set(find(q,pkg))
        return out
    for j in STEP.get(i,[]): out|=set(own(j))
    if '规则 U8' in H[i][6] or '规则 L4' in H[i][6] or i=='HX-080':
        for j in CONS: out|=set(own(j) if j in rows else [])
    return out
# --- handed-out handle types: public methods of the types in the .mbti line (3.2 rows)
def mbti(i):
    r=rows.get(i); 
    if not r: return ''
    p,n=r['loc'].split(':')
    if not p.endswith('.mbti'): return ''
    old=X+'/old/'+p
    return open(old,encoding='utf-8').read().split('\n')[int(n)-1]
HT='ComputationContext AsyncReturnContext AsyncCleanupHookContext ERStorage OutboxEngine ScheduledTriggerEngine ExternalProcessEngine ManagedWorker AsyncComputationEngine AsyncComputationHandle MigrationEngine Scheduler ComputationHandle ComputationRegistry'.split()
def handed(i):
    if i.startswith('OV') or i.startswith('AD') or i.startswith('TR'): return []
    if i in add: return []
    l=mbti(i); t=[h for h in HT if re.search(r'\b'+h+r'\b',l)]
    s=rows[i]['sym']; m=re.match(r'(\w+)::(new|from_table_map)',s)
    if m: t.append(m.group(1))
    if i in STEP and i.startswith('HX'): pass
    return sorted(set(t))
def methods(T):
    out=set()
    if T=='AsyncReturnContext' : out|=methods('ComputationContext')
    for nm,l in BY.items():
        if nm.startswith(T+'::') or re.search(r' for '+T+r' ::',nm) or (T=='ComputationHandle' and re.match(r'impl (@runtime\.)?ComputationHandle for',nm)):
            out|={k for k,p in l}
    return out
CTX5='TR-145 TR-146 TR-148 TR-149 TR-163'.split()
# --- P1 dependence (question 4)
p1={}; u=False
for l in open(X+'/p1-head.txt'):
    if l.startswith('== union'): u=True; continue
    if u and l.startswith('== '): break
    f=l.rstrip('\n').split('\t')
    if u and f[0] in('GUARDED','REPORT','EXCLUDED'): p1[f[1]]=f[0]
down=collections.defaultdict(set)
for l in open(X+'/tv/all-edges2.tsv'):
    f=l.rstrip('\n').split('\t')
    if len(f)>=6: down[f[2]].add(f[0])
def reach(keys,stop=()):
    seen=set(); st=list(keys)
    while st:
        x=st.pop()
        if x in seen: continue
        seen.add(x)
        if x in stop: continue
        st.extend(down.get(x,()))
    return seen
stops={k for k,v in p1.items() if v=='GUARDED'}
wr={k for k,v in p1.items() if v in('GUARDED','REPORT')}
excl={k for k,v in p1.items() if v=='EXCLUDED'}
for l in open(X+'/up1.tsv'):
    a,an,b,bn,site,kind=l.rstrip('\n').split('\t')
    if site=='using': down[b].add(a)
p1reached=set()
if os.path.exists(X+'/p1-reached.txt'): p1reached=set(open(X+'/p1-reached.txt').read().split())
TR071=set(own('TR-071'))|{k for j in CTX5 for k in own(j)}
out=[]
for i in todo+sorted(add):
    o=own(i); c=cited(i); h=handed(i); hm=set()
    for t in h: hm|=methods(t)
    h5=H.get(i)
    e=dict(id=i,own=o,cited=c,handed=h)
    e['disp']=h5[2] if h5 else '补行'; e['cls']=(h5[4] if h5[4]!='—' else '已锁定' if h5[1]!='未锁定' else '加闸') if h5 else '补行'
    e['rule']=('U1' if h5[6].startswith('U1') else h5[6].replace('规则 ','')) if h5 else 'B(5)'
    for t in tiers:
        e['w'+t]=not((set(o)|c)&tiers[t]) and bool(o)
        e['s'+t]=e['w'+t] and not(set(o)&UP[t])
        e['h'+t]=e['s'+t] and not(hm&UP[t]) and not(i in STEP and c&UP[t])
        e['why'+t]=sorted(name[k] for k in (set(o)|c)&tiers[t])
    e['ctx5']= any(t in('ComputationContext','AsyncReturnContext') for t in h)
    rw=reach(o,stops)&wr
    e['p1w']=sorted(name.get(k,k) for k in rw)
    late=[]
    if e['cls']=='加闸': late.append('gated')
    if e['p1w']: late.append('P1')
    # the 4 FaultInjecting* wrappers are reached by every SQL statement through trait dispatch: counted only for their own rows
    xw={k for k in excl if 'FaultInjecting' in name.get(k,'')}
    if (set(o)&excl) or (reach(o,stops)&(excl-xw)): late.append('P1-excluded')
    if reach(hm,stops)&(excl-xw): late.append('P1-excl-handed')
    if i=='AD-011': late.append('closure-ctx')   # closures.py: resolver(ctx, event)
    if i.startswith('OV'): late.append('OV')
    if e['ctx5']: late.append('ctx')
    if (i.startswith('SC') and e['cls']!='加闸') or i in('HX-140','HX-141','HX-142','HX-145') or 'ComputationHandle' in h or re.match(r'\w*Handle::(new|from_table_map)$',(rows[i]['sym'] if i in rows else '')): late.append('D11')
    if h5 and h5[6].startswith('规则 L2'): late.append('L2')
    if any(k in TR071 for k in c) or i=='HX-150': late.append('prem')
    if 'P1' not in late and (reach(hm,stops)&wr): late.append('P1-handed')
    e['late']=late
    e['p1entry']=bool(set(o)&p1reached)
    out.append(e)
if __name__=='__main__':
    print('rows',len(out),'own unresolved',[ (e['id']) for e in out if not e['own']],'ambiguous',[(e['id'],e['own']) for e in out if len(e['own'])>1 and e['id'] not in('HX-146',)])
    for t in tiers: print('change set',t,len(tiers[t]),'upward closure',len(UP[t]))
    for t in tiers:
        for w,n in (('w','broad'),('s','strict(own edges)'),('h','strict+handed-out type')):
            print(t,n,sum(e[w+t] for e in out),dict(collections.Counter(e['cls'] for e in out if e[w+t])))
