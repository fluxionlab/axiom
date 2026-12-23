import json,glob,re,sys
changed={ # decl name fragments
 'src/runtime/business_transaction.mbt':['BusinessTransactionScope::dispatch('],
 'src/runtime/compliance.mbt':['Controller::erase_subject_in_tx(','Controller::erase_subject(','sanitize_runtime_error_with_keys('],
 'src/runtime/controller.mbt':['run_phase1_hooks_and_propagate_once(','execute_dispatch_attempt_in_tx(','execute_dispatch_attempt_in_tx_inner(','dispatch_with_post_commit_depth(','dispatch_event_source_with_post_commit_depth(','lift_runtime_error(','evaluate_conditions('],
 'src/runtime/scheduler.mbt':['Scheduler::propagate_with_async_hooks(','is_hard_deletion_truthy('],
 'src/migration/computation_writes.mbt':['write_computation_columns_in_tx('],
}
cache={}
def src(f):
    if f not in cache:
        try: cache[f]=open(f).read()
        except: cache[f]=''
    return cache[f]
def decl(f,pos):
    t=src(f)[:pos+1]
    m=None
    for m in re.finditer(r'^(?:pub )?(?:async )?fn(?:\[[^\]]*\])? ([^\n]*?\()',t,re.M): pass
    return m.group(1) if m else ''
out={};n=0;skip=[]
def walk(d):
    if isinstance(d,dict) and isinstance(d.get('variants'),list): return d['variants']
    if isinstance(d,list): return d
    return []
for f in sorted(glob.glob('docs/write-surface-closure/evidence/**/*.json',recursive=True)):
    if 'cycle-55/lane-b/' in f: continue
    try: d=json.load(open(f))
    except Exception: continue
    for v in walk(d):
        if not isinstance(v,dict) or 'name' not in v or not isinstance(v.get('edits'),list): continue
        es=v['edits']
        if not es or not all(isinstance(e,dict) and {'file','old','new'}<=e.keys() for e in es): continue
        key=json.dumps([(e['file'],e['old'],e['new']) for e in es])
        if any(src(e['file']).count(e['old'])!=1 for e in es):
            continue
        hit=[decl(e['file'],src(e['file']).index(e['old'])+len(e['old'])//2) for e in es]
        if any(any(h.startswith(c) or h.endswith(c) for c in changed.get(e['file'],[])) for h,e in zip(hit,es)):
            if key not in out: out[key]=(v['name'],f.split('evidence/')[1],hit,es)
print(len(out))
seen=set()
vs=[]
for k,(name,f,hit,es) in out.items():
    print(name[:90],'|',f,'|',hit)
    vs.append({"name":f"{name} [{f}]" if '[' not in name else name,"edits":[{"file":e['file'],"old":e['old'],"new":e['new']} for e in es],"killers":[]})
json.dump(vs,open(sys.argv[1],'w'))
