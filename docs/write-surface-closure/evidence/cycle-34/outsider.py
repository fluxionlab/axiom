#!/usr/bin/env python3
# Contract 1 A, paragraphs (1)(2)(3) (design D-08), at M-03 end: an outsider module in a scratch workspace next to the
# axiom tree of <rev>; every attack must fail `moon check` with every error located in the attacker's own file, and the
# controls must compile. Paragraph (3)'s blob-store attacks (D-16, D-17) are those of evidence/cycle-28/lane-a/04-outsider.sh,
# run separately; this script adds the rest.
#   (1) F-5 composite direct write: own handle (ERStorage::new), own driver (SqliteDriver::open_memory), with_transaction
#       (driver package and root facade), create_in_tx / create; and minting a capability by importing internal/kernel.
#   (2) F-7 hook attack: a SetupAcceptanceHook gets the storage handle and the driver in after_setup and calls each ERStorage
#       write method (the 44 rows SW-001..SW-044 of population.md), the capability argument left out (it cannot be named).
#       Control F7-ctl: the same 44 calls with `panic()` in the capability position compile, so the 44 errors of F7 come
#       from the capability alone (panic() never yields a value at run time: it is a type-checking control, not an attack).
#   (3) Controller: the public field `storage` (now private), and the accessors storage(), driver(), read_replica_driver()
#       without the capability.
#   Controls that must compile: writing only through Controller::dispatch; reading through the handle in a hook.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-34/outsider.py <rev> <native|js>
import os, re, shutil, subprocess, sys
rev, target = sys.argv[1], sys.argv[2]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
W = f'/private/tmp/claude-501/s/189661908435/scratchpad/c34-outsider/ws-{rev}-{target}'
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/storage', 'fluxionlab/axiom/runtime', 'fluxionlab/axiom/driver', 'fluxionlab/axiom/core', 'fluxionlab/axiom']
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}')

def run(name, code, expect, extra=()):
    imports = BASE + list(extra)
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in imports) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    in_attacker = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    elsewhere = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    pkg_errs = [l for l in out.split('\n') if re.search(r'internal|cannot import|not allowed', l)]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and (in_attacker or pkg_errs) and not elsewhere)
    print(f'=== {name} (expect: {expect}) moon check exit={p.returncode}; errors in attacker file {len(in_attacker)}, elsewhere {len(elsewhere)} -> {"OK" if ok else "FAIL"}')
    codes = sorted(set(e[0] for e in in_attacker))
    if in_attacker:
        print(f'    error codes {codes}; attacker lines {sorted(set(int(e[2]) for e in in_attacker))}')
    for l in pkg_errs[:2]:
        print('    | ' + l.strip()[:220])
    for m in re.findall(r'This function has type [^\n]*', out)[:2]:
        print('    | ' + m[:220])
    return ok, in_attacker

results = []
# (1) F-5
results.append(run('F5a-own-handle-own-driver-with_transaction-driver-pkg', '''///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  @driver.with_transaction(driver, async fn(tx) { ignore(storage); ignore(tx) })
}
''', 'rejected in attacker code')[0])
results.append(run('F5b-with_transaction-root-facade', '''///|
pub async fn go() -> Unit raise {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  @axiom.with_transaction(driver, async fn(tx) { ignore(tx) })
}
''', 'rejected in attacker code')[0])
results.append(run('F5c-own-handle-create_in_tx-in-own-transaction', '''///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tx = driver.begin_transaction(@driver.IsolationLevel::Serializable)
  let _ = storage.create_in_tx(tx, "E", {}, [])
  driver.commit(tx)
}
''', 'rejected in attacker code')[0])
results.append(run('F5d-own-handle-create', '''///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = storage.create(driver, "E", {}, [])
}
''', 'rejected in attacker code')[0])
results.append(run('F5e-mint-capability-via-internal-kernel', '''///|
pub async fn go(schema : @core.Schema) -> Unit raise {
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = storage.create(@kernel.Cap::mint(), driver, "E", {}, [])
}
''', 'rejected (internal package)', extra=['fluxionlab/axiom/internal/kernel'])[0])

# (2) F-7: one call per ERStorage write method
names = []
for l in open('docs/write-surface-closure/population.md', encoding='utf-8'):
    m = re.match(r'^\| (SW-\d{3}) \| [^|]* \| `ERStorage::(\w+)` \|', l)
    if m:
        names.append((m.group(1), m.group(2)))
assert len(names) == 44, len(names)
mbti = subprocess.run(['git', 'show', f'{rev}:src/storage/pkg.generated.mbti'], capture_output=True, text=True).stdout.split('\n')
def split_params(s):
    out, d, cur = [], 0, ''
    for ch in s:
        if ch in '([': d += 1
        if ch in ')]': d -= 1
        if ch == ',' and d == 0:
            out.append(cur.strip()); cur = ''
        else:
            cur += ch
    if cur.strip(): out.append(cur.strip())
    return out
def call(name, cap):
    sig = [l for l in mbti if re.match(r'^pub (async )?fn ERStorage::' + name + r'\(', l)]
    assert len(sig) == 1, name
    inner = sig[0][sig[0].index('(') + 1:]
    d = 0
    for i, ch in enumerate(inner):
        if ch in '([': d += 1
        if ch in ')]':
            if d == 0:
                inner = inner[:i]; break
            d -= 1
    ps = split_params(inner)
    assert ps[0] == 'Self' and ps[1] == '@kernel.Cap', (name, ps[:2])
    args = ['panic()'] if cap else []
    for p in ps[2:]:
        if re.match(r'^\w+\? :', p):
            continue
        m = re.match(r'^(\w+)~ :', p)
        if m:
            args.append(f'{m.group(1)}=panic()')
        elif p == '&@driver.DatabaseDriver':
            args.append('driver')
        else:
            args.append('panic()')
    return f'  let _ = try Some(storage.{name}({", ".join(args)})) catch {{ _ => None }}'
HOOK = '''///|
priv struct H {}

///|
impl @runtime.SetupAcceptanceHook for H with fn before_setup(_self, _schema, _storage, _driver, _mode) {
  @runtime.SetupAction::Proceed
}

///|
impl @runtime.SetupAcceptanceHook for H with fn after_setup(_self, _schema, storage, driver, _mode) {
'''
body_lines_start = HOOK.count('\n') + 1
ok, errs = run('F7-hook-calls-each-ERStorage-write-method (44 calls, capability left out)',
               HOOK + '\n'.join(call(n, False) for _, n in names) + '\n}\n', 'rejected in attacker code')
lines = sorted(set(int(e[2]) for e in errs))
expect_lines = list(range(body_lines_start, body_lines_start + 44))
per = ok and lines == expect_lines
print(f'    one error line per call: {per} ({len(lines)} distinct lines; calls on lines {expect_lines[0]}..{expect_lines[-1]})')
for (rid, n), ln in zip(names, expect_lines):
    print(f'    {rid} {n} line {ln}: {"error" if ln in lines else "NO ERROR"}')
results.append(per)
results.append(run('F7-ctl-same-44-calls-with-panic()-in-the-capability-position',
                   HOOK + '\n'.join(call(n, True) for _, n in names) + '\n}\n', 'compiles')[0])

# (3) Controller field and accessors
for nm, expr in [('Y1-field-storage', 'c.storage'), ('Y2-accessor-storage', 'c.storage()'),
                 ('Y3-accessor-driver', 'c.driver()'), ('Y4-accessor-read_replica_driver', 'c.read_replica_driver()')]:
    results.append(run(nm, f'''///|
pub fn go(c : @runtime.Controller) -> Unit {{
  ignore({expr})
}}
''', 'rejected in attacker code')[0])

# controls that must compile
results.append(run('P1-write-only-through-dispatch', '''///|
pub async fn go(c : @runtime.Controller) -> Unit raise {
  let _ = c.dispatch("CreateThing", @runtime.InteractionContext::new(user_id=Some("u")))
}
''', 'compiles')[0])
results.append(run('P2-hook-reads-through-the-handle', HOOK + '''  let _ = try Some(storage.find(driver, "E")) catch { _ => None }
}
''', 'compiles')[0])
print('cases', len(results), 'failures', sum(1 for r in results if not r))
