import re,subprocess,sys,os
C=sys.argv[1]; env=dict(os.environ,NODE_PATH=C+'/node_modules')
H='src/runtime/async_hook.mbt'; K='src/runtime/scheduler.mbt'
V=[('keeps_tasks_of',H,'keeps_tasks_of(target.owned_copy())','keeps_tasks_of(target)',0),
('lifecycle on_async_scheduled',H,'      target.owned_copy(),','      target,',0),
('on_sync_output_produced',H,'      target.owned_copy(),','      target,',1),
('RuntimeHook, computed',K,'target.owned_copy()','target',0),
('RuntimeHook, planned',K,'target.owned_copy()','target',1),
('one copy for all: lifecycle on_async_scheduled',H,'  for ahook in async_hooks {\n    ahook.on_async_scheduled(\n      tx,\n      computation_id,\n      target.owned_copy(),','  let target = target.owned_copy()\n  for ahook in async_hooks {\n    ahook.on_async_scheduled(\n      tx,\n      computation_id,\n      target,',0),
('one copy for all: keeps_tasks_of',H,'  for ahook in async_hooks {\n    if ahook.keeps_tasks_of(target.owned_copy())','  let target = target.owned_copy()\n  for ahook in async_hooks {\n    if ahook.keeps_tasks_of(target)',0),
('owned_copy copies nothing','src/runtime/protocol.mbt','ComputationTarget::Properties(record~, properties=properties.copy())\n    other => other','ComputationTarget::Properties(record~, properties~)\n    other => other',0)]
def say(n,ts):
    for t in ts:
        r=subprocess.run(['moon','test','--target',t,'src/hook_target_changed_test.mbt'],cwd=C,capture_output=True,text=True,env=env); o=r.stdout+r.stderr
        m=re.search(r'Total tests: .*failed: (\d+)',o)
        print(n,t,'DOES NOT COMPILE '+o[:600] if not m else ('caught ' if m[1]!='0' else 'NOT CAUGHT ')+m[0],sep='\t',flush=True)
say('the fix',['native','js'])
for n,f,old,new,k in V:
    p=f'{C}/{f}'; s=open(p).read(); at=[m.start() for m in re.finditer(re.escape(old),s)]
    if len(at)<=k: print('BAD',n,len(at),flush=True); continue
    i=at[k]; open(p,'w').write(s[:i]+new+s[i+len(old):])
    try: say(n,['native'])
    finally: open(p,'w').write(s)
