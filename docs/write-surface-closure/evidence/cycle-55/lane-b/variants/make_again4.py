import json
C='src/runtime/controller.mbt';M='src/migration/computation_writes.mbt';S='src/runtime/scheduler.mbt'
E='docs/write-surface-closure/evidence/cycle-55/lane-b/variants/'
hd=['src/migration/hard_delete_output_wbtest.mbt','src/migration/recompute_write_authorization_wbtest.mbt']
vs=[]
def v(n,k,*ed): vs.append({"name":n,"edits":[{"file":f,"old":o,"new":w} for f,o,w in ed],"killers":k})
old='''  if !should_skip_propagation {
    sched.propagate_with_async_hooks(
      @kernel.Cap::mint(),
      self.storage,
      tx,
      now_ms,
'''
v("P1 the rows of a dispatch's computations take the clock at the propagation [cycle-54/lane-a-fix-acceptor/variants/re-again.json]",['src/now_ms_default_insert_paths_test.mbt'],(C,old,old.replace('      now_ms,','      self.clock.now_ms(),')))
v("E2 a false value deletes too [cycle-53/lane-b-acceptor/variants/variants-own.json]",hd,(S,"    @driver.SqlValue::Bool(true) => true\n    @driver.SqlValue::Int(n) => n != 0L","    @driver.SqlValue::Bool(_) => true\n    @driver.SqlValue::Int(n) => n != 0L"))
v("P1m NULL deletes [cycle-53/lane-b-m06-acceptor/variants/own-migration.json]",hd,(S,"    @driver.SqlValue::Int(n) => n != 0L\n","    @driver.SqlValue::Int(n) => n != 0L\n    @driver.SqlValue::Null => true\n"))
v("H01 a patch with _isDeleted_ sets the column [cycle-53/lane-b/variants.json]",hd,(M,"@runtime.is_hard_deletion_truthy(value) {","@runtime.is_hard_deletion_truthy(value) && false {"))
v("W10 a refusal is not that of the computation [cycle-53/lane-b/variants.json]",hd,(M,"raise MigrationError::Runtime(@runtime.output_write_error(owner.id, err))","raise MigrationError::Runtime(err)"))
ks=['src/runtime/business_transaction_known_secrets_test.mbt']
vs.append({**[x for x in json.load(open(E+'group1.json'))['variants'] if x['name'].startswith('AV1 ')][0],"killers":ks})
for x in vs:
    for e in x['edits']: assert open(e['file']).read().count(e['old'])==1,(x['name'])
json.dump({"files":ks,"variants":vs},open(E+'again4.json','w'),indent=1,ensure_ascii=False)
print(len(vs))
