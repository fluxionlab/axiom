#!/usr/bin/env python3
# Contract 1 A, paragraph (5), the item of M-04 step (2) (design D-04, D-08, D-11): "an owner of one's own choosing via
# ComputationContext::new", plus the second symbol of the step, ComputationContext::set_internal_state. Same harness
# as evidence/cycle-35/outsider-m04.py (attack must fail `moon check` with every error located in the attacker's own
# file; controls must compile); the workspace lives under this role's scratch directory.
#   C1 an owner of one's own choosing: the outsider builds its own ERStorage (ERStorage::new is not gated, D-03), opens
#      its own driver and transaction, constructs ComputationContext::new(..., active_owner=Some(Entity("E"))) and
#      writes a row of "E" through create_owned_entity. On the base commit this compiles; after the step it must fail
#      at the constructor line.
#   C2 set_internal_state on a context the outsider holds (the shape of an application callback or hook that is
#      handed a ComputationContext): one call, capability left out. Base: compiles; after the step: an error on
#      that line.
#   C-ctl: C1 and C2 with `panic()` in the capability position compile, so the errors come from the capability
#      alone (a type-checking control, never run; skipped on base, where the old signatures have no such position).
#   C1-run (base only): the same composition as C1 plus C2 run as a test: entity "E" has no computation binding in the
#      schema, the outsider-chosen owner writes one row of it and one internal-state key.
#   P1 control that must compile: writing only through Controller::dispatch.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-36/outsider-m04-2.py <rev> <native|js> [base]
import os, re, shutil, subprocess, sys
rev, target = sys.argv[1], sys.argv[2]
base = len(sys.argv) > 3 and sys.argv[3] == 'base'
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
W = f'/private/tmp/claude-501/s/189661908435/scratchpad/c36-worker/outsider/ws-{rev}-{target}'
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
def c1(cap):
    c = 'panic(), ' if cap else ''
    return '''///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tx = driver.begin_transaction(@driver.IsolationLevel::Serializable)
  let ctx = @runtime.ComputationContext::new(%sstorage~, tx~, now_ms=0L, active_owner=Some(@runtime.ComputationTarget::Entity("E"))) // CTX
  let _ = ctx.create_owned_entity("E", {}, [])
  driver.commit(tx)
}
''' % c
def c2(cap):
    c = 'panic(), ' if cap else ''
    return '''///|
pub async fn on_callback(ctx : @runtime.ComputationContext) -> Unit raise {
  ctx.set_internal_state(%s"__axiom_outsider", @driver.SqlValue::Int(1L)) // SIS
}
''' % c
results.append(per_line('C1-own-owner-via-ComputationContext::new (capability left out)', c1(False), ['// CTX'], not base))
results.append(per_line('C2-set_internal_state-on-a-held-context (capability left out)', c2(False), ['// SIS'], not base))
if not base:
    results.append(per_line('C1-ctl-with-panic()-in-the-capability-position', c1(True), [], False))
    results.append(per_line('C2-ctl-with-panic()-in-the-capability-position', c2(True), [], False))
RUN_TEST = '''///|
async test "outsider writes an undeclared entity and an internal-state key through its own ComputationContext" {
  let e = @core.Entity::new("E", properties=[@core.Property::string("code", nullable=true)])
  let schema = @core.Schema::new(entities=[e])
  let drv = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = drv
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let tx = driver.begin_transaction(@driver.IsolationLevel::Serializable)
  let ctx = @runtime.ComputationContext::new(storage~, tx~, now_ms=0L, active_owner=Some(@runtime.ComputationTarget::Entity("E")))
  let _ = ctx.create_owned_entity("E", {}, [])
  ctx.set_internal_state("__axiom_outsider", @driver.SqlValue::Int(1L))
  driver.commit(tx)
  let rows = storage.find(driver, "E")
  let key = storage.get_global_value(driver, "__axiom_outsider")
  println("rows of E: \\{rows.length()}; __axiom_outsider is Int(1): \\{key == Some(@driver.SqlValue::Int(1L))}")
  assert_eq(rows.length(), 1)
  assert_eq(key, Some(@driver.SqlValue::Int(1L)))
}
'''
if base:
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in BASE) + '}\n\nimport {\n  "moonbitlang/core/async",\n} for "wbtest"\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write('')
    open(W + '/outsider/src/x/x_wbtest.mbt', 'w').write(RUN_TEST)
    p = subprocess.run(['moon', '-C', 'outsider', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    ok = p.returncode == 0 and 'passed: 1, failed: 0' in out
    print(f'=== C1-run-on-base (expect: the attack writes 1 row and 1 key) moon test exit={p.returncode} -> {"OK" if ok else "FAIL"}')
    for l in [l for l in out.split('\n') if re.search(r'Total tests|rows of E|Error|failed', l)][:8]:
        print('    | ' + l[:230])
    os.remove(W + '/outsider/src/x/x_wbtest.mbt')
    results.append(ok)
results.append(run('P1-write-only-through-dispatch', '''///|
pub async fn go(c : @runtime.Controller) -> Unit raise {
  let _ = c.dispatch("CreateThing", @runtime.InteractionContext::new(user_id=Some("u")))
}
''', 'compiles')[0])
nf = sum(1 for r in results if not r)
print('cases', len(results), 'failures', nf)
sys.exit(1 if nf else 0)
