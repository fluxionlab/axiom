#!/usr/bin/env python3
"""Acceptor's discrimination for the 12 units (cycle 51 lane B). Usage: python3 -I instr.py <clone> <ref> <scratch> <variant>...

In a scratch export of <ref>, inside the 12 units only (and in the callers of the nmd units nothing), every
`assert_eq(` / `assert_true(` / `assert_false(` at statement level is replaced by a soft form that prints
`SOFT-FAIL <file>:<line>` and goes on, so one run lists every assertion of a unit that a variant turns over.
Line numbers printed are those of <ref> (replacements never add or remove lines inside the original text;
helpers are appended at the end of the file). Each product-code edit asserts its expected site count, otherwise the
variant is not run. Only the SQLite test blocks of the units are run, plus PostgreSQL ones with --pg.
"""
import os, re, subprocess, sys

clone, ref, S = sys.argv[1:4]
variants = [v for v in sys.argv[4:] if v != '--pg']
PG = '--pg' in sys.argv
UNITS = {
    'src/async_computations/external_process_test.mbt': [('C2-09', 'async fn run_c03_full_lifecycle_suite')],
    'src/computations/scoped_sequence_contract_test.mbt': [
        ('C2-13', 'async fn verify_q04_c2_q1_scoped_sequence_suite'),
        ('C2-14', 'async fn verify_q04_c2_q2_custom_event_and_registry_suite')],
    'src/now_ms_default_insert_paths_test.mbt': [
        ('C2-37', 'async fn nmd_controller_run'), ('C2-38', 'async fn nmd_keyed_run'),
        ('C2-39', 'async fn nmd_host_run'), ('C2-40', 'async fn nmd_relation_transform_run'),
        ('C2-41', 'async fn nmd_ordering_run'), ('C2-42', 'async fn nmd_merged_run'),
        ('C2-43', 'async fn nmd_merged_relation_run'),
        ('app-handler', 'async fn nmd_handler_run'), ('app-business-tx', 'async fn nmd_business_tx_run')],
    'src/runtime/runtime_test.mbt': [
        ('C2-48', 'async test "DerivedFieldGuard blocks all external'),
        ('C2-49', 'async test "DerivedFieldGuard blocks inline foreign-key')],
}
FILTER = {
    'src/async_computations/external_process_test.mbt': ['ExternalProcess full lifecycle, RecordStateMachine co-ownership*'],
    'src/computations/scoped_sequence_contract_test.mbt': ['ScopedSequence full contract*SQLite', 'Custom EventBased (4 scopes*SQLite'],
    'src/now_ms_default_insert_paths_test.mbt': ['NowMs default on insert paths*(sqlite)'],
    'src/runtime/runtime_test.mbt': ['DerivedFieldGuard blocks *'],
}
HELP = '''
///|
#callsite(autofill(loc))
fn[T : Eq] acc_eq(a : T, b : T, loc~ : SourceLoc) -> Unit {
  if a != b {
    println("SOFT-FAIL eq " + loc.to_string())
  }
}

///|
#callsite(autofill(loc))
fn acc_true(a : Bool, loc~ : SourceLoc) -> Unit {
  if !a {
    println("SOFT-FAIL true " + loc.to_string())
  }
}
'''
TW = 'src/runtime/test_writer.mbt'
CT = 'src/runtime/controller.mbt'
RI = 'src/runtime/row_insert.mbt'


def sub(T, path, pat, repl, n, regex=True):
    p = os.path.join(T, path)
    s = open(p).read()
    s2, k = re.subn(pat, repl, s, flags=re.M) if regex else (s.replace(pat, repl), s.count(pat))
    if k != n:
        raise SystemExit(f'edit refused: {path}: expected {n} sites, found {k}: {pat[:60]}')
    open(p, 'w').write(s2)
    print(f'  edit {path}: {k} site(s)')


def mask(T, methods):
    for m in methods:
        sub(T, TW, f'lift_runtime_error\\("{m}", err\\)',
            f'{{ ignore(lift_runtime_error("{m}", err)); RuntimeError::ActionFailed(interaction="variant", message="masked") }}',
            2 if m == 'create_facts_batch' else 1)


def edit(T, v):
    if v == 'control':
        return
    if v == 'tw-guard-off':           # reason: guard of the test-support entrance
        sub(T, TW, r'^( *)self\.derived_guard\.check_\w+\([^\n]*\)$', r'\1()', 7)
    elif v == 'app-guard-off':        # the interaction side only
        p = os.path.join(T, CT); s = open(p).read()
        a = s.index('pub async fn ActionWriteContext::create_fact('); b = s.index('pub async fn ActionWriteContext::find_records(')
        seg, k = re.subn(r'self\.derived_guard\.check_\w+\((?:[^()]|\([^()]*\))*\)', '()', s[a:b])
        if k != 7:
            raise SystemExit(f'edit refused: {CT}: expected 7, found {k}')
        open(p, 'w').write(s[:a] + seg + s[b:]); print(f'  edit {CT}: {k} site(s)')
    elif v == 'tw-mask-errors':       # reason: errors of the write reach the caller through the entrance
        mask(T, ['create_fact', 'create_facts_batch', 'update_fact', 'delete_fact', 'create_relation', 'update_relation', 'delete_relation'])
    elif v == 'tw-clock-plus-7':      # reason: the entrance reads the Controller clock itself
        sub(T, TW, 'let now_ms = self.clock.now_ms()', 'let now_ms = self.clock.now_ms() + 7L', 7, regex=False)
    elif v == 'row-clock-default-off':  # shared row-insert entry, not the entrance
        sub(T, RI, 'let missing = clock_properties.filter(fn(p) { !fields.contains(p) })',
            'let missing = clock_properties.filter(fn(p) { !fields.contains(p) && false })', 1, regex=False)
    elif v == 'row-rsm-initial-off':
        # rules see the row before the clock is resolved: ordering inside the shared entry
        p = os.path.join(T, RI); s = open(p).read()
        old1 = '''  materialize_rsm_initial_fields(
    storage,
    record_name,
    with_clock,
    extra_eval_fields~,
  )'''
        new1 = '''  resolve_clock_defaults(
    clock_default_properties(storage, record_name),
    materialize_rsm_initial_fields(storage, record_name, fields, extra_eval_fields~),
    now_ms,
  )'''
        old2 = '  materialize_rsm_initial_fields_batch(storage, record_name, with_clock)'
        new2 = '''  ignore(with_clock)
  materialize_rsm_initial_fields_batch(storage, record_name, rows).map(fn(row) {
    resolve_clock_defaults(clock_properties, row, now_ms)
  })'''
        if s.count(old1) != 1 or s.count(old2) != 1:
            raise SystemExit('edit refused')
        s = s.replace(old1, new1).replace(old2, new2).replace('  let with_clock = resolve_clock_defaults(\n    clock_default_properties', '  let _ = resolve_clock_defaults(\n    clock_default_properties')
        open(p, 'w').write(s); print(f'  edit {RI}: 2 site(s)')
    elif v == 'tw-no-propagate':      # reason: the write drives the computations
        sub(T, TW, r'^( *)sched\.propagate_with_async_hooks\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)', r'\1ignore(dyn_unused(sched))', 7)
        p = os.path.join(T, TW); s = open(p).read()
        s = re.sub(r'self\.run_phase1_hooks_and_propagate_once\(sched, tx, now_ms, events\)', 'ignore(now_ms)', s)
        s += '\n///|\nfn dyn_unused(s : Scheduler) -> Bool {\n  ignore(s)\n  true\n}\n'
        open(p, 'w').write(s)
    else:
        raise SystemExit('unknown variant ' + v)


def instrument(T):
    total = 0
    for f, us in UNITS.items():
        p = os.path.join(T, f); L = open(p).read().split('\n')
        for uid, head in us:
            i = next(k for k, l in enumerate(L) if l.startswith(head))
            j = next(k for k in range(i + 1, len(L)) if L[k] == '}')
            n = 0
            for k in range(i, j):
                m = re.match(r'^( +)assert_(eq|true|false)\((.*)$', L[k])
                if not m:
                    continue
                n += 1
                if m.group(2) == 'eq':
                    L[k] = f'{m.group(1)}acc_eq({m.group(3)}'
                elif m.group(2) == 'true':
                    L[k] = f'{m.group(1)}acc_true({m.group(3)}'
                else:
                    L[k] = f'{m.group(1)}acc_true(!{m.group(3)}'
            for k in range(i, j):    # C2-13: outcome of the write whose flag is ignored
                if 'ignore(saw_missing_scope)' in L[k]:
                    L[k] = L[k].replace('ignore(saw_missing_scope)', 'println("REACH saw_missing_scope=" + saw_missing_scope.to_string() + " SqInvoice rows=" + ctrl.find_records("SqInvoice").length().to_string())')
            total += n
            print(f'  soft assertions in {uid} (lines {i + 1}-{j + 1}): {n}')
        open(p, 'w').write('\n'.join(L) + HELP)
    return total


env = dict(os.environ)
for v in variants:
    T = os.path.join(S, 'v-' + v)
    subprocess.run(['rm', '-rf', T]); os.makedirs(T)
    subprocess.run(f"git -C {clone} archive {ref} | tar -x -C {T} --exclude='docs/*' --exclude='prompt/*'", shell=True, check=True)
    print(f'## variant {v} on {ref}')
    try:
        edit(T, v)
    except SystemExit as e:
        print('  NOT RUN:', e); continue
    if v == 'control' or '--quiet' not in sys.argv:
        instrument(T)
    for f, fs in FILTER.items():
        for flt in fs:
            r = subprocess.run(['moon', 'test', '--target', 'native', '--no-parallelize', f, '--filter', flt], cwd=T, capture_output=True, text=True, env=env)
            out = (r.stdout + r.stderr).replace(T + '/', '')
            keep = [l for l in out.split('\n') if re.search(r'SOFT-FAIL|REACH|Total tests|failed|FAILED|error|abort|panic', l)]
            print(f'-- {f} [{flt}] exit={r.returncode}')
            for l in keep[:60]:
                print('   ' + l[:330])
