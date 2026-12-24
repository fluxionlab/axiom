#!/usr/bin/env python3
# Contract 1 A, paragraph (5), the item of M-04 step (1) (design D-04, D-08, D-11): an outsider module in a scratch
# workspace next to the axiom tree of <rev>. Same harness as evidence/cycle-34/outsider.py (attack must fail
# `moon check` with every error located in the attacker's own file; controls must compile); the workspace lives
# under this role's scratch directory.
#   S1 the self-built Scheduler running a handle of the outsider's own choosing: the outsider implements
#      ComputationHandle (target: a fact entity "E", full computation writes one row of "E" through
#      ComputationContext::create_owned_entity), builds a Scheduler over it with Scheduler::new_with_schema, and runs
#      it with initialize_all and propagate against an ERStorage it built itself (ERStorage::new is not gated, D-03)
#      inside a transaction on a driver it opened itself. On the base commit this compiles (the attack is expressible);
#      after the step it must fail at the constructor and at both run calls.
#   S2 one call per gated Scheduler symbol (the two constructors and the four run methods), the capability left out:
#      one error line per call. S2-ctl: the same six calls with `panic()` in the capability position compile, so the
#      errors of S2 come from the capability alone (a type-checking control, never run).
#   S3 one call per gated Controller pipeline method (run_in_retryable_framework_transaction,
#      propagate_mutations_in_tx, propagate_mutations_with_phase1_in_tx, notify_before_commit_in_tx,
#      claim_idempotency_in_tx, finish_idempotency_in_tx), the capability left out: one error line per call.
#      S3-ctl: the same six calls with `panic()` in the capability position compile.
#   P1 control that must compile: writing only through Controller::dispatch.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-35/outsider-m04.py <rev> <native|js> [base]
#   with `base` the expectations of S1-S3 are reversed to "compiles" (the base commit has no capability parameter;
#   S2-ctl and S3-ctl are skipped there because `panic()` in the capability position does not type-check against the
#   old signatures).
import os, re, shutil, subprocess, sys
rev, target = sys.argv[1], sys.argv[2]
base = len(sys.argv) > 3 and sys.argv[3] == 'base'
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
W = f'/private/tmp/claude-501/s/189661908435/scratchpad/c35-worker/outsider/ws-{rev}-{target}'
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/storage', 'fluxionlab/axiom/runtime', 'fluxionlab/axiom/driver', 'fluxionlab/axiom/core', 'fluxionlab/axiom']
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}{" (base expectations)" if base else ""}')

def run(name, code, expect):
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in BASE) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    in_attacker = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    elsewhere = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and in_attacker and not elsewhere)
    print(f'=== {name} (expect: {expect}) moon check exit={p.returncode}; errors in attacker file {len(in_attacker)}, elsewhere {len(elsewhere)} -> {"OK" if ok else "FAIL"}')
    if in_attacker:
        print(f'    error codes {sorted(set(e[0] for e in in_attacker))}; attacker lines {sorted(set(int(e[2]) for e in in_attacker))}')
    for m in re.findall(r'This function has type [^\n]*', out)[:2]:
        print('    | ' + m[:230])
    if p.returncode != 0 and not errs:
        print('    | ' + out.strip()[:600].replace('\n', '\n    | '))
    return ok, in_attacker

def line_of(code, marker):
    return [i + 1 for i, l in enumerate(code.split('\n')) if l.rstrip().endswith(marker)]

def per_line(name, code, markers, expect_reject):
    ok, errs = run(name, code, 'rejected in attacker code' if expect_reject else 'compiles')
    if not expect_reject:
        return ok
    lines = set(int(e[2]) for e in errs)
    allok = ok
    for mk in markers:
        ln = line_of(code, mk)
        hit = len(ln) == 1 and ln[0] in lines
        allok = allok and hit
        print(f'    {mk} line {ln}: {"error" if hit else "NO ERROR"}')
    return allok

results = []
HANDLE = '''///|
priv struct Mine {}

///|
impl @runtime.ComputationHandle for Mine with fn id(_self) {
  "mine"
}

///|
impl @runtime.ComputationHandle for Mine with fn target(_self) {
  @runtime.ComputationTarget::Entity("E")
}

///|
impl @runtime.ComputationHandle for Mine with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for Mine with fn data_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for Mine with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for Mine with fn plan_incremental(_self, _event) {
  @runtime.IncrementalPlan::Incremental([], false)
}

///|
impl @runtime.ComputationHandle for Mine with fn resolve_target_ids(_self, _ctx, _event) {
  []
}

///|
impl @runtime.ComputationHandle for Mine with fn compute_full(_self, ctx, _host_id) {
  let _ = ctx.create_owned_entity("E", {}, [])
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for Mine with fn compute_incremental(_self, _ctx, _event, _host_id, _last) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for Mine with fn apply_event(_self, _ctx, _event, _host_id, _last) {
  @runtime.ComputationOutput::Skip
}
'''
S1 = HANDLE + '''
///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let mine : &@runtime.ComputationHandle = Mine::{  }
  let sched = @runtime.Scheduler::new_with_schema([mine], schema) // CTOR
  let tx = driver.begin_transaction(@driver.IsolationLevel::Serializable)
  sched.initialize_all(storage, tx, 0L, []) // INIT
  sched.propagate(storage, tx, 0L, [], []) // PROP
  driver.commit(tx)
}
'''
results.append(per_line('S1-self-built-Scheduler-runs-own-handle', S1, ['// CTOR', '// INIT', '// PROP'], not base))

# S1-run (base only): the same composition as a test that runs. Entity "E" has no computation binding in the schema;
# the outsider's handle claims it as its target and writes one row of it through the self-built Scheduler.
S1_RUN_TEST = '''///|
async test "outsider writes an undeclared entity through a self-built Scheduler" {
  let e = @core.Entity::new("E", properties=[@core.Property::string("code", nullable=true)])
  let schema = @core.Schema::new(entities=[e])
  let drv = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = drv
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let mine : &@runtime.ComputationHandle = Mine::{  }
  let sched = @runtime.Scheduler::new_with_schema([mine], schema)
  let tx = driver.begin_transaction(@driver.IsolationLevel::Serializable)
  sched.initialize_all(storage, tx, 0L, [])
  driver.commit(tx)
  let rows = storage.find(driver, "E")
  println("rows of E after the self-built Scheduler ran: \\{rows.length()}")
  assert_eq(rows.length(), 1)
}
'''
if base:
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in BASE) + '}\n\nimport {\n  "moonbitlang/core/async",\n} for "wbtest"\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write(HANDLE)
    open(W + '/outsider/src/x/x_wbtest.mbt', 'w').write(S1_RUN_TEST)
    p = subprocess.run(['moon', '-C', 'outsider', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    ok = p.returncode == 0 and 'passed: 1, failed: 0' in out
    print(f'=== S1-run-on-base (expect: the attack writes 1 row) moon test exit={p.returncode} -> {"OK" if ok else "FAIL"}')
    for l in [l for l in out.split('\n') if re.search(r'Total tests|rows of E|Error|failed', l)][:8]:
        print('    | ' + l[:230])
    os.remove(W + '/outsider/src/x/x_wbtest.mbt')
    results.append(ok)

def s2(cap):
    c = 'panic(), ' if cap else ''
    return '''///|
pub async fn go(
  s : @runtime.Scheduler,
  hs : Array[&@runtime.ComputationHandle],
  schema : @core.Schema,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
) -> Unit raise {
  let _ = @runtime.Scheduler::new(%shs) // NEW
  let _ = @runtime.Scheduler::new_with_schema(%shs, schema) // NEWS
  s.initialize_all(%sstorage, tx, 0L, []) // IA
  s.initialize_all_with_async_hooks(%sstorage, tx, 0L, [], []) // IAA
  s.propagate(%sstorage, tx, 0L, [], []) // PR
  s.propagate_with_async_hooks(%sstorage, tx, 0L, [], [], []) // PRA
}
''' % ((c,) * 6)
results.append(per_line('S2-each-gated-Scheduler-symbol (capability left out)', s2(False),
                        ['// NEW', '// NEWS', '// IA', '// IAA', '// PR', '// PRA'], not base))
if not base:
    results.append(per_line('S2-ctl-same-six-calls-with-panic()-in-the-capability-position', s2(True), [], False))

def s3(cap):
    c = 'panic(), ' if cap else ''
    return '''///|
pub async fn go(c : @runtime.Controller, tx : &@driver.TransactionConn) -> Unit raise {
  let _ = c.run_in_retryable_framework_transaction(%s"op", async fn(_tx, _iso, _n) { () }) // RR
  c.propagate_mutations_in_tx(%stx, []) // PM
  c.propagate_mutations_with_phase1_in_tx(%stx, []) // PM1
  c.notify_before_commit_in_tx(%stx, []) // NB
  c.claim_idempotency_in_tx(%stx, "ns", "k") // CI
  c.finish_idempotency_in_tx(%stx, "ns", "k") // FI
}
''' % ((c,) * 6)
results.append(per_line('S3-each-gated-Controller-pipeline-method (capability left out)', s3(False),
                        ['// RR', '// PM', '// PM1', '// NB', '// CI', '// FI'], not base))
if not base:
    results.append(per_line('S3-ctl-same-six-calls-with-panic()-in-the-capability-position', s3(True), [], False))

results.append(run('P1-write-only-through-dispatch', '''///|
pub async fn go(c : @runtime.Controller) -> Unit raise {
  let _ = c.dispatch("CreateThing", @runtime.InteractionContext::new(user_id=Some("u")))
}
''', 'compiles')[0])
nf = sum(1 for r in results if not r)
print('cases', len(results), 'failures', nf)
sys.exit(1 if nf else 0)
