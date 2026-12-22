#!/usr/bin/env python3
"""One-off for M-05 step (6) third batch, part 1 (cycle 51, lane B): what does every write of the batch's units do, and
what does every assertion depend on?

usage (repository root): python3 -I variants.py <scratch-dir> <ref> [variant ...] > <output>

Works only on a copy of <ref> exported into <scratch-dir>/tree. In that copy the units are instrumented, without changing
what they do:
  CALL   every call of a deleted write in a unit prints its baseline line when it is reached;
  OUT    the seven writes of TestWriter print whether they returned or which error they raised;
  VAL    every `assert_*` statement of a unit is wrapped so that it prints ok or FAILED and the unit goes on; one run
         therefore gives the value of every assertion, not only of the first one that fails. A `fail(...)` or an `unwrap`
         still ends the unit; the assertions after it are listed as not reached.
All line numbers are lines of the baseline e225a67: the n-th call (assertion) of the unit in <ref> is the n-th call
(assertion) of the unit at the baseline; the script stops if the numbers of calls or of assertions differ.

A variant changes product code (or, for `drop-*` and `decl-*`, the test) at places that must match exactly the stated
number of times; otherwise the variant is reported as not applied and is not run. `control` is the instrumented copy.
Unit H is not a unit of the batch: `nmd_handler_run` (baseline 294-306), the same writes from an action handler.
"""
import os, re, subprocess, sys

S, REF = sys.argv[1:3]
WANT = sys.argv[3:]
ROOT = os.getcwd()
BASE = 'e225a67'
T = os.path.join(S, 'tree')
EP = 'src/async_computations/external_process_test.mbt'
SQ = 'src/computations/scoped_sequence_contract_test.mbt'
NM = 'src/now_ms_default_insert_paths_test.mbt'
RT = 'src/runtime/runtime_test.mbt'
TW = 'src/runtime/test_writer.mbt'
CT = 'src/runtime/controller.mbt'
PR = 'src/runtime/protocol.mbt'
RI = 'src/runtime/row_insert.mbt'
SS = 'src/computations/scoped_sequence.mbt'
# unit: file, first line of the unit's header at the baseline, last line, block on SQLite, block on PostgreSQL
UNITS = {
    'C2-09': (EP, 1084, 1818, 0, None),  # one block runs both databases
    'C2-13': (SQ, 32, 1243, 0, 1),
    'C2-14': (SQ, 1267, 1895, 2, 3),
    'C2-37': (NM, 319, 355, 2, 3),
    'C2-38': (NM, 708, 739, 14, 15),
    'C2-39': (NM, 1183, 1233, 24, 25),
    'C2-40': (NM, 1251, 1351, 26, 27),
    'C2-41': (NM, 1523, 1597, 30, 31),
    'C2-42': (NM, 1617, 1651, 34, 35),
    'C2-43': (NM, 1654, 1727, 32, 33),
    'C2-48': (RT, 934, 1167, 1, None),   # SQLite only
    'C2-49': (RT, 1772, 2073, 4, None),  # SQLite only
    'H': (NM, 294, 306, 0, 1),
}
NMD = ['C2-37', 'C2-38', 'C2-39', 'C2-40', 'C2-41', 'C2-42', 'C2-43', 'H']
GUARD = ['C2-09', 'C2-13', 'C2-48', 'C2-49']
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
    calls = [i for i in range(a, b + 1) if CALL_B.search(L[i - 1]) and 'write_ctx' not in L[i - 1]]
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
    if uid != 'H' and (len(at) != len(calls) or any(CAP not in lines[i] for i in at)):
        raise NotApplied(f'{uid}: {len(at)} writer calls, {len(calls)} at the baseline')
    if uid != 'H':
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


MASK = '{ ignore(lift_runtime_error("%s", err)); RuntimeError::ActionFailed(interaction="variant", message="masked") },'
PROP = re.compile(r'^ +sched\.propagate_with_async_hooks\($', re.M)


def no_propagate(tree):
    lines = tree[TW].split('\n'); n = 0; i = 0; out = []
    while i < len(lines):
        if PROP.match(lines[i]):
            i = close_of(lines, i) + 1; n += 1; continue
        out.append(lines[i]); i += 1
    if n != 7: raise NotApplied(f'{TW}: {n} propagation calls, expected 7')
    tree[TW] = '\n'.join(out)


def commit_then_raise(tree):
    """TestWriter::create_fact keeps the rows of a write whose propagation failed, and reports the error afterwards."""
    s = tree[TW]
    i = s.index('pub async fn TestWriter::create_fact('); j = s.index('\n///|', i); b = s[i:j]
    for old, new in [('  let (rec, events) :', '  let deferred : Ref[RuntimeError?] = Ref(None)\n  let (rec, events) :'),
                     ('        full_old_record_entities=Some(dyn_full),\n      )\n', '        full_old_record_entities=Some(dyn_full),\n      ) catch {\n        e => deferred.val = Some(e)\n      }\n'),
                     ('  let ev_id = match rec.id() {', '  if deferred.val is Some(e) {\n    raise e\n  }\n  let ev_id = match rec.id() {')]:
        if b.count(old) != 1: raise NotApplied(f'{TW} create_fact: {old[:50]!r} matched {b.count(old)} times')
        b = b.replace(old, new)
    tree[TW] = s[:i] + b + s[j:]


ALL = [u for u in UNITS if u != 'H']
VARIANTS = {
    'control': (ALL + ['H'], []),
    # (b) guard
    'tw-no-guard': (ALL, [rsub(TW, r'^ *self\.derived_guard\.check_\w+\(.*\)\n', '', 7)]),
    'tw-guard-too-strict': (['C2-48', 'C2-49'], [infn(TW, f'pub async fn TestWriter::{m}(', '  let self = self.controller\n', '  let self = self.controller\n  if %s.contains("%s") {\n    raise RuntimeError::DerivedFieldWriteForbidden(entity=%s, field="%s")\n  }\n' % (d, f, e, f)) for m, d, f, e in (('create_fact', 'data', 'author', 'entity_name'), ('create_relation', 'properties', 'weight', 'relation_name'))]),
    'awc-no-guard': (GUARD, [infn(PR, 'pub fn DerivedFieldGuard::check_action_create(', '  if !visibility_allows_co_owned_write(visibility) {\n    return self.check_write(entity_name, fields)\n  }\n', '  if true {\n    return\n  }\n'),
                             infn(PR, 'pub fn DerivedFieldGuard::check_action_update(', '  if !visibility_allows_co_owned_write(visibility) {\n    return self.check_write(entity_name, patch)\n  }\n', '  if true {\n    return\n  }\n')]),
    # (c) an error raised while a write propagates, or by the insert, reaches the caller as it is
    'tw-mask-error': (ALL, [sub(TW, 'lift_runtime_error("create_fact", err),', MASK % 'create_fact', 1),
                            sub(TW, 'lift_runtime_error("create_facts_batch", err),', MASK % 'create_facts_batch', 1)]),
    # (a) one write is one transaction
    'tw-commit-then-raise': (['C2-13', 'C2-14', 'C2-41'], [commit_then_raise]),
    # (e) the writes are the input of the computations
    'tw-no-propagate': (ALL, [no_propagate]),
    'seq-first-value-plus-1': (['C2-13', 'C2-14'], [sub(SS, 'let mut seed_before_first = spec.initial_value - spec.step\n', 'let mut seed_before_first = spec.initial_value - spec.step + 1L\n', 1)]),
    'custom-event-never-matches': (['C2-13', 'C2-14'], [infn('src/computations/deps_common.mbt', 'fn event_matches_any_dep(', '      return true', '      return false')]),
    # clock: which reading does an assertion see
    'tw-clock-plus-1': (NMD, [sub(TW, 'let now_ms = self.clock.now_ms()\n', 'let now_ms = self.clock.now_ms() + 1L\n', 7)]),
    'awc-clock-plus-1': (NMD, [infn(CT, f'pub async fn ActionWriteContext::{m}(', '    self.current_ms,\n', '    self.current_ms + 1L,\n') for m in ('create_fact', 'create_facts_batch', 'create_relation')]),
    'computation-clock-plus-1': (NMD, [sub(PR, '    self.insert_clock_ms,\n  )\n', '    self.insert_clock_ms + 1L,\n  )\n', 4)]),
    # clock: which insert form resolves the default
    'no-clock-row': (NMD, [infn(RI, 'async fn insert_entity_row_in_tx(', 'resolve_insert_row(storage, entity_name, fields, now_ms)', '{\n    ignore(now_ms)\n    materialize_rsm_initial_fields(storage, entity_name, fields)\n  }')]),
    'no-clock-batch': (NMD, [infn(RI, 'fn resolve_insert_rows(', 'resolve_clock_defaults(clock_properties, row, now_ms)', 'ignore((clock_properties, now_ms))\n    row')]),
    'no-clock-link': (NMD, [infn(RI, 'async fn insert_relation_link_in_tx(', '  let resolved = resolve_insert_row(', '  let resolved = properties\n  let _ = resolve_insert_row(')]),
    'no-clock-upsert': (NMD, [infn(RI, 'async fn upsert_entity_row_by_key_in_tx(', '  let resolved = resolve_insert_row(storage, entity_name, fields, now_ms)', '  ignore(now_ms)\n  let resolved = fields')]),
    'no-clock-ensure': (NMD, [infn(RI, 'async fn ensure_entity_row_by_key_in_tx(', '  let resolved = resolve_insert_row(storage, entity_name, fields, now_ms)', '  ignore(now_ms)\n  let resolved = fields')]),
    'no-clock-merged-entity-input': (NMD, [infn(RI, 'fn clock_default_properties(', '      match table_map.get_merged_entity_input(record_name) {\n        Some(input) =>', '      match table_map.get_merged_entity_input(record_name) {\n        Some(input) if input.physical_base_name == "" =>'),
                                           infn(RI, 'fn clock_default_properties(', '        None => ()\n      }\n    }\n    None =>\n', '        _ => ()\n      }\n    }\n    None =>\n')]),
    'no-clock-merged-relation-input': (NMD, [infn(RI, 'fn clock_default_properties(', '          match table_map.get_merged_relation_input(record_name) {\n            Some(input) =>', '          match table_map.get_merged_relation_input(record_name) {\n            Some(input) if input.physical_base_name == "" =>'),
                                             infn(RI, 'fn clock_default_properties(', '            None => ()\n          }\n        }\n        None => ()\n', '            _ => ()\n          }\n        }\n        None => ()\n')]),
    # a later write leaves a value alone: what if the computation did not leave it alone
    'projection-update-touches-clock': (['C2-38'], [infn('src/computations/keyed_projection.mbt', 'async fn KeyedProjectionHandle::update_locked_entity_if_changed(', '  let updated = ctx.update_owned_entity(', '  if target_entity == "NmdProjected" {\n    patch.set("stamped_at", @driver.SqlValue::Int(1L))\n  }\n  let updated = ctx.update_owned_entity(')]),
    'existing-host-is-rewritten': (['C2-39'], [sub('src/computations/agg_common.mbt', '              query=@storage.AttributeQuery::Fields(["id"]),\n            )\n            if rows.length() > 0 {\n', '              query=@storage.AttributeQuery::Fields(["id"]),\n            )\n            if rows.length() > 0 && !allow_auto_create {\n', 1),
                                              infn(RI, 'async fn ensure_entity_row_by_key_in_tx(', '  storage.ensure_record_by_key_in_tx(', '  let (rec, created) = storage.ensure_record_by_key_in_tx('),
                                                infn(RI, 'async fn ensure_entity_row_by_key_in_tx(', '  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }\n', '  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }\n  if !created {\n    ignore(\n      storage.upsert_by_key_in_tx(@kernel.Cap::mint(), tx, entity_name, key_properties, resolved, []) catch {\n        err => raise RuntimeError::Storage(err)\n      },\n    )\n  }\n  (rec, created)\n')]),
    'seq-allocates-on-rush-update': (['C2-13'], [infn(SS, 'ScopedSequenceHandle with fn resolve_target_ids(', '  if event.kind == @core.MutationEventKind::Create &&\n    event.record_name', '  if (event.kind == @core.MutationEventKind::Create || event.changed_keys.contains("rush")) &&\n    event.record_name'),
                                                 infn(SS, 'ScopedSequenceHandle with fn apply_event(', '  if rid.length() == 0 ||\n', '  if event.kind == @core.MutationEventKind::Update && event.changed_keys.contains("rush") {\n    return @runtime.ComputationHandle::compute_full(self, ctx, Some(rid))\n  }\n  if rid.length() == 0 ||\n')]),
    'seq-init-takes-min': (['C2-13'], [infn(SS, 'async fn compute_seed_from_initializer_for_spec(', 'if v > cur { max_val', 'if v < cur { max_val')]),
    'seq-init-ignores-filter': (['C2-13'], [infn(SS, 'async fn compute_seed_from_initializer_for_spec(', '      init_paths,\n      init.match_exp,\n', '      init_paths,\n      None,\n', 2)]),
    'seq-init-ignores-initial-value': (['C2-13'], [sub(SS, 'if max_existing > seed_before_first {', 'if true {', 1)]),
    'rules-before-clock': (NMD, [infn(RI, 'fn resolve_insert_row(', '  materialize_rsm_initial_fields(\n    storage,\n    record_name,\n    with_clock,\n    extra_eval_fields~,\n  )', '  ignore(with_clock)\n  let initial = materialize_rsm_initial_fields(\n    storage,\n    record_name,\n    fields,\n    extra_eval_fields~,\n  )\n  resolve_clock_defaults(clock_default_properties(storage, record_name), initial, now_ms)'),
                                 infn(RI, 'fn resolve_insert_rows(', '  materialize_rsm_initial_fields_batch(storage, record_name, with_clock)', '  ignore(with_clock)\n  materialize_rsm_initial_fields_batch(storage, record_name, rows).map(fn(row) {\n    resolve_clock_defaults(clock_properties, row, now_ms)\n  })')]),
    # (d) the declared constraint
    'decl-check-loose': (['C2-41'], [infn(NM, 'fn nmd_ordering_schema(', '@core.ScalarExpr::int(1000L)', '@core.ScalarExpr::int(100000L)')]),
}
# drop-k: the k-th statement `let _ = <write>` outside `try` of every unit is put under `if false` (the units are independent).
DROPPABLE = {
    'C2-09': [1131], 'C2-13': [292, 300, 308, 316, 554, 1175], 'C2-14': [1575], 'C2-37': [323, 324, 328, 340],
    'C2-38': [730], 'C2-39': [1224, 1227, 1228], 'C2-41': [1534, 1535, 1551, 1592], 'C2-42': [1643, 1645, 1646],
    'C2-43': [1703, 1710, 1716], 'C2-48': [1156],
}
DROPS = {f'drop-{k + 1}': {u: {v[k]} for u, v in DROPPABLE.items() if k < len(v)} for k in range(6)}
DROPS['drop-try-679'] = {'C2-13': {679}}  # the write of the first `try` whose outcome the unit ignores


def run(uid, block):
    r = sh('moon', 'test', '--target', 'native', UNITS[uid][0], '-i', str(block), cwd=T)
    return r.stdout + r.stderr


def report(uid, block, out, dropped=()):
    _, calls, asserts = BL[uid]
    db = 'sqlite' if block == UNITS[uid][3] else 'postgres'
    if uid == 'C2-09': db = 'both databases'
    total = re.search(r'Total tests: .*', out)
    print(f'{uid} [{db}, block {block}]: ' + (total.group(0) if total else 'NO TEST RESULT'))
    if not total:
        print('   ' + '\n   '.join(l for l in out.split('\n') if 'rror' in l and 'C51B' not in l)[:1500])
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
    if uid != 'H':
        okc = [n for n in calls if n in seen and all(x == 'ok' for x in seen[n])]
        print(f'   writes: {len(calls)} calls; returned: {len(okc)}' + (f'; {" ".join(map(str, okc))}' if VERBOSE else ''))
        for n in calls:
            if n in dropped: print(f'     {n}: left out by the variant')
            elif n not in seen: print(f'     {n}: NOT REACHED')
            else:
                for x in sorted(set(seen[n]) - {'ok'}): print(f'     {n}: {x[:230]}')
    bad = [n for n in asserts if n in vals and 'FAILED' in vals[n]]
    miss = [n for n in asserts if n not in vals]
    print(f'   assertions: {len(asserts)}; ok: {len(asserts) - len(bad) - len(miss)}; FAILED: {" ".join(map(str, bad)) or "none"}; not reached: {" ".join(map(str, miss)) or "none"}')
    if total and re.search(r'failed: [1-9]', total.group(0)):
        why = [l.strip() for l in out.split('\n') if re.search(r'FAILED:|failed: |unexpected|abort|panic|RUNTIME ERROR', l) and 'C51B' not in l and 'Total tests' not in l]
        print('   ended by: ' + ' / '.join(w.replace(T + '/', '')[:230] for w in why[:3]))


PATHS = [EP, SQ, NM, RT, TW, CT, PR, RI, SS, 'src/computations/deps_common.mbt', 'src/computations/keyed_projection.mbt', 'src/computations/agg_common.mbt']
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
        if name == 'control' and UNITS[u][4] is not None:
            report(u, UNITS[u][4], run(u, UNITS[u][4]))
    sys.stdout.flush()
