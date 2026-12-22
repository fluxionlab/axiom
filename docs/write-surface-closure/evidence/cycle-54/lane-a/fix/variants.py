"""Removes one copy at a time from a clone of the fix and runs the two test files.

usage: python3 -B variants.py <tree of the fix> <clone to use> [name ...]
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
 ('decisions', V, 'let approved_diff = approved_diff.map(fn(d) { d.with_own_decisions() })\n', '\n', 0),
 ('decisions: ids', V, ' ids=ids.copy(),', ' ids~,', 0),
 ('decisions: mapping', V, 'mapping=mapping.copy()', 'mapping~', 0),
 ('handler row', D, 'record: record.map(fn(row) { row.clone() })', 'record', 0),
 ('generator row', X, 'property_name, rec.clone(), now_ms', 'property_name, rec, now_ms', 0),
]
TESTS = ['src/returned_output_changed_later_test.mbt', 'src/migration/returned_output_changed_later_wbtest.mbt']
def run():
    out, failed = [], []
    for t in TESTS:
        r = subprocess.run(['moon', 'test', '--target', 'native', t], cwd=CLONE, capture_output=True, text=True)
        o = r.stdout + r.stderr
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
    if ONLY and name not in ONLY: continue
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
