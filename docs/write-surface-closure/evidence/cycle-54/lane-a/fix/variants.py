"""Removes one copy at a time from a clone of the fix and runs the four test files.

usage: python3 -B variants.py <tree of the fix> <clone to use> [name ...]
A name ending in * stands for every variant that begins with what is before it: 'given *' are those of the rework.
A variant that no test catches is printed as MISSED. The clone is changed; the tree is not.
"""
import subprocess, sys, os, re, shutil
TREE, CLONE = sys.argv[1], sys.argv[2]
ONLY = sys.argv[3:]
P, C, S = 'src/runtime/protocol.mbt', 'src/runtime/controller.mbt', 'src/runtime/scheduler.mbt'
T, H = 'src/computations/transform.mbt', 'src/async_computations/handle.mbt'
R, D = 'src/computations/record_state_machine.mbt', 'src/migration/diff.mbt'
V, X = 'src/migration/diff_validation.mbt', 'src/migration/recompute_executor.mbt'
# name, file, text, replacement, which occurrence
VARIANTS = [
 ('plan_incremental', P, 'plan_incremental(event).settled()', 'plan_incremental(event)', 0),
 ('compute_full', P, 'compute_full(ctx, id).settled()', 'compute_full(ctx, id)', 0),
 ('compute_incremental', P, 'compute_incremental(ctx, event, id, last).settled()', 'compute_incremental(ctx, event, id, last)', 0),
 ('apply_event', P, 'apply_event(ctx, event, id, last).settled()', 'apply_event(ctx, event, id, last)', 0),
 ('patch', P, 'RecordPatch(patch.copy())', 'RecordPatch(patch)', 0),
 ('task arguments', P, 'AsyncScheduled(detached_json(payload))', 'AsyncScheduled(payload)', 0),
 ('plan payload', P, '=> Async(detached_json(payload))', '=> Async(payload)', 0),
 ('json: nested objects', P, 'copied.set(key, detached_json(value))', 'copied.set(key, value)', 0),
 ('json: arrays', P, 'Array(items) => Json::array(items.map(detached_json))', 'Array(_) => json', 0),
 ('json: inside arrays', P, 'items.map(detached_json)', 'items.copy()', 0),
 ('hook returned, controller', C, 'phase1_wave.push(detached_event(ev))', 'phase1_wave.push(ev)', 0),
 ('hook returned, dispatch', C, 'phase1_wave.push(detached_event(ev))', 'phase1_wave.push(ev)', 1),
 ('hook given, controller', C, 'detached_events(wave_input)', 'wave_input', 0),
 ('hook given, dispatch', C, '      detached_events(events),', '      events.copy(),', 0),
 ('after_dispatch, interaction', C, 'mutations: detached_events(events),', 'mutations: events.copy(),', 0),
 ('after_dispatch, event source', C, 'mutations: detached_events(events),', 'mutations: events.copy(),', 1),
 ('scheduled told, output', S, 'detached_json(payload),', 'payload,', 0),
 ('scheduled told, plan', S, 'detached_json(payload),', 'payload,', 1),
 ('transform data', T, 'settled_transform_rows(f(ctx, record))', 'f(ctx, record)', 0),
 ('transform event', T, 'settled_transform_rows(f(ctx, event))', 'f(ctx, event)', 0),
 ('transform rows', T, 'EntityRow(fields.copy())', 'EntityRow(fields)', 0),
 ('transform links', T, 'properties=properties.copy()', 'properties~', 0),
 ('async result', H, 'match result.settled() {', 'match result {', 0),
 ('async rows', H, 'records.map(fn(r) { r.copy() })', 'records.copy()', 0),
 ('async row list', H, 'EntityRecords(records.map(fn(r) { r.copy() }))', '{ for i, r in records { records[i] = r.copy() }; EntityRecords(records) }', 0),
 ('async links', H, 'properties: link.properties.copy()', 'properties: link.properties', 0),
 ('machine host row', R, 'host_rec.clone()', 'host_rec', 0),
 ('decisions', V, 'let approved_diff = approved_diff.map(d => d.handed_over())\n', '\n', 0),
 ('decisions: ids', V, ' ids=ids.copy(),', ' ids~,', 1),
 ('decisions: mapping', V, 'mapping=mapping.copy()', 'mapping~', 0),
 ('handler row', D, 'record: record.map(fn(row) { row.clone() })', 'record', 0),
 ('generator row', X, 'property_name, rec.clone(), now_ms', 'property_name, rec, now_ms', 0),
]

E_, O, Q = 'src/async_computations/external_process.mbt', 'src/async_computations/outbox.mbt', 'src/computations/scoped_sequence.mbt'
F, G = 'src/migration/manifest.mbt', 'src/migration/migrate.mbt'
def given(name, f, a, b, nth=0): VARIANTS.append(('given ' + name, f, a, b, nth))
# the write methods of an action
given('create_fact', C, '  let data = data.copy()\n', '')
given('create_facts_batch', C, 'rows.map(row => row.copy())', 'rows')
given('create_facts_batch: columns', C, 'rows.map(row => row.copy())', 'rows.copy()')
given('update_fact: columns', C, '  let patch = patch.copy()\n', '')
given('update_fact: condition', C, '  let match_exp = detached_match(match_exp)\n', '', 0)
given('delete_fact: condition', C, '  let match_exp = detached_match(match_exp)\n', '', 1)
given('create_relation', C, '  let properties = properties.copy()\n', '', 0)
given('update_relation', C, '  let properties = properties.copy()\n', '', 1)
# those of a computation
given('update_owned_entity: condition', P, '  let match_exp = detached_match(match_exp)\n', '', 0)
given('delete_owned_entity: condition', P, '  let match_exp = detached_match(match_exp)\n', '', 1)
# the conditions
given('match In', P, '    In(key, values) => In(key, values.copy())', '    In(_, _) => match_exp')
given('match NotIn', P, '    NotIn(key, values) => NotIn(key, values.copy())', '    NotIn(_, _) => match_exp')
given('match RelationMatch', P, 'RelationMatch(relation, detached_match(of_target))', 'RelationMatch(relation, of_target)')
given('match RelationLinkMatch: link', P, 'detached_match(of_link)', 'of_link')
given('match RelationLinkMatch: target', P, 'detached_match(of_target)', 'of_target', 1)
given('match Exists: pairs', P, 'join_pairs=join_pairs.copy()', 'join_pairs~', 0)
given('match Exists: filter', P, 'filter=detached_match(filter)', 'filter~', 0)
given('match NotExists: pairs', P, 'join_pairs=join_pairs.copy()', 'join_pairs~', 1)
given('match NotExists: filter', P, 'filter=detached_match(filter)', 'filter~', 1)
given('match And: left', P, 'And(detached_match(left)', 'And(left')
given('match And: right', P, 'And(detached_match(left), detached_match(right))', 'And(detached_match(left), right)')
given('match Or: left', P, 'Or(detached_match(left)', 'Or(left')
given('match Or: right', P, 'Or(detached_match(left), detached_match(right))', 'Or(detached_match(left), right)')
given('match Not', P, 'Not(detached_match(inner))', 'Not(inner)')
# the outcome of an external process
given('outcome', E_, '  let outcome = outcome.handed_over()\n', '')
given('outcome: completed', E_, 'Completed(own(fields))', 'Completed(fields)')
given('outcome: failed', E_, 'Failed(own(fields))', 'Failed(fields)')
given('outcome: values', E_, 'copied.set(key, detached_json(value))', 'copied.set(key, value)', 1)
given('outcome: nested objects', E_, 'copied.set(key, detached_json(value))', 'copied.set(key, value)', 0)
given('outcome: arrays', E_, 'Array(items) => Json::array(items.map(detached_json))', 'Array(_) => json')
given('outcome: inside arrays', E_, 'items.map(detached_json)', 'items.copy()')
# after_dispatch
for i, way in enumerate(['get', 'interaction', 'event source']):
    given('after_dispatch, ' + way, C, 'after_dispatch_context.set(k, detached_json(v))', 'after_dispatch_context.set(k, v)', i)
# the sequence, the secrets, the manifest
given('sequence', Q, 'guard declared is Some(spec) && declared == Some(given) else {', 'let spec = given\n  guard declared == Some(given) else {')
given('secrets', O, 'let all_secrets = secret_values.copy()', 'let all_secrets = secret_values')
given('manifest', F, """  let json_str = manifest.to_canonical_json_string()
  ensure_migration_manifest_table(driver)
""", """  ensure_migration_manifest_table(driver)
  let json_str = manifest.to_canonical_json_string()
""")
# migrate
given('migrate: diff', G, 'approved_diff: options.approved_diff.map(d => d.handed_over()),', '')
for m in ['event_rebuild', 'async_completion', 'default_generators', 'state_values']:
    given('migrate: ' + m, G, f'options.handlers.{m}.copy()', f'options.handlers.{m}')
# the parts of a diff
given('diff: changes', V, '    changes,\n    required_decisions,', '    changes: { let _ = changes; self.changes },\n    required_decisions,')
given('diff: previous filter', V, 'previous_filter_json=previous_filter_json.map(detached_json)', 'previous_filter_json~')
given('diff: next filter', V, 'next_filter_json=next_filter_json.map(detached_json)', 'next_filter_json~')
given('diff: nested objects', V, 'copied.set(key, detached_json(value))', 'copied.set(key, value)')
given('diff: arrays', V, 'Array(items) => Json::array(items.map(detached_json))', 'Array(_) => json')
given('diff: inside arrays', V, 'items.map(detached_json)', 'items.copy()')
given('diff: required decisions', V, '    required_decisions,\n    decisions,', '    required_decisions: { let _ = required_decisions; self.required_decisions },\n    decisions,')
for m in ['removed_state_names', 'added_state_names', 'next_node_names']:
    given('diff: ' + m, V, f'{m}={m}.copy()', f'{m}~')
given('diff: required ids', V, ' ids=ids.copy(),', ' ids~,', 0)
given('diff: decisions', V, '    decisions,\n    safety: {', '    decisions: { let _ = decisions; self.decisions },\n    safety: {')
given('diff: takeovers', V, 'self.summary.computation_takeovers.copy()', 'self.summary.computation_takeovers')
given('diff: blocking', V, 'self.safety.blocking_changes.copy()', 'self.safety.blocking_changes')
given('diff: scopes', V, 'destructive_scopes: self.safety.destructive_scopes.map(scope => {\n        ..scope,\n        ids: scope.ids.copy(),\n      }),', 'destructive_scopes: self.safety.destructive_scopes,')
given('diff: scope ids', V, 'ids: scope.ids.copy(),', 'ids: scope.ids,')
given('diff: reasons', V, 'self.compatibility.reasons.copy()', 'self.compatibility.reasons')

TESTS = ['src/given_values_changed_later_test.mbt', 'src/migration/given_values_changed_later_wbtest.mbt',
         'src/returned_output_changed_later_test.mbt', 'src/migration/returned_output_changed_later_wbtest.mbt']
def wanted(name): return not ONLY or any(name == o or o.endswith('*') and name.startswith(o[:-1]) for o in ONLY)
def run():
    out, failed = [], []
    for t in TESTS:
        r = subprocess.run(['moon', 'test', '--target', 'native', t], cwd=CLONE, capture_output=True, text=True)
        o = r.stdout + r.stderr
        if re.search(r'too many clients|remaining connection slots|too many connections|Is the server running on that host|failed: \S*DriverError\.ConnectionFailed', o): return 'UNUSABLE: PostgreSQL refused a connection', []
        m = re.search(r'Total tests: (\d+), passed: (\d+), failed: (\d+)', o)
        if not m:
            return 'DOES NOT COMPILE\n' + '\n'.join(l for l in o.splitlines() if 'rror' in l)[:600], []
        out.append(m.group(0)); failed += re.findall(r'\("([^"]+)"\) failed', o)
    return '; '.join(out), failed
files = sorted({v[1] for v in VARIANTS})
def restore():
    for f in files + TESTS:
        a, b = open(os.path.join(TREE, f)).read(), os.path.join(CLONE, f)
        if not os.path.exists(b) or open(b).read() != a: open(b, 'w').write(a)
restore()
if not ONLY:
    print('unchanged:', *run()[:1], flush=True)
missed = 0
for name, f, a, b, nth in VARIANTS:
    if not wanted(name): continue
    restore()
    s = open(os.path.join(CLONE, f)).read()
    parts = s.split(a)
    assert len(parts) > nth + 1, (name, len(parts) - 1)
    s = a.join(parts[:nth + 1]) + b + a.join(parts[nth + 1:])
    open(os.path.join(CLONE, f), 'w').write(s)
    res, failed = run()
    missed += not failed
    print(('caught' if failed else 'MISSED') + ' | ' + name + ' | ' + res + (' | ' + '; '.join(sorted(set(failed))) if failed else ''), flush=True)
restore()
print('missed', missed)
