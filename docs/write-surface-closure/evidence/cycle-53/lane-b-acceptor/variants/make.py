"""Writes variants-own.json: the acceptor's variants of lane B's change. usage: python3 -I make.py <repo> <worker variants.json> <out>"""
import json, sys
repo, theirs, out = sys.argv[1:]
M = 'src/migration/'
F = json.load(open(theirs))['files']
V = []
def v(name, f, old, new, ctx=None):
    s = open(f'{repo}/{M}{f}').read()
    if ctx:                       # old within a unique context
        assert s.count(ctx) == 1, (name, 'ctx', s.count(ctx)); assert ctx.count(old) == 1, (name, ctx.count(old))
        old, new = ctx, ctx.replace(old, new)
    assert s.count(old) == 1, (name, s.count(old))
    V.append({'name': name, 'edits': [{'file': M + f, 'old': old, 'new': new}]})
W, S, X = 'computation_writes.mbt', 'computation_succession.mbt', 'recompute_executor.mbt'
ONE = 'target_property == Some(@core.hard_deletion_property_name)'
# where the deletion of a target of columns is decided, one site at a time
v('D1 order: only the single column ends rows', 'dependency_graph.mbt', 'ca.decides_existence()', 'ca.' + ONE)
v('D2 audited record: only the single column', 'destructive_audit.mbt', 'comp.decides_existence()', 'comp.' + ONE)
v('D3 scope with no row: only the single column', 'destructive_audit.mbt', 'Some(c) if c.decides_existence() =>', 'Some(c) if c.' + ONE + ' =>')
v('D4 inexact scope: only the single column', 'destructive_audit.mbt', '            if c.decides_existence() {', '            if c.' + ONE + ' {')
v('D5 requirement of an inexact scope: only the single column', 'diff_validation.mbt', '          c.decides_existence() &&', '          c.' + ONE + ' &&')
v('D6 blocking without a scope: only the single column', 'diff_validation.mbt', '        if c.decides_existence() &&', '        if c.' + ONE + ' &&')
v('D7 gate in the run: only the single column', X, 'comp_manifest.decides_existence()', 'comp_manifest.' + ONE)
# writing
v('E1 a one as an integer deletes nothing', W, '    Int(n) => n != 0L\n', '    Int(_) => false\n')
v('E2 a false value deletes too', W, '    Bool(true) => true\n', '    Bool(_) => true\n')
v('E3 columns next to the deletion are written first', W, '    return\n  }\n  let changed', '  }\n  let changed')
v('E4 a change of a global value is not reported', X, '      if change is Some(event) {\n        emitted_out.push(event)\n      }\n', '      ignore(change)\n')
v('E5 the counters of an aggregate are written without asking', 'set_backfill.mbt', '      authorize_rebuild_write(\n        storage,\n        owner,\n        InternalState(family=BooleanCounters),\n      )\n', '')
v('E6 a binding is found by its target', W, '    if @runtime.declared_computation_id(binding) == manifest.id {', '    if @runtime.ComputationTarget::of_binding_target(binding.target).source_key() == manifest.data_context {')
# succession
v('F1 the state is cleared only when something is rebuilt', X, '  if rebuild_plan.length() == 0 {\n    return {\n      emitted_events: emitted,\n      invalidated_async_task_count: invalidated_async_tasks,\n    }\n  }\n', '', None)
V.pop()
s = open(f'{repo}/{M}{X}').read()
clear = '  clear_state_of_earlier_targets_in_tx(\n    controller, tx, previous_manifest, next_manifest,\n  )\n\n  if rebuild_plan.length() == 0 {\n    return {\n      emitted_events: emitted,\n      invalidated_async_task_count: invalidated_async_tasks,\n    }\n  }\n'
assert s.count(clear) == 1
c, rest = clear.split('\n\n', 1)
V.append({'name': 'F1 the state is cleared only when something is rebuilt', 'edits': [{'file': M + X, 'old': clear, 'new': rest + c + '\n'}]})
v('F2 an account that cannot be read is passed over', S, '    let account = @json.parse(raw) catch { _ => return None }\n    guard account is Array(entries) else { return None }\n', '    let account = @json.parse(raw) catch { _ => continue }\n    guard account is Array(entries) else { continue }\n')
v('F3 an entry of another kind is passed over', S, '        _ => return None\n', '        _ => ()\n')
v('F4 links of an earlier computation stay', S, '      for link in links {\n        let (source_id, target_id) = link\n', '      for link in links[:0] {\n        let (source_id, target_id) = link\n')
v('F5 rows without an account are looked for in entities only', S, '        !storage.find_relations_in_tx(tx, c.target_record).is_empty()\n', '        false\n')
v('F6 rows without an account are looked for in relations only', S, '        storage.find_one_in_tx(tx, c.target_record, All) is Some(_)\n', '        false\n')
v('F7 an identity is new for the relation of that name only', S, '      !(c.target_kind == "entity" &&\n', '      !(c.target_kind == "relation" &&\n')
v('F8 the account of the next one is read', S, '      read_account_of_rows_in_tx(tx, earlier) is Some(rows)', '      read_account_of_rows_in_tx(tx, c) is Some(rows)')
v('F9 the account is one of every id that begins alike', S, '[Text(@storage.internal_state_namespace(TransformSource, c.id))]', '[Text("__axiom_state__:tf:")]')
json.dump({'files': F, 'variants': V}, open(out, 'w'), indent=1, ensure_ascii=False)
print(len(V))
