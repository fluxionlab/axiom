#!/usr/bin/env python3
"""Acceptor's discrimination for C2-53, C2-55, C2-56, C2-64 (cycle 51 lane B, part 2).
Usage: python3 -I 02-own-variants.py <clone> <ref> <scratch> <variant>...

Each variant runs in its own export of <ref>. Inside the four units only, every statement-level `assert_eq(` /
`assert_true(` / `assert_false(` and every `fail("expected DerivedFieldWriteForbidden...` becomes a soft form that prints
`SOFT-FAIL <file>:<line>` and goes on, so one run lists every assertion a variant turns over. Replacements never add or
remove lines; helpers are appended at the end of the file, so printed line numbers are those of <ref>.
`control` also traces every TestWriter call of the units (entered / guard passed / committed).
Each product edit asserts its site count; on a mismatch the variant is not run.
C2-56 runs on SQLite and PostgreSQL, C2-64 runs both databases inside one test block.
"""
import os, re, subprocess, sys

clone, ref, S = sys.argv[1:4]
variants = sys.argv[4:]
P = 'src/runtime/v2_properties_and_routing_test.mbt'
R = 'src/v2_patch_and_rsm_contracts_test.mbt'
UNITS = {
    P: [('C2-53', 'async test "Properties + RecordPatch full pipeline'),
        ('C2-55', 'async test "External ComputationBinding Invariant A'),
        ('C2-56', 'async fn run_d_c7_01_invariant_c_on_driver')],
    R: [('C2-64', 'async fn run_patch_eval_div_mod_zero_parity_suite')],
}
FILTER = [
    (P, 'Properties + RecordPatch full pipeline*'),
    (P, 'External ComputationBinding Invariant A*'),
    (P, 'External ComputationBinding Invariant C (SQLite)*'),
    (P, 'External ComputationBinding Invariant C (PostgreSQL)*'),
    (R, 'patch_eval_div_mod_zero_parity*'),
]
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
HELP_FAIL = '''
///|
#callsite(autofill(loc))
fn acc_fail(m : String, loc~ : SourceLoc) -> Unit {
  println("SOFT-FAIL other-error " + loc.to_string() + " " + m)
}
'''
TW = 'src/runtime/test_writer.mbt'
CT = 'src/runtime/controller.mbt'
PR = 'src/runtime/protocol.mbt'
RI = 'src/runtime/rsm_init.mbt'
TM = 'src/storage/table_map.mbt'


def sub(T, path, pat, repl, n, regex=False):
    p = os.path.join(T, path)
    s = open(p).read()
    s2, k = re.subn(pat, repl, s, flags=re.M) if regex else (s.replace(pat, repl), s.count(pat))
    if k != n:
        raise SystemExit(f'edit refused: {path}: expected {n} sites, found {k}: {pat[:70]}')
    open(p, 'w').write(s2)
    print(f'  edit {path}: {k} site(s)')


def edit(T, v):
    if v == 'control':
        sub(T, TW, r'^  self\.derived_guard\.check_(write|relation_write)\((entity_name|relation_name), (data|patch|properties)\)$',
            r'  println("TRACE enter " + \2 + " " + \3.keys().collect().to_string())\n'
            r'  self.derived_guard.check_\1(\2, \3)\n'
            r'  println("TRACE   guard passed")', 4, regex=True)
        sub(T, TW, r'^(    hook\.after_commit\([^\n]*\)\n  \}\n)(  (?:rec|updated)\n\})', r'\1  println("TRACE   committed")\n\2', 4, regex=True)
    elif v == 'tw-guard-off':
        sub(T, TW, r'^( *)self\.derived_guard\.check_\w+\([^\n]*\)$', r'\1()', 7, regex=True)
    elif v == 'app-guard-off':
        p = os.path.join(T, CT); s = open(p).read()
        a = s.index('pub async fn ActionWriteContext::create_fact('); b = s.index('pub async fn ActionWriteContext::find_records(')
        seg, k = re.subn(r'self\.derived_guard\.check_\w+\((?:[^()]|\([^()]*\))*\)', '()', s[a:b])
        if k != 7:
            raise SystemExit(f'edit refused: {CT}: expected 7, found {k}')
        open(p, 'w').write(s[:a] + seg + s[b:]); print(f'  edit {CT}: {k} site(s)')
    elif v == 'tw-no-propagate':
        sub(T, TW, r'^( *)sched\.propagate_with_async_hooks\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)', r'\1ignore(dyn_unused(sched))', 7, regex=True)
        sub(T, TW, 'self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)', 'ignore(now_ms)', 7)
        open(os.path.join(T, TW), 'a').write('\n///|\nfn dyn_unused(s : Scheduler) -> Bool {\n  ignore(s)\n  true\n}\n')
    elif v == 'tw-no-before-commit':  # the entrance does not hand the committed events to RuntimeHook::before_commit
        sub(T, TW, 'hook.before_commit(tx, events)', 'ignore((hook, tx, events))', 7)
    elif v == 'rsm-initial-off':      # shared row-insert helper: declared initial state is not materialized
        sub(T, RI, r'(fn materialize_rsm_initial_fields\((?:.|\n)*?\n  )if matched\.length\(\) == 0 \{', r'\1if matched.length() >= 0 {', 1, regex=True)
    elif v == 'bound-col-not-null':   # storage mapping: bound columns keep the declared NOT NULL
        sub(T, TM, 'if !insert_materialized_rsm_set.contains(key) {', 'if !insert_materialized_rsm_set.contains(key) && false {', 1)
    elif v == 'initial-state-both-off':  # neither the row-insert helper nor Phase A of the propagation sets it
        edit(T, 'rsm-initial-off'); edit(T, 'tw-no-propagate')
    elif v in ('not-null-relation-only', 'not-null-merged-only'):
        names = '["OrderTag"]' if v == 'not-null-relation-only' else '["BugItem", "TaskItem", "WorkItem"]'
        sub(T, TM, 'if !insert_materialized_rsm_set.contains(key) {',
            'if !insert_materialized_rsm_set.contains(key) && !' + names + '.contains(rec_name) {', 1)
    elif v == 'guard-no-inline-fk':   # guard data: derived relations no longer guard the inline foreign key
        sub(T, PR, 'if schema.is_derived_relation(rel.name) {', 'if schema.is_derived_relation(rel.name) && false {', 1)
    elif v == 'guard-no-merged-member':
        sub(T, PR, 'for m in table_map.merged_entity_member_names(record_name) {\n      add_derived_field(m, prop_name)',
            'for m in table_map.merged_entity_member_names(record_name) {\n      ignore(m)', 1)
    elif v == 'guard-overblock':      # guard data: the ordinary column of a host with a derived inline key is guarded too
        sub(T, PR, 'for m in table_map.merged_entity_member_names(record_name) {\n      add_derived_field(m, prop_name)',
            'for m in table_map.merged_entity_member_names(record_name) {\n      add_derived_field(m, "title")\n      add_derived_field(m, prop_name)', 1)
    else:
        raise SystemExit('unknown variant ' + v)


def instrument(T):
    for f, us in UNITS.items():
        p = os.path.join(T, f); L = open(p).read().split('\n')
        soft_fail = 0
        for uid, head in us:
            i = next(k for k, l in enumerate(L) if l.startswith(head))
            j = next(k for k in range(i + 1, len(L)) if L[k] == '}')
            n = 0
            for k in range(i, j):
                m = re.match(r'^( +)assert_(eq|true|false)\((.*)$', L[k])
                if m:
                    n += 1
                    L[k] = m.group(1) + {'eq': 'acc_eq(', 'true': 'acc_true(', 'false': 'acc_true(!'}[m.group(2)] + m.group(3)
                if 'fail(' in L[k] and ('expected DerivedFieldWriteForbidden' in L[k] or 'expected DerivedFieldWriteForbidden' in L[k + 1]):
                    L[k] = L[k].replace('fail(', 'acc_fail(', 1); soft_fail += 1
            print(f'  soft assertions in {uid} (lines {i + 1}-{j + 1}): {n}')
        print(f'  soft fail() in {f}: {soft_fail}')
        open(p, 'w').write('\n'.join(L) + HELP + (HELP_FAIL if soft_fail else ''))


for v in variants:
    T = os.path.join(S, 'v-' + v)
    subprocess.run(['rm', '-rf', T]); os.makedirs(T)
    subprocess.run(f"git -C {clone} archive {ref} | tar -x -C {T} --exclude='docs/*' --exclude='prompt/*'", shell=True, check=True)
    print(f'## variant {v} on {ref}')
    try:
        edit(T, v)
    except SystemExit as e:
        print('  NOT RUN:', e); continue
    instrument(T)
    for f, flt in FILTER:
        r = subprocess.run(['moon', 'test', '--target', 'native', '--no-parallelize', f, '--filter', flt], cwd=T, capture_output=True, text=True)
        out = (r.stdout + r.stderr).replace(T + '/', '')
        keep = [l for l in out.split('\n') if '│' not in l and re.search(r'SOFT-FAIL|TRACE|Total tests|failed|FAILED|[Ee]rror|abort|panic', l)]
        print(f'-- [{flt}] exit={r.returncode}')
        for l in keep[:80]:
            print('   ' + l[:300])
    subprocess.run(['rm', '-rf', T])
    sys.stdout.flush()
