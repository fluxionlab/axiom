import re
n=0
for p in ['src/computation_context_kept_test.mbt','src/runtime/business_transaction_scope_kept_test.mbt','src/runtime/business_transaction_cancelled_test.mbt','src/computations/sequence_reserve_transaction_test.mbt']:
    s=open(p).read(); a='@async.with_timeout(60000, error=never, async fn() {'
    assert s.count(a)==1,p
    # a watchdog of 3 s which says so when it fires
    s=s.replace(a,'errdefer (if !@async.is_being_cancelled() { println("ZZ watchdog \\{loc}") })\n  @async.with_timeout(3000, error=never, async fn() {' if re.search(r'loc~ : SourceLoc',s[max(0,s.index(a)-400):s.index(a)]) else 'errdefer (if !@async.is_being_cancelled() { println("ZZ watchdog '+p.split('/')[-1]+'") })\n  @async.with_timeout(3000, error=never, async fn() {')
    open(p,'w').write(s); n+=1
print(n)
