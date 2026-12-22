#!/usr/bin/env python3
"""One-off for M-05 step (6) third batch, part 2 (cycle 51, lane B): what does every write of the batch's units do, and
what does every assertion depend on?

usage (repository root): python3 -I variants.py <scratch-dir> <ref> [variant ...] > <output>

Same method as evidence/cycle-51/lane-b/variants.py (part 1), other units and other variants. Works only on a copy of
<ref> exported into <scratch-dir>/tree. In that copy the units are instrumented, without changing what they do:
  CALL   every call of a deleted write in a unit prints its baseline line when it is reached;
  OUT    the seven writes of TestWriter print whether they returned or which error they raised;
  VAL    every `assert_*` statement of a unit is wrapped so that it prints ok or FAILED and the unit goes on; one run
         therefore gives the value of every assertion, not only of the first one that fails. A `fail(...)` or an `unwrap`
         still ends the unit; the assertions after it are listed as not reached.
A call or an assertion inside a loop, or in a unit that runs on two databases in one block, is reached several times: the
number of times is printed, and for an assertion how often it failed.
All line numbers are lines of the baseline e225a67: the n-th call (assertion) of the unit in <ref> is the n-th call
(assertion) of the unit at the baseline; the script stops if the numbers of calls or of assertions differ.

A variant changes product code (or, for `drop-*`, `ids-of-no-row` and `id-of-no-tag`, the test) at places that must match exactly the stated
number of times; otherwise the variant is reported as not applied and is not run. `control` is the instrumented copy.
A block with a PostgreSQL twin runs on SQLite; `control` and `bound-*` run the twin too. When a unit that runs both databases
in one block ends early on SQLite, PostgreSQL is not reached.
NO TEST RESULT with PanicError: an `unwrap` or an index in the unit stopped the test process.
"""
import os, re, subprocess, sys

S, REF = sys.argv[1:3]
WANT = sys.argv[3:]
ROOT = os.getcwd()
BASE = 'e225a67'
T = os.path.join(S, 'tree')
VP = 'src/runtime/v2_properties_and_routing_test.mbt'
PC = 'src/v2_patch_and_rsm_contracts_test.mbt'
TW = 'src/runtime/test_writer.mbt'
PR = 'src/runtime/protocol.mbt'
RI = 'src/runtime/row_insert.mbt'
SC = 'src/runtime/scheduler.mbt'
TM = 'src/storage/table_map.mbt'
CS = 'src/core/schema.mbt'
PE = 'src/computations/patch_eval.mbt'
# unit: file, first line of the unit's header at the baseline, last line, block on SQLite, block on PostgreSQL
UNITS = {
    'C2-64': (PC, 20, 662, 0, None),     # one block runs both databases
    'C2-53': (VP, 247, 814, 0, None),    # SQLite only
    'C2-55': (VP, 1613, 1857, 5, None),  # SQLite only
    'C2-56': (VP, 1918, 2253, 7, 8),
}
METHODS = 'create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation'
CAP = '.test_writer(@test_support.TestCap::mint())'


def sh(*a, **k):
    return subprocess.run(a, capture_output=True, text=True, **k)


def base(path):
    return sh('git', 'show', f'{BASE}:{path}').stdout.split('\n')


class NotApplied(Exception):
    pass


def close_of(lines, i):
    """Line on which the parentheses opened on line i are closed again."""
    d, j, instr = 0, i, False
    while True:
        l, k = lines[j], 0
        while k < len(l):
            c = l[k]
            if instr:
                if c == '\\': k += 1
                elif c == '"': instr = False
            elif c == '"': instr = True
            elif c == '/' and l[k:k + 2] == '//': break
            elif c in '([{': d += 1
            elif c in ')]}': d -= 1
            k += 1
        if d == 0: return j
        j += 1


def span(lines, header):
    """(first, last) index of the top-level item whose header line is `header`."""
    a = [i for i, l in enumerate(lines) if l == header]
    if len(a) != 1: raise NotApplied(f'unit header matched {len(a)} times: {header}')
    b = next((i for i in range(a[0] + 1, len(lines)) if lines[i].startswith('///|')), len(lines))
    return a[0], b


ASSERT = re.compile(r'^\s+assert_(?:eq|true|false|not_eq)\(')
CALL_B = re.compile(r'\.(?:' + METHODS + r')\(')


def base_lines(uid):
    path, a, b, _, _ = UNITS[uid]
    L = base(path)
    calls = [i for i in range(a, b + 1) if CALL_B.search(L[i - 1])]
    asserts = [i for i in range(a, b + 1) if ASSERT.match(L[i - 1])]
    return L[a - 1], calls, asserts


BL = {u: base_lines(u) for u in UNITS}


def statement_of(lines, i):
    """(first, last) line of the statement `let _ = ...` that contains the writer call on line i."""
    a = i
    while not re.match(r'^\s*let _ = ', lines[a]): a -= 1
    b = close_of(lines, a)
    ind = len(lines[a]) - len(lines[a].lstrip())
    while b + 1 < len(lines) and lines[b + 1].strip().startswith('.') and len(lines[b + 1]) - len(lines[b + 1].lstrip()) > ind:
        b = close_of(lines, b + 1)
    return a, b


def instrument(uid, text, drop=()):
    header, calls, asserts = BL[uid]
    lines = text.split('\n')
    a, b = span(lines, header)
    # calls
    at = [i for i in range(a, b) if '.test_writer(' in lines[i]]
    if (len(at) != len(calls) or any(CAP not in lines[i] for i in at)):
        raise NotApplied(f'{uid}: {len(at)} writer calls, {len(calls)} at the baseline')
    for i, n in zip(at, calls):
        if n in drop:
            x, y = statement_of(lines, i)
            lines[x] = 'if false {\n' + lines[x]
            lines[y] += '\n()\n}'
        lines[i] = lines[i].replace(CAP, f'.test_writer({{ println("C51B-CALL {uid} {n}"); @test_support.TestCap::mint() }})')
    # assertions
    st = [i for i in range(a, b) if ASSERT.match(lines[i])]
    if len(st) != len(asserts):
        raise NotApplied(f'{uid}: {len(st)} assertions, {len(asserts)} at the baseline')
    for i, n in zip(st, asserts):
        j = close_of(lines, i)
        lines[i] = 'try {\n' + lines[i]
        lines[j] += f'\nprintln("C51B-VAL {uid} {n} ok")\n}} catch {{ _ => println("C51B-VAL {uid} {n} FAILED") }}'
    return '\n'.join(lines)


SIG = {
    'create_fact': ('entity_name : String, data : Map[String, @driver.SqlValue]', '@storage.Record', 'entity_name, data'),
    'create_facts_batch': ('entity_name : String, rows : Array[Map[String, @driver.SqlValue]]', 'Array[@storage.Record]', 'entity_name, rows'),
    'update_fact': ('entity_name : String, match_exp : @storage.MatchExp, patch : Map[String, @driver.SqlValue]', 'Array[@storage.Record]', 'entity_name, match_exp, patch'),
    'delete_fact': ('entity_name : String, match_exp : @storage.MatchExp', 'Array[@storage.Record]', 'entity_name, match_exp'),
    'create_relation': ('relation_name : String, source_id : String, target_id : String, properties~ : Map[String, @driver.SqlValue] = Map([])', '@storage.Record', 'relation_name, source_id, target_id, properties~'),
    'update_relation': ('relation_name : String, link_id : String, properties : Map[String, @driver.SqlValue]', '@storage.Record', 'relation_name, link_id, properties'),
    'delete_relation': ('relation_name : String, source_id : String, target_id : String', 'Array[@storage.Record]', 'relation_name, source_id, target_id'),
}


def wrap_writer(text):
    for m, (params, ret, args) in SIG.items():
        head = f'pub async fn TestWriter::{m}('
        if text.count(head) != 1: raise NotApplied(f'{m}: definition not found once')
        text = text.replace(head, f'async fn TestWriter::{m}__impl(')
        text += f'''
///|
pub async fn TestWriter::{m}(self : TestWriter, {params}) -> {ret} raise RuntimeError {{
  let r = self.{m}__impl({args}) catch {{
    e => {{
      println("C51B-OUT err " + Debug::to_repr(e).to_string().replace_all(old="\\n", new=" "))
      raise e
    }}
  }}
  println("C51B-OUT ok")
  r
}}
'''
    return text


# --- product and test edits ------------------------------------------------------------------------------------------
def sub(path, old, new, n):
    def f(tree):
        c = tree[path].count(old)
        if c != n: raise NotApplied(f'{path}: {old[:60]!r} matched {c} times, expected {n}')
        tree[path] = tree[path].replace(old, new)
    return f


def rsub(path, pat, new, n):
    def f(tree):
        tree[path], c = re.subn(pat, new, tree[path], flags=re.M)
        if c != n: raise NotApplied(f'{path}: /{pat[:60]}/ matched {c} times, expected {n}')
    return f


def infn(path, header, old, new, n=1):
    """Replace `old` inside one top-level function only."""
    def f(tree):
        s = tree[path]
        if s.count(header) != 1: raise NotApplied(f'{path}: {header!r} matched {s.count(header)} times')
        i = s.index(header); j = s.find('\n///|', i); j = len(s) if j < 0 else j
        c = s[i:j].count(old)
        if c != n: raise NotApplied(f'{path}: in {header!r}: {old[:60]!r} matched {c} times, expected {n}')
        tree[path] = s[:i] + s[i:j].replace(old, new) + s[j:]
    return f


PROP = re.compile(r'^ +sched\.propagate_with_async_hooks\($', re.M)


def no_propagate(tree):
    lines = tree[TW].split('\n'); n = 0; i = 0; out = []
    while i < len(lines):
        if PROP.match(lines[i]):
            i = close_of(lines, i) + 1; n += 1; continue
        out.append(lines[i]); i += 1
    if n != 7: raise NotApplied(f'{TW}: {n} propagation calls, expected 7')
    tree[TW] = '\n'.join(out)


def after_guard(m, cond, entity):
    """The write refuses, after the real guard, what `cond` describes."""
    g = {'create_fact': 'check_write(entity_name, data)', 'update_fact': 'check_write(entity_name, patch)', 'create_relation': 'check_relation_write(relation_name, properties)'}[m]
    old = f'  self.derived_guard.{g}\n'
    return infn(TW, f'pub async fn TestWriter::{m}(', old, old + f'  if {cond} {{\n    raise RuntimeError::DerivedFieldWriteForbidden(entity={entity}, field="variant")\n  }}\n')


ALL = list(UNITS)
H55 = 'async test "External ComputationBinding Invariant A:'
BEFORE = '    for hook in self.hooks {\n      hook.before_commit(tx, events)\n    }\n'
NO_INITIAL_STATE = infn(RI, 'fn resolve_insert_row(', '  materialize_rsm_initial_fields(\n    storage,\n    record_name,\n    with_clock,\n    extra_eval_fields~,\n  )', '  ignore(extra_eval_fields)\n  with_clock')
VARIANTS = {
    'control': (ALL, []),
    # (b) guard
    'tw-no-guard': (ALL, [rsub(TW, r'^ *self\.derived_guard\.check_\w+\(.*\)\n', '', 7)]),
    'tw-no-guard-on-create-fact': (ALL, [infn(TW, 'pub async fn TestWriter::create_fact(', '  self.derived_guard.check_write(entity_name, data)\n', '')]),
    'awc-no-guard': (ALL, [infn(PR, 'pub fn DerivedFieldGuard::check_action_create(', '  if !visibility_allows_co_owned_write(visibility) {\n    return self.check_write(entity_name, fields)\n  }\n', '  if true {\n    return\n  }\n'),
                           infn(PR, 'pub fn DerivedFieldGuard::check_action_update(', '  if !visibility_allows_co_owned_write(visibility) {\n    return self.check_write(entity_name, patch)\n  }\n', '  if true {\n    return\n  }\n')]),
    'guard-without-inline-fk': (ALL, [infn(PR, 'pub fn DerivedFieldGuard::from_schema(', '    if schema.is_derived_relation(rel.name) {\n', '    if false {\n')]),
    'guard-without-inline-fk-of-members': (ALL, [infn(PR, 'pub fn DerivedFieldGuard::from_schema(', 'for m in table_map.merged_entity_member_names(record_name) {', 'for m in table_map.merged_entity_member_names(record_name)[:0] {')]),
    'derived-without-process-and-trigger-patches': (ALL, [sub(CS, '        add(ep.host_entity, pf.property)\n', '        ignore(pf)\n', 1), sub(CS, '      add(st.host_entity, pf.property)\n', '      ignore(pf)\n', 1)]),
    # (b), other side: ordinary columns and links are accepted
    'tw-refuses-ordinary-1': (['C2-53', 'C2-55', 'C2-56'], [after_guard('update_fact', 'patch.contains("raw_tag")', 'entity_name'), after_guard('create_fact', 'entity_name == "Order"', 'entity_name')]),
    'tw-refuses-ordinary-2': (['C2-55', 'C2-56'], [after_guard('create_fact', 'entity_name == "StdOrder" || entity_name == "BugItem"', 'entity_name')]),
    'tw-refuses-ordinary-3': (['C2-56'], [after_guard('create_relation', 'relation_name == "OrderTag"', 'relation_name')]),
    # (a) what the write hands back, and what it hands to the commit hooks
    'tw-returns-only-id': (ALL, [infn(TW, 'pub async fn TestWriter::create_fact(', '    hook.after_commit(ev_id, redacted_events)\n  }\n  rec\n', '    hook.after_commit(ev_id, redacted_events)\n  }\n  @storage.Record::new(fields=Map([("id", @driver.SqlValue::Text(ev_id))]))\n')]),
    'tw-no-before-commit': (['C2-53'], [infn(TW, 'pub async fn TestWriter::update_fact(', BEFORE, '')]),
    'tw-before-commit-without-own-event': (['C2-53'], [infn(TW, 'pub async fn TestWriter::update_fact(', 'hook.before_commit(tx, events)', 'hook.before_commit(tx, events[1:].to_array())')]),
    # (e) the writes are the input of the computations
    'tw-no-propagate': (ALL, [no_propagate]),
    'no-initialization-of-created-rows': (ALL, [infn(SC, 'async fn Scheduler::propagate_with_insert_clock(', '      if initialized_by_node[t_node_idx].contains(rid) {\n', '      if true || initialized_by_node[t_node_idx].contains(rid) {\n')]),
    'no-initial-state-on-insert': (['C2-53', 'C2-64'], [NO_INITIAL_STATE]),
    'no-initial-state-on-insert-and-no-propagate': (['C2-53', 'C2-64'], [NO_INITIAL_STATE, no_propagate]),
    'patch-writes-one-event-per-column': (['C2-53', 'C2-56'], [infn(SC, 'async fn apply_record_patch_in_tx(', '        if effective.length() > 0 {\n          let _ = ctx.storage.update_in_tx(\n', '        for one in effective.to_array() {\n          let effective = Map([one])\n          let _ = ctx.storage.update_in_tx(\n')]),
    'division-by-zero-gives-null': (['C2-64'], [sub(PE, x + ' {\n', x + ' {\n if true { return @driver.SqlValue::Null }\n', 2) for x in ('if b == 0L', 'if b == 0.0', 'if b.is_zero()')]),
    # (d) the storage column of a bound property that is declared nullable=false
    'bound-entity-column-not-null': (ALL, [sub(TM, 'is_derived=derived_field_set.contains(entity.name + "." + prop.name)', 'is_derived=false', 1)]),
    'bound-relation-column-not-null': (ALL, [sub(TM, 'is_derived=derived_field_set.contains(rel.name + "." + prop.name)', 'is_derived=false', 1)]),
    'bound-member-column-not-null': (ALL, [sub(TM, '            if !prop.nullable && !is_compiled_derived_field(cname, prop.name) {\n              prop_non_null_count.set(', '            if !prop.nullable {\n              prop_non_null_count.set(', 2)]),
    # which rows do the refused writes need?
    'ids-of-no-row': (['C2-55'], [infn(VP, H55, f'let {v}id = {v}.id().unwrap()\n', f'let {v}id = "no-such-row"\n  ignore({v})\n') for v in 'upt'] + [infn(VP, H55, 'ok_order.id().unwrap()', '"no-such-row"')]),
    'id-of-no-tag': (['C2-56'], [infn(VP, 'async fn run_d_c7_01_invariant_c_on_driver(', 'let tid = tg.id().unwrap()\n', 'let tid = "no-such-row"\n  ignore(tg)\n')]),
}
# drop-k: the k-th statement `let _ = <write>` outside `try` of every unit is put under `if false` (the units are independent).
DROPPABLE = {'C2-53': [672, 708], 'C2-56': [2193], 'C2-64': [492, 503]}
DROPS = {f'drop-{k + 1}': {u: {v[k]} for u, v in DROPPABLE.items() if k < len(v)} for k in range(2)}


def run(uid, block):
    r = sh('moon', 'test', '--target', 'native', UNITS[uid][0], '-i', str(block), cwd=T)
    return r.stdout + r.stderr


def report(uid, block, out, dropped=()):
    _, calls, asserts = BL[uid]
    db = 'sqlite' if block == UNITS[uid][3] else 'postgres'
    if uid == 'C2-64': db = 'both databases'
    total = re.search(r'Total tests: .*', out)
    print(f'{uid} [{db}, block {block}]: ' + (total.group(0) if total else 'NO TEST RESULT'))
    if not total:
        print('   ' + '\n   '.join(l for l in out.split('\n') if 'rror' in l and 'C51B' not in l and 'errdefer' not in l)[:1500])
        if 'C51B-CALL' not in out: return
    seen, last = {}, None
    vals = {}
    for l in out.split('\n'):
        if l.startswith('C51B-CALL '):
            u, n = l.split()[1:]; last = int(n) if u == uid else None
            if last: seen.setdefault(last, []).append('reached, no outcome')
        elif l.startswith('C51B-OUT ') and last:
            seen[last][-1] = l[9:]; last = None
        elif l.startswith('C51B-VAL '):
            u, n, v = l.split()[1:]
            if u == uid: vals.setdefault(int(n), []).append(v)
    ok_calls = [n for n in calls if n in seen and all(x == 'ok' for x in seen[n])]
    many = lambda n, v: f'{n}' if len(v) == 1 else f'{n}(x{len(v)})'
    print(f'   writes: {len(calls)} calls; returned: {len(ok_calls)}' + (f'; {" ".join(many(n, seen[n]) for n in ok_calls)}' if VERBOSE else ''))
    for n in calls:
        if n in dropped: print(f'     {n}: left out by the variant')
        elif n not in seen: print(f'     {n}: NOT REACHED')
        else:
            for x in sorted(set(seen[n]) - {'ok'}): print(f'     {n} (x{seen[n].count(x)} of {len(seen[n])}): {x[:230]}')
    bad = [n for n in asserts if n in vals and 'FAILED' in vals[n]]
    miss = [n for n in asserts if n not in vals]
    print(f'   assertions: {len(asserts)}; ok: {len(asserts) - len(bad) - len(miss)}; FAILED: {" ".join(f"{n}({vals[n].count('FAILED')} of {len(vals[n])})" if len(vals[n]) > 1 else str(n) for n in bad) or "none"}; not reached: {" ".join(map(str, miss)) or "none"}')
    if total and re.search(r'failed: [1-9]', total.group(0)):
        why = [l.strip() for l in out.split('\n') if re.search(r'FAILED:|failed: |unexpected|abort|panic|RUNTIME ERROR', l) and 'C51B' not in l and 'Total tests' not in l]
        print('   ended by: ' + ' / '.join(w.replace(T + '/', '')[:230] for w in why[:3]))


PATHS = [VP, PC, TW, PR, RI, SC, TM, CS, PE]
sh('rm', '-rf', T); os.makedirs(T)
subprocess.run(f"git archive {REF} | tar -x -C {T} --exclude='docs/*' --exclude='prompt/*'", shell=True, check=True)
PRISTINE = {p: open(os.path.join(T, p)).read() for p in PATHS}
print(f'# tree: {sh("git", "rev-parse", "--short", REF).stdout.strip()}; line numbers: baseline {BASE}')
unknown = [w for w in WANT if w not in VARIANTS and w not in DROPS]
if unknown: sys.exit(f'unknown variants {unknown}')
for name in WANT or list(VARIANTS) + list(DROPS):
    VERBOSE = name == 'control'
    units, edits = VARIANTS.get(name) or (list(DROPS[name]), [])
    drop = DROPS.get(name, {})
    tree = dict(PRISTINE)
    print(f'\n## {name}')
    try:
        for e in edits: e(tree)
        for u in UNITS:
            p = UNITS[u][0]
            tree[p] = instrument(u, tree[p], drop.get(u, ()))
        tree[TW] = wrap_writer(tree[TW])
    except NotApplied as x:
        print(f'NOT APPLIED, not run: {x}'); continue
    for p, s in tree.items():
        q = os.path.join(T, p)
        if open(q).read() != s: open(q, 'w').write(s)
    for u in units:
        report(u, UNITS[u][3], run(u, UNITS[u][3]), drop.get(u, ()))
        if (name == 'control' or name.startswith('bound-')) and UNITS[u][4] is not None:
            report(u, UNITS[u][4], run(u, UNITS[u][4]))
    sys.stdout.flush()
