import json,re,sys
R=sys.argv[1]+'/'
C='src/runtime/controller.mbt';BT='src/runtime/business_transaction.mbt';S='src/runtime/scheduler.mbt';CO='src/runtime/compliance.mbt'
K=["src/business_transaction_dispatch_isolation_test.mbt","src/runtime/business_transaction_known_secrets_test.mbt","src/runtime/computation_step_secrets_test.mbt","src/runtime/dispatch_event_secrets_test.mbt","src/runtime/business_transaction_scope_lifecycle_test.mbt","src/runtime/v21_secret_pii_runtime_test.mbt","src/runtime/v21_idempotency_replay_test.mbt","src/runtime/v2_compliance_secret_pii_test.mbt"]
vs=[]
def v(n,*ed): vs.append({"name":n,"edits":[{"file":f,"old":o,"new":w} for f,o,w in ed],"killers":K})
v("B1 only the first event of a failed attempt is registered",(C,'''      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map,
        events,
        secret_values,
      )
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)''','''      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map,
        if events.is_empty() { [] } else { [events[0]] },
        secret_values,
      )
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)'''))
v("B2 the values are registered after the error is redacted",(C,'''    err => {
      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map,
        events,
        secret_values,
      )
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
    }''','''    err => {
      let clean = sanitize_runtime_error_with_keys(
        err, secret_keys, secret_values,
      )
      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map,
        events,
        secret_values,
      )
      raise clean
    }'''))
v("B3 the values of the old rows are not registered",(CO,'''    match ev.old_record {
      Some(rec) =>
        append_record_secret_values(plan, table_map, ev.record_name, rec, out)
      None => ()
    }
  }
}''','''  }
}'''))
v("B4 a dispatch in a transaction works on a copy of the list",(BT,"  let secret_values = self.known_secret_values\n","  let secret_values = self.known_secret_values.copy()\n"))
v("B5 the event source does not register the values of its events when it ends well",(C,'''          collect_secret_values_from_events(
            self.schema.plan(),
            self.storage.table_map,
            events,
            secret_values,
          )
          let clean_after_dispatch_context''','''          let clean_after_dispatch_context'''))
v("B6 the context a dispatch keeps for a replay is redacted before its events are registered",(C,'''  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map,
    events,
    secret_values,
  )
  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, secret_values,
  )
''','''  let clean_after_dispatch_context = redact_json_map_secrets(
    after_dispatch_context, secret_keys, secret_values,
  )
  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map,
    events,
    secret_values,
  )
'''))
v("B7 the interaction event of a dispatch is lost to the list when it fails",(C,'''      event_data,
      events,
      now_ms,
    )
    let id = match event_rec.id() {''','''      event_data,
      [],
      now_ms,
    )
    let id = match event_rec.id() {'''))
v("B8 a failed attempt tells nobody that it was rolled back",(C,"  errdefer self.notify_rollback(tx.tx_id())\n  self.with_attempt_events(","  self.with_attempt_events("))
v("J1 a refusal is skipped inside a savepoint",(BT,"    if !isolation_satisfies(self.isolation, required) {","    if !isolation_satisfies(self.isolation, required) && self.savepoint_seq == 0 {"))
v("J2 an internal dispatch is never refused",(BT,"    if !isolation_satisfies(self.isolation, required) {","    if !isolation_satisfies(self.isolation, required) && internal_credential is None {"))
v("J3 a Get is never refused",(BT,"    if !isolation_satisfies(self.isolation, required) {","    if !isolation_satisfies(self.isolation, required) &&\n      interaction.action.kind != @core.ActionKind::Get {"))
v("J4 the refusal comes after the savepoint and the claim",(BT,"    if !isolation_satisfies(self.isolation, required) {","    if !isolation_satisfies(self.isolation, required) {\n      if resolve_idempotency_participation(\n          self.controller.schema,\n          interaction,\n          ctx,\n        )\n        is Some((ns, key)) {\n        let _ = self.controller.storage.claim_dispatch_idempotency_in_tx(\n          @kernel.Cap::mint(),\n          self.tx,\n          ns,\n          key,\n          now_ms,\n        ) catch {\n          err => raise RuntimeError::Storage(err)\n        }\n      }"))
v("J5 a refusal does not abort under Abort",(BT,'''        BusinessTransactionOnDispatchError::Abort => {
          self.aborted = true''','''        BusinessTransactionOnDispatchError::Abort => {
          self.aborted = !(lifted is RuntimeError::InsufficientIsolation(..))'''))
for x in vs:
    for e in x['edits']:
        n=open(R+e['file']).read().count(e['old'])
        if n!=1: sys.exit(f"{x['name']}: {n}")
json.dump({"files":[],"variants":vs},open(sys.argv[2],'w'),indent=1,ensure_ascii=False); print(len(vs))
