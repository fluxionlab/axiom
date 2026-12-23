import json
W='/private/tmp/claude-501/s/189661908435/scratchpad/c55b-worker/'
E='docs/write-surface-closure/evidence/cycle-55/lane-b/variants/'
BT='src/runtime/business_transaction.mbt';C='src/runtime/controller.mbt';S='src/runtime/scheduler.mbt';M='src/migration/computation_writes.mbt'
vs=[]
def v(name,*ed): vs.append({"name":name,"edits":[{"file":f,"old":o,"new":n} for f,o,n in ed],"killers":[]})
collect='''      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map,
        events,
        secret_values,
      )
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
'''
v("G1 a failed attempt does not register the values of its events",(C,collect,"      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)\n"))
v("G2 the error of an attempt is not redacted where its events are registered",(C,collect,collect.replace("raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)","raise err")))
v("G3 what the phase 1 hooks returned is recorded only when all ends well",
  (C,"  // Also when a hook or the propagation fails\n  defer events.append(phase1_wave)\n",""),
  (C,'''      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
    )
  }
}

///|
/// Executes an `ExecutionMode::ReadOnlyQuery`''','''      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
    )
  }
  events.append(phase1_wave)
}

///|
/// Executes an `ExecutionMode::ReadOnlyQuery`'''))
er="        // Also when the erasure fails half way\n        defer events.append(erase_events)\n"
v("G4 the events of the erasure are recorded only when it ends well",(C,er,""),
  (C,"      for desc in erase_blobs {","      events.append(erase_events)\n      for desc in erase_blobs {"))
v("G5 the events of the erasure are not recorded",(C,er,""))
v("G6 an event source registers its events only when it ends well",
  (C,'''        self.with_attempt_events(secret_keys, secret_values, async fn(
          events,
        ) raise RuntimeError {
          match participation {''','''        self.with_attempt_events(secret_keys, secret_values, async fn(
          _given,
        ) raise RuntimeError {
          let events : Array[@storage.RecordMutationEvent] = []
          match participation {'''))
v("G7 what a computation wrote through its context is lost when it fails",(S,"    events.append(ctx.take_recorded_events(@kernel.Cap::mint()))\n",""))
v("G8 the hosts created for a group are lost when the step fails",(S,"    events.append(auto_created_events)\n",""))
ini='''                let emitted : Array[@storage.RecordMutationEvent] = []
                errdefer events.append(emitted)
                apply_computation_output('''
s=open(S).read(); i=s.index(ini); j=s.index(ini,i+1)
def around(p,back):
    a=s.rfind(back,0,p); return s[a:p+len(ini)]
o1=around(i,"        ComputationTarget::Property(entity~, property~) => {"); o2=around(j,"        ComputationTarget::Properties(record~, properties~) => {")
line="                errdefer events.append(emitted)\n"
v("G9 the step that initializes one column of a new row keeps its events when it fails",(S,o1,o1.replace(line,"")))
v("G10 the step that initializes several columns of a new row keeps its events when it fails",(S,o2,o2.replace(line,"")))
v("G11 the step for one event keeps its events when it fails",(S,"        errdefer events.append(emitted)\n        match handle.kind() {","        match handle.kind() {"))
v("G12 the step for a batch keeps its events when it fails",(S,"          errdefer events.append(written)\n",""))
v("G13 an attempt that ends well does not register the values of its events",(C,'''  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map,
    events,
    secret_values,
  )
  let clean_after_dispatch_context = redact_json_map_secrets(''','''  let clean_after_dispatch_context = redact_json_map_secrets('''))
v("G14 what is kept for a replay is not redacted by values",(C,'''  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, secret_values,
  )

  if !defer''','''  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, [],
  )

  if !defer'''))
v("G15 the after_dispatch context of a dispatch in a transaction is redacted twice by names only",
  (BT,"      final_after_ctx, secret_keys, secret_values,","      final_after_ctx, secret_keys, [],"),
  (C,'''  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, secret_values,
  )

  if !defer''','''  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, [],
  )

  if !defer'''))
own='''  let secret_values = self.known_secret_values
'''
v("K1 the values of a dispatch do not reach the transaction",(BT,own,"  let secret_values = self.known_secret_values.copy()\n"))
v("K4 a dispatch redacts by its own values only",(BT,own,"  let secret_values : Array[String] = []\n  defer self.known_secret_values.append(secret_values)\n"))
v("K5 the payload of a dispatch in a transaction is not registered",(BT,"  secret_values.append(collect_secret_values_from_context(ctx, secret_keys))\n",""))
v("AV2 only a dispatch that ends well reports its values",(BT,own,"  let secret_values = self.known_secret_values.copy()\n"),
  (BT,"    let redacted_events = self.controller.redact_mutation_events(final_events)\n","    self.known_secret_values.append(secret_values)\n    let redacted_events = self.controller.redact_mutation_events(final_events)\n"))
v("H1 the events the phase 1 hooks return are not recorded",(C,"  defer events.append(phase1_wave)\n  for hook in self.hooks {","  let seeds : Ref[Int] = Ref(0)\n  defer {\n    for i = seeds.val; i < phase1_wave.length(); i = i + 1 {\n      events.push(phase1_wave[i])\n    }\n  }\n  for hook in self.hooks {"),
  (C,"  if phase1_wave.length() > 0 {\n    sched","  seeds.val = phase1_wave.length()\n  if phase1_wave.length() > 0 {\n    sched"))
v("H2 what the phase 1 wave writes is not recorded",(C,"  defer events.append(phase1_wave)\n",""),
  (C,"  if phase1_wave.length() > 0 {\n    sched","  if phase1_wave.length() > 0 {\n    events.append(phase1_wave)\n    sched"))
v("H3 the phase 1 wave keeps no full old records",(C,'''      phase1_wave,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
    )
  }
}''','''      phase1_wave,
      self.hooks,
      self.async_hooks,
    )
  }
}'''))
prev=json.load(open('docs/write-surface-closure/evidence/cycle-54/lane-b-step5-acceptor/variants/mine.json'))
for x in prev['variants']:
    if x['name'][:4] in('AV1 ','AV6 ','AV7 '): vs.append({"name":x['name'],"edits":x['edits'],"killers":[]})
files=["src/runtime/business_transaction_known_secrets_test.mbt","src/runtime/dispatch_event_secrets_test.mbt","src/runtime/computation_step_secrets_test.mbt","src/runtime/business_transaction_scope_lifecycle_test.mbt"]
json.dump({"files":files,"variants":vs},open(E+'group1.json','w'),indent=1,ensure_ascii=False)
g1={x['name'] for x in vs}; g1e={json.dumps(x['edits']) for x in vs}
vs=[]
ref='''    if !isolation_satisfies(self.isolation, required) {'''
v("I1 a dispatch is never refused",(BT,ref,"    if !isolation_satisfies(self.isolation, required) && false {"))
v("I2 only the compiled plan is compared, not the raise for a handler",(BT,'''    let required = self.controller.resolve_dispatch_isolation(
        interaction,
        plan_opt,
        DispatchOptions::default(),
      ).isolation
''','''    let required = match plan_opt {
      Some(plan) =>
        resolve_plan_isolation(plan.isolation, DispatchOptions::default()).isolation
      None => DispatchOptions::default().isolation
    }
'''))
v("I3 a dispatch that needs just the isolation there is is refused",(C,"    (Serializable, _) | (_, ReadCommitted) => true\n    (ReadCommitted, Serializable) => false","    (Serializable, ReadCommitted) => true\n    (a, b) => a == ReadCommitted && b == ReadCommitted"))
v("I4 every dispatch in a ReadCommitted transaction is refused",(C,"    (Serializable, _) | (_, ReadCommitted) => true\n    (ReadCommitted, Serializable) => false","    (Serializable, _) => true\n    (ReadCommitted, _) => false"))
v("I5 the two isolations of the error are exchanged",(BT,"        required~,\n        actual=self.isolation,","        required=self.isolation,\n        actual=required,"))
v("I6 the error has the interaction for the name of the transaction",(BT,"        business_transaction_name=self.name,\n      )\n    }\n\n    let participation","        business_transaction_name=interaction_name,\n      )\n    }\n\n    let participation"))
s=open(C).read()
arm='''    RuntimeError::InsufficientIsolation(
      interaction~,
      required~,
      actual~,
      business_transaction_name~,
    ) =>
      RuntimeError::InsufficientIsolation(
        interaction~,
        required~,
        actual~,
        business_transaction_name~,
      )
'''
pre="        business_transaction_name~,\n        message~,\n      )\n"
i=s.index(arm); j=s.index(arm,i+1)
def tail(p): 
    a=p+len(arm); return arm+s[a:s.index("    other =>",a)+260]
v("I7 the kind of the error is lost on the way out of a dispatch",(C,tail(i),tail(i)[len(arm):]))
v("I8 the kind of the error is lost when a condition raises it",(C,tail(j),tail(j)[len(arm):]))
v("I9 the refusal comes after the handler has run",(BT,ref,"    if false {"),(BT,"        self.tx.release_savepoint(sp_name) catch {\n          err => raise RuntimeError::Driver(err)\n        }\n        final_ev_id",'''        if !isolation_satisfies(self.isolation, required) {
          self.tx.release_savepoint(sp_name) catch {
            err => raise RuntimeError::Driver(err)
          }
          raise RuntimeError::InsufficientIsolation(
            interaction=interaction_name,
            required~,
            actual=self.isolation,
            business_transaction_name=self.name,
          )
        }
        self.tx.release_savepoint(sp_name) catch {
          err => raise RuntimeError::Driver(err)
        }
        final_ev_id'''))
v("I10 a top-level dispatch does not raise the isolation for a handler",(C,'''      resolve_plan_isolation(
        self.dispatch_static_isolation(interaction, plan.isolation),
        options,
      )''','''      resolve_plan_isolation(plan.isolation, options)'''))
v("D1 only 1 deletes a row (both)",(S,"    @driver.SqlValue::Int(n) => n != 0L\n    _ => false","    @driver.SqlValue::Int(n) => n == 1L\n    _ => false"))
v("D2m a rebuild has a rule of its own: only 1 deletes a row",(M,"@runtime.is_hard_deletion_truthy(value) {","(value is (Bool(true) | Int(1L))) {"))
v("D3 no integer deletes a row (both)",(S,"    @driver.SqlValue::Int(n) => n != 0L\n    _ => false","    _ => false"))
json.dump({"files":["src/business_transaction_dispatch_isolation_test.mbt","src/handler_dispatch_isolation_test.mbt","src/migration/hard_delete_output_wbtest.mbt"],"variants":vs},open(E+'group2.json','w'),indent=1,ensure_ascii=False)
raw=json.load(open(W+'again-raw.json')); out=[];names=set()
for x in raw:
    if x['name'].startswith('F1 ') or x['name'].startswith('AV1 '): continue
    # the same variant is listed under two names in two steps
    x['name']=x['name'].strip()
    if x['name'] in names: x['name']+=' (2)'
    assert x['name'] not in names; names.add(x['name']); out.append(x)
files=json.load(open('docs/write-surface-closure/evidence/cycle-54/lane-b-step5/variants/again.json'))['files']
json.dump({"files":files,"variants":out},open(E+'again.json','w'),indent=1,ensure_ascii=False)
for f in('group1','group2','again'):
    d=json.load(open(E+f+'.json')); print(f,len(d['variants']))
    for x in d['variants']:
        for e in x['edits']:
            t=open(e['file']).read()
            if t.count(e['old'])!=1: print("  BAD",x['name'],t.count(e['old']))
s=open(C).read()
o='''      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
  }
}
'''
import re
ps=[m.start() for m in re.finditer(re.escape(o),s)]
def ctx_(p):
    n=200
    while s.count(s[p:p+n])!=1: n+=50
    return s[p:p+n]
print(len(ps),[s[:p].count('\n')+1 for p in ps])
g2=[x for x in json.load(open(E+'group1.json'))['variants'] if x['name'].startswith('G2 ')][0]['edits']
av1=[x for x in json.load(open(E+'group1.json'))['variants'] if x['name'].startswith('AV1 ')][0]['edits']
vs=[]
vs.append({"name":"G2+AV1 an aborted dispatch hands the body its error unredacted, neither inside nor outside","edits":g2+av1,"killers":[]})
last=ps[-2:]
for lab,p in zip(("G2+T a top-level dispatch hands out its error unredacted, neither inside nor outside","G2+E the same for an event source"),last):
    a=ctx_(p); b=a.replace("sanitize_runtime_error_with_keys(err, secret_keys, secret_values)","err",1)
    vs.append({"name":lab,"edits":g2+[{"file":C,"old":a,"new":b}],"killers":[]})
for x in vs:
    for e in x['edits']: assert open(e['file']).read().count(e['old'])==1
json.dump({"files":files and json.load(open(E+'group1.json'))['files'],"variants":vs},open(E+'group1b.json','w'),indent=1,ensure_ascii=False)
