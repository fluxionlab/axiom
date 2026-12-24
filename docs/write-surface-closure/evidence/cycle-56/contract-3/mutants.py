"""Negative controls of contract3.sh: one change at a time, committed in a clone, must make it leave non-zero (V10 must not).
usage (root of a clone made for this, on a branch named t): python3 mutants.py <scratch-dir>"""
import subprocess,re,sys
K='docs/write-surface-closure/evidence/cycle-56/contract-3/'; T='docs/write-surface-closure/test-changes.md'
def sh(c): return subprocess.run(c,shell=True,capture_output=True,text=True)
def sub(f,a,b,n=1):
    s=open(f).read(); assert a in s,(f,a); open(f,'w').write(s.replace(a,b,n))
def dele(f,pat):
    s=open(f).read(); t,n=re.subn(pat,'',s,count=1,flags=re.S|re.M); assert n,(f,pat); open(f,'w').write(t)
M={
'V1 an assertion of an untouched unit turned round':lambda:sub('src/storage/storage_test.mbt','assert_eq(','assert_not_eq('),
'V2 an assertion taken out of a rewritten unit':lambda:sub('src/runtime/v21_transactional_audit_test.mbt','  assert_eq(bt_audit_calls.val, 1)\n',''),
'V3 a block of an existing file removed':lambda:dele('src/runtime/v2_update_policy_pushdown_test.mbt',r'^///\|\n(?:async )?test "[^\n]*\n.*?^\}\n'),
'V4 a new test file nobody registered':lambda:open('src/runtime/zz_nobody_test.mbt','w').write('///|\ntest "zz" {\n\n}\n'),
'V5 an assertion a disposition rests on, taken out of the new file it moved to':lambda:sub('src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt','  assert_eq(rearmed_blind.generation_fence, 13L)\n',''),
'V6 the disposition of one unit taken out of test-changes.md':lambda:dele(T,r'^\| M6-22 \| 播种[^\n]*\n'),
'V7 the host of an internal state key changed':lambda:sub('src/computations/numeric_agg_contract_test.mbt','host_id=None','host_id=Some("x")'),
'V8 the described cause of a place taken out of test-changes.md':lambda:sub(T,'await_other_side','wait_for_the_other',99),
'V9 an existing test file deleted':lambda:sh('git rm -q src/computations/numeric_agg_contract_test.mbt'),
'V10 only the wait of the other lane\'s file changed (must stay as expected)':lambda:sub('src/runtime/business_transaction_running_read_test.mbt','///|\n','///|\n/// changed\n'),
}
for k,f in M.items():
    sh('git checkout -q -f t && git clean -fdq'); f(); sh('git add -A && git commit -qm m'); 
    r=sh('bash '+K+'contract3.sh '+sys.argv[1])
    fl=[l for l in r.stdout.split('\n') if l.startswith('FAIL')]
    print(f'{k}: exit {r.returncode}, {len(fl)} failure(s)'); [print('    '+l[:220]) for l in fl[:4]]
    if r.returncode and not fl: print(r.stderr[-600:])
    sh('git reset -q --hard HEAD~1')
