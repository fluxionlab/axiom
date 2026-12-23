# The worker's list (chosen ones) and my own; one check changed at a time, run on the new test file.
import re,subprocess,sys,os
W=sys.argv[1]; C=sys.argv[2]
src=open(W).read().split('\ndef run(')[0]
sys.argv=['x',C]; exec(src)
PICK=['OutboxEngine: on_setup does not look','ExternalProcessEngine: on_setup compares and goes on','ExternalProcessEngine: before_commit does not look','ScheduledTriggerEngine: before_commit does not look','OutboxEngine: attach registers the engine itself','ScheduledTriggerEngine: attach compares nothing','ExternalProcessEngine: phase 1 does not compare','OutboxEngine: phase 1 does not look','a timer is stored without comparing','an erasure does not look','fail_outbox refuses only another schema','drain_due_triggers goes by what','settle_external_process goes by what','the worker: the triggers are not compared','the worker: not before the triggers','a refusal is not final','a hook that was never compared','the engine keeps the application','a copy starts from what','the same is ==','the same is one value','written out to the usual depth']
L=[v for v in V if any(v[0].startswith(p) for p in PICK)]
assert len(L)==len(PICK),(len(L),len(PICK))
RT='src/runtime/controller.mbt'
ATT='  let bound = { ..self, schema: self.schema.attached_to(controller.schema), }\n'
MINE=[
 ('own: only the ports are compared',S,'fn same_declarations(','written_out(a) == written_out(b)','(Debug::to_repr(a.outboxes).to_string(), Debug::to_repr(a.scheduled_triggers).to_string(), Debug::to_repr(a.external_processes).to_string()) == (Debug::to_repr(b.outboxes).to_string(), Debug::to_repr(b.scheduled_triggers).to_string(), Debug::to_repr(b.external_processes).to_string())'),
 ('own: only the entities are compared',S,'fn same_declarations(','written_out(a) == written_out(b)','@debug.render(Debug::to_repr(a.entities), max_depth=0x7fffffff) == @debug.render(Debug::to_repr(b.entities), max_depth=0x7fffffff)'),
 ('own: attach of a different engine registers nothing',P,'fn ExternalProcessEngine::attach(','  controller.register_hook(bound)\n','  if bound.schema.standing is Same { controller.register_hook(bound) }\n'),
 ('own: the erasure hook registered is the engine, not the copy',O,'fn OutboxEngine::attach(','controller.register_pii_erasure_hook(bound)','controller.register_pii_erasure_hook(self)'),
 ('own: the erasure hook is not registered',O,'fn OutboxEngine::attach(','  controller.register_pii_erasure_hook(bound)\n',''),
 ('own: on_setup of the triggers makes the table first',T,HOOK%('ScheduledTriggerEngine','on_setup'),SETUP+'  self.storage_cache = Some(storage)\n  setup_scheduled_trigger_table(storage.schema_dialect, driver)\n','  self.storage_cache = Some(storage)\n  setup_scheduled_trigger_table(storage.schema_dialect, driver)\n'+SETUP),
 ('own: fail_outbox looks only in the transaction',O,'fn OutboxEngine::fail_outbox(','  let (schema, table_map) = self.schema.require()\n','  if self.schema.standing is Different { return LeaseLost }\n  let (schema, table_map) = (self.schema.schema, self.schema.table_map)\n'),
 ('own: a second different controller takes a sound engine for sound',S,'fn EngineSchema::compare(','    self.standing = Different\n','    if self.standing is Unchecked { self.standing = Different }\n'),
 ('own: the worker compares with what the engine was attached to',S,'fn EngineSchema::bound_to(','  bound.compare(given)\n','  if self.standing is Same { bound.standing = Same } else { bound.compare(given) }\n'),
 ('own: the refusal does not name the engine',S,'fn EngineSchema::refusal(','"\\{self.engine} was built','"An engine was built'),
]
TARGETS=['native','js']
TESTS='src/async_computations/engine_schema_mismatch_test.mbt'
env=dict(os.environ,NODE_PATH=C+'/node_modules')
def run(t):
    r=subprocess.run(['moon','test','--target',t,TESTS],cwd=C,capture_output=True,text=True,env=env); o=r.stdout+r.stderr
    m=re.search(r'Total tests: (\d+), passed: (\d+), failed: (\d+)',o)
    return m,sorted(set(re.findall(r'\("engine schema: (.*?)"\) failed',o))),o
def say(n,ts):
    for t in ts:
        m,f,o=run(t)
        print(f"{n}\t{t}\t"+('DOES NOT COMPILE\n'+o[:900] if not m else ('caught' if f else 'NOT CAUGHT')+'\t'+m.group(0)+''.join('\n\t'+x for x in f)),flush=True)
say('the fix',TARGETS)
only=sys.argv[3:] 
for v in L+MINE:
    n,f,decl,old,new=v
    s=open(f'{C}/{f}').read(); i=s.index(decl); j=s.find('\n///|\n',i); j=len(s) if j<0 else j; p=s[i:j]
    if s.count(decl)!=1 or p.count(old)!=1: print('BAD PATTERN',n,s.count(decl),p.count(old),flush=True); continue
    open(f'{C}/{f}','w').write(s[:i]+p.replace(old,new)+s[j:])
    try: say(n,TARGETS if n.startswith('own') else ['native'])
    finally: open(f'{C}/{f}','w').write(s)
