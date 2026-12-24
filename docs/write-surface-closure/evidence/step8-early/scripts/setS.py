# build the change sets of steps (6b)(6c) by declaration name on the scratch tree (HEAD src/). usage: python3 -I setS.py <out>
import sys,re,subprocess
sys.path.insert(0,'docs/write-surface-closure/evidence/cycle-6/derive'); import wsc_pop
files=[f for f in subprocess.run(['git','ls-files','src/*.mbt'],capture_output=True,text=True).stdout.split() if not re.search(r'_(wb)?test\.mbt$',f)]
D={f:wsc_pop.decls(f) for f in files}
def encl(f,n):
    b=None
    for d in D[f]:
        if d[0]<=n: b=d
        else: break
    return b
out=[]
lit=0
def key(f,d): return (f,d[0],d[1])
A=[]
for f in files:
    for n,l in enumerate(open(f,encoding='utf-8').read().split('\n'),1):
        if l.strip().startswith('//'): continue
        m=re.search(r'"(__axiom_\w+__):" \+ (\w+)',l)
        if m:
            d=encl(f,n); fam=m.group(1)
            inn = m.group(2)=='handle_id'
            print('LIT',fam,f'{f}:{n}',d[1],'by-id' if inn else 'NOT-BY-COMPUTATION-ID')
            if inn: lit+=1; A.append(('A1-key-literal',)+key(f,d))
print('literals by computation id:',lit)
def byname(name,pkg):
    r=[(f,d[0],d[1]) for f in files if f.startswith('src/'+pkg+'/') for d in D[f] if d[1]==name]
    assert len(r)==1,(name,r); return r[0]
R='runtime';M='migration'
for n in ['require_internal_state_key']+['ComputationContext::'+x for x in ('lock_internal_state','set_internal_state','atomic_compare_and_set_internal_state','atomic_increment_internal_state','schedule_timer')]: A.append(('A2-context',)+byname(n,R))
for n in ['ComputationRegistry::build_handle_from_binding','ComputationRegistry::resolve_schema_handles','ComputationContext::with_owner_scope']: A.append(('A3-pin-id',)+byname(n,R))
for n in '''apply_migration_computation_output_in_tx write_migration_scalar_value_in_tx apply_event_rebuild_properties_row_in_tx run_migration_recomputations_in_tx seed_scoped_sequences_in_tx clear_computation_internal_cache_in_tx try_recompute_lookup_set_sql_in_tx try_recompute_abelian_agg_set_sql_in_tx try_recompute_extremum_set_sql_in_tx apply_rsm_state_graph_mapping_in_tx write_persisted_sm_state_in_tx'''.split(): A.append(('A4-migration-write',)+byname(n,M))
B=[]
B.append(('B1-read-path',)+byname('ComputationContext::get_global_value',R))
for n in ('new','with_full_old_record_entities','for_runtime_hook'): B.append(('B2-context-literal',)+byname('ComputationContext::'+n,R))
d=encl('src/migration/state_machine_migration.mbt',33); B.append(('B3-old-key-read','src/migration/state_machine_migration.mbt',d[0],d[1]))
B.append(('B4-default-id',)+byname('default_handle_id_for_target',M))
seen=set()
with open(sys.argv[1],'w') as o:
    for t,l in (('A',A),('B',B)):
        for why,f,n,nm in l:
            if (f,n) in seen: continue
            seen.add((f,n)); o.write(f'{f}\t{n}\t{nm}\t{t}\t{why}\n')
print(open(sys.argv[1]).read())
