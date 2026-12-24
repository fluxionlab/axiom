"""The acceptor's own changes, one at a time, committed in a clone, against contract3.sh.
usage (root of a clone made for this, on a branch named t): python3 -I sabotage.py <scratch-dir>"""
import subprocess,re,sys
K='docs/write-surface-closure/evidence/cycle-56/contract-3/'; T='docs/write-surface-closure/test-changes.md'
sh=lambda c: subprocess.run(c,shell=True,capture_output=True,text=True)
def rd(f): return open(f).read()
def wr(f,s): open(f,'w').write(s)
def sub(f,pat,rep,nth=0):
    s=rd(f); ms=list(re.finditer(pat,s,re.M)); assert len(ms)>nth,(f,pat); m=ms[nth]; wr(f,s[:m.start()]+m.expand(rep)+s[m.end():]); return s[m.start():m.end()][:110]+'  =>  '+m.expand(rep)[:110]
AT='src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt'
SEQ='src/computations/v2_sequence_range_and_realtime_timer_test.mbt'
def rmblock(f,nth):
    s=rd(f); ms=list(re.finditer(r'^///\|\n(?:///[^\n]*\n|#[^\n]*\n)*(?:async )?test "[^\n]*\n.*?^\}\n',s,re.M|re.S)); m=ms[nth]; wr(f,s[:m.start()]+s[m.end():]); return re.search(r'test "[^"]*',m[0])[0][:110]
M=[
('X1 weaken: an equality of an untouched file becomes assert_true(true)','report',lambda:sub('src/storage/storage_test.mbt',r'^  assert_eq\([^\n]*\)$','  assert_true(true)')),
('X2 weaken: README, == 1 becomes >= 1','report',lambda:sub('README.mbt.md',r'assert_eq\(alpha\.length\(\), 1\)','assert_true(alpha.length() >= 1)')),
('X3 remove a block of an existing file','report',lambda:rmblock('src/runtime/v2_runtime_contracts_test.mbt',1)),
('X4 an unregistered file, in the package that wasm-gc also runs','report',lambda:(wr('src/core/zz_acceptor_wbtest.mbt','///|\ntest "zz" {\n  assert_eq(1, 1)\n}\n'),'src/core/zz_acceptor_wbtest.mbt')[1]),
('X5 notation K: the slot of the key becomes another slot','report',lambda:sub('src/computations/numeric_agg_contract_test.mbt',r'Average\(host_id=None\)','Sum(host_id=None)')),
('X6 notation T: the due time inside a request','report',lambda:sub(SEQ,r'(rt2_timer_request\(\s*"(?:[^()]|\([^()]*\))*?due_at_ms=)(\w+)',r'\g<1>1L')),
('X7 notation A: a key is read under the name of another attempt','report',lambda:sub('src/async_computations/async_concurrency_and_retry_test.mbt',r'(retry_state_key\("[^"]*)"',r'\1_other"',2)),
('X8 notation E: a message is dropped in an arm','report',lambda:sub('src/storage/driver_differential_fuzz_test.mbt',r'"OlderInternalState\(" \+ key \+ ":" \+ message \+ "\)"','"OlderInternalState(" + key + ")"')),
('X9 a payload that a rule puts back (restore_payloads): the marker becomes Skip','report',lambda:sub('src/runtime/runtime_test.mbt',r'ComputationOutput::Mutations\b','ComputationOutput::Skip')),
('X10 count of rows: the exact host becomes every host','report',lambda:sub('src/runtime/runtime_test.mbt',r'global:post_metric",\n','%",\n')),
('X11 the writer of a retained unit writes another value','report',lambda:sub('src/now_ms_default_insert_paths_test.mbt',r'\b42L\b','43L')),
('X12 an assertion a new file makes and nobody cites is removed','not reported (new files: registration only)',lambda:sub('src/computation_timer_test.mbt',r'^ *assert_eq\((?:.|\n)*?\)\n','')),
('X13 a block of a new file is removed','not reported (new files: registration only)',lambda:rmblock('src/computation_write_authorization_test.mbt',3)),
('X14 test-changes.md: the disposition of M6-14 becomes another of the four','not reported (the words are not judged)',lambda:sub(T,r'^(\| M6-14 \| 整个单元 \|.*?\| )随写面删除( \|)',r'\1留在测试支撑入口\2')),
('X15 test-changes.md: a new file loses its row','report',lambda:sub(T,r'^\| `src/computation_timer_test\.mbt` \|[^\n]*\n','')),
('X16 a test is skipped by an attribute','report',lambda:sub('src/storage/storage_test.mbt',r'^async test "','#skip("x")\nasync test "')),
]
only=sys.argv[2:] 
for k,want,f in M:
    if only and k.split()[0] not in only: continue
    sh('git checkout -q -f t && git clean -fdq')
    try: what=f()
    except Exception as e: print(k,'NOT APPLIED',repr(e)[:200]); continue
    sh('git add -A && git commit -qnm m')
    r=sh('bash '+K+'contract3.sh '+sys.argv[1]); fl=[l for l in r.stdout.split('\n') if l.startswith('FAIL')]
    n=re.search(r'wasm-gc / native / js: .* baseline, (.*) now',r.stdout)
    print(f'{k}\n    change: {what!r}\n    expected: {want}; got: exit {r.returncode}, {len(fl)} failure(s), blocks {n and n[1]}')
    for l in fl[:4]: print('    '+l.replace(sys.argv[1],'<scratch>')[:230])
    if r.returncode and not fl: print(r.stderr[-400:])
    sh('git reset -q --hard HEAD~1')
