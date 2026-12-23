import sys
v=sys.argv[1]
def sub(p,after,old,new):
    s=open(p,encoding='utf-8').read(); a=s.index(after); e=s.find('\n///|',a); e=len(s) if e<0 else e
    b=s[a:e]; assert b.count(old)==1,(p,after,old,b.count(old)); open(p,'w',encoding='utf-8').write(s[:a]+b.replace(old,new)+s[e:])
P='src/runtime/protocol.mbt'; C='src/computations/count.mbt'
RAW='''
///|
/// Variant for an acceptance check: a write that asks no rule.
pub async fn ComputationContext::write_unasked(
  self : ComputationContext,
  _cap : @kernel.Cap,
  key : String,
) -> Unit raise RuntimeError {
  self.write(_ => (), async fn(tx, _) raise RuntimeError {
    self.storage.set_global_value_in_tx(
      @kernel.Cap::mint(),
      tx,
      key,
      @driver.SqlValue::Int(1L),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}
'''
FULL='pub impl @runtime.ComputationHandle for CountHandle with fn compute_full('
AT='  self.trace.record_full_recompute()\n'
if v=='V1':
    sub(P,'pub async fn ComputationContext::create_owned_relation(','''    self.authorize_write(
      RelationLinks(relation=relation_name, columns=given_columns(properties)),
    )
''','')
elif v=='V2':
    open(P,'a',encoding='utf-8').write(RAW)
    sub(C,FULL,AT,AT+'  ctx.write_unasked(@kernel.Cap::mint(), "variant")\n')
elif v=='V3':
    s='''    self.storage.delete_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      written,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
'''
    ask='    self.authorize_write(EntityRows(entity=entity_name, columns=[]))\n'
    sub(P,'pub async fn ComputationContext::delete_owned_entity(',ask+s,'    let rows = '+s.lstrip()+ask+'    rows\n')
elif v=='V4':
    open(P,'a',encoding='utf-8').write(RAW)
    sub(C,FULL,AT,AT+'''  ctx.write_unasked(@kernel.Cap::mint(), "variant")
  @runtime.authorize_computation_write(
    @kernel.Cap::mint(),
    schema=ctx.schema(),
    table_map=ctx.table_map(@kernel.Cap::mint()),
    owner=None,
    request=@runtime.ComputationWriteRequest::GlobalValue(key="variant"),
  )
''')
elif v=='V5':
    T='src/computations/trace_and_callbacks.mbt'; S='src/computations/state_machine.mbt'
    sub(T,'pub type StateMutationFn = async (','  @runtime.ComputationContext,\n','  @runtime.ComputationContext,\n  &@driver.TransactionConn?,\n')
    sub(T,'fn ComputationCallbacks::get_state_mutation(','(ctx, from, to, event) =>','(ctx, tx, from, to, event) =>')
    sub(T,'fn ComputationCallbacks::get_state_mutation(','f(lent, from, to, event)','f(lent, tx, from, to, event)')
    s=open(S,encoding='utf-8').read()
    assert s.count('mut_fn(ctx, None, init_state, None)')==1 and s.count('          mut_fn(\n            ctx,\n')==1
    s=s.replace('mut_fn(ctx, None, init_state, None)','mut_fn(ctx, None, None, init_state, None)').replace('          mut_fn(\n            ctx,\n','          mut_fn(\n            ctx,\n            None,\n')
    open(S,'w',encoding='utf-8').write(s)
    import glob,re
    for f in glob.glob('src/**/*_test.mbt',recursive=True)+glob.glob('src/**/*_wbtest.mbt',recursive=True):
        s=open(f,encoding='utf-8').read()
        t=re.sub(r'(register_state_mutation\((?:[^()]|\n)*?(?:async fn)?\(\s*)(_?ctx),',r'\1\2, _tx,',s)
        if t!=s: open(f,'w',encoding='utf-8').write(t)
