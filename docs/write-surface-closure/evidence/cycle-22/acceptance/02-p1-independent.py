import re,collections,sys
D='docs/write-surface-closure/evidence/cycle-6/derive'
CH=['require_entity_owner','require_relation_owner','require_global_owner','require_property_owner','require_patch_properties_owned']
dn=collections.defaultdict(set);nm={}
for l in open(D+'/all-edges2.tsv'):
    f=l.rstrip('\n').split('\t'); dn[f[2]].add(f[0]); nm[f[0]]=f[1]; nm[f[2]]=f[3]
sk=set()
for l in open(D+'/sink-encl.tsv'):
    f=l.rstrip('\n').split('\t'); sk.add(f[0]+':'+f[1]); nm.setdefault(f[0]+':'+f[1],f[2])
def body(k):
    p,n=k.rsplit(':',1); L=open(p).read().split('\n'); n=int(n); out=[L[n-1]]
    for x in L[n:]:
        if x.startswith('///|'): break
        out.append(x)
    return '\n'.join(out)
def stopped(k): return any(c in body(k) for c in CH)
# entries
base=[k for k,v in nm.items() if 'impl @runtime.ComputationHandle for' in v or v=='apply_computation_output']
def declline(p,rx):
    L=open(p).read().split('\n'); h=[i+1 for i,x in enumerate(L) if re.search(rx,x)]; assert len(h)==1,(p,rx,h); return f'{p}:{h[0]}'
extra=[declline('src/async_computations/engine.mbt',r'^pub async fn AsyncComputationEngine::handle_async_return\('),
 declline('src/migration/keyset_batch.mbt',r'fn run_batched_short_tx_phase2\('),
 declline('src/migration/recompute_executor.mbt',r'fn run_migration_recomputations_in_tx\('),
 declline('src/async_computations/external_process.mbt',r'RuntimeHook for ExternalProcessEngine with fn after_propagation_before_finalize')]
mb=[re.search(r'ComputationContext::(\w+)\(',x).group(1) for x in open('src/runtime/pkg.generated.mbti') if re.match(r'pub (async )?fn ComputationContext::',x)]
app=[]
for m in mb:
    import subprocess
    o=subprocess.run(['grep','-rnE',rf'^pub (async )?fn ComputationContext::{m}\(','src/runtime','--include=*.mbt'],capture_output=True,text=True).stdout.split('\n')
    o=[x for x in o if x and not re.search(r'_(wb)?test\.mbt',x)]
    assert len(o)==1,(m,o); p,n,_=o[0].split(':',2); app.append(f'{p}:{n}')
E=base+extra+app
def reach(E):
    seen=set();st=list(E);stop=set();rep=set()
    while st:
        x=st.pop()
        if x in seen: continue
        seen.add(x)
        if stopped(x): stop.add(x); continue
        if x in sk: rep.add(x)
        st.extend(dn.get(x,()))
    return seen,stop,rep
s,st,r=reach(E)
print('base',len(base),'app',len(app),'entries',len(set(E)),'reached',len(s),'stops',len(st),'reports',len(r),'list',len(st|r))
mine=set(st|r)
w=set(l.split('\t')[1] for l in open('docs/write-surface-closure/evidence/cycle-22/p1-output.txt').read().split('== union')[1].split('\n') if l.startswith(('GUARDED','REPORT')))
print('equal to worker union list:',mine==w, len(w))
# adversarial: scheduler fns with SC-015..017
for k in [declline('src/runtime/scheduler.mbt',r'^pub async fn Scheduler::initialize_all_with_async_hooks\('),declline('src/runtime/scheduler.mbt',r'^async fn Scheduler::propagate_with_insert_clock\(')]:
    s2,st2,r2=reach([k])
    print(k,nm.get(k),'reached',len(s2),'outside-union sinks:',sorted((x,nm.get(x)) for x in (st2|r2)-mine))
