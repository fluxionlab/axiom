"""Writes own.json (the acceptor's variants) and again.json (earlier variants whose edit lies in a declaration this fix changed).

usage: python3 -I make.py <tree of the fix> <output dir>
Run the results with docs/write-surface-closure/evidence/process-review-3/variants.py.
"""
import glob, json, os, re, subprocess, sys
TREE, OUT = sys.argv[1], sys.argv[2]
E = os.path.join(TREE, 'docs/write-surface-closure/evidence')
def git(*a): return subprocess.run(['git', '-C', TREE, *a], capture_output=True, text=True, check=True).stdout
def now(f): return open(os.path.join(TREE, f)).read()
def blocks(s): return re.split(r'(?m)^///\|\n', s)
def edit(f, old, new, nth=0):
    """The nth occurrence of old, widened to the left by whole lines until it is unique."""
    s = now(f); at = -1
    for _ in range(nth + 1): at = s.index(old, at + 1)
    a = s.rfind('\n', 0, at) + 1
    while s.count(s[a:at + len(old)]) > 1: a = s.rfind('\n', 0, a - 1) + 1
    return {'file': f, 'old': s[a:at + len(old)], 'new': s[a:at] + new}
P, M = 'src/runtime/protocol.mbt', 'src/migration/migrate.mbt'
TESTS = ['src/returned_output_changed_later_test.mbt', 'src/migration/returned_output_changed_later_wbtest.mbt',
         'src/computation_callback_event_copy_test.mbt']
own = []
def v(name, *edits): own.append({'name': name, 'edits': list(edits), 'killers': TESTS})
# The copies the ledger entry counts on that were there before, and that the worker's 32 variants do not remove.
s = P and now(P)
for m in re.finditer(r'\n  let (fields|patch|properties|deltas|key_properties) = \1\.copy\(\)', s):
    fn = re.findall(r'(?m)^pub async fn ComputationContext::(\w+)', s[:m.start()])[-1]
    line = m.group(0)[1:]
    nth = s[:m.start() + 1].count(line)
    v(f'x context {fn}: {m.group(1)}', edit(P, line, f'  let {m.group(1)} = {m.group(1)}', nth))
v('x event: record', edit(P, 'record=event.record.map(fn(r) { r.clone() })', 'record=event.record'))
v('x event: old record', edit(P, 'old_record=event.old_record.map(fn(r) { r.clone() })', 'old_record=event.old_record'))
v('x event: keys', edit(P, 'changed_keys=event.changed_keys.copy()', 'changed_keys=event.changed_keys'))
# The checks read the copy, what runs after them the approved diff of the application.
v('x migrate: the diff of the options', edit(M, 'let approved_diff = validated.diff', 'let approved_diff = options.approved_diff.unwrap_or(validated.diff)'))
json.dump({'files': TESTS, 'variants': own}, open(os.path.join(OUT, 'own.json'), 'w'), ensure_ascii=False, indent=1)

files = [f for f in git('diff', '--name-only', '5f3fc84', '39cf46a', '--', 'src').split() if 'test' not in f]
changed = {f: [b for b in blocks(now(f)) if b not in set(blocks(git('show', '5f3fc84:' + f)))] for f in files}
again, seen = [], set()
for j in sorted(glob.glob(E + '/**/*.json', recursive=True), key=lambda j: 'whole-acceptor' not in j):
    try: d = json.load(open(j))
    except ValueError: continue
    if not (isinstance(d, dict) and isinstance(d.get('variants'), list)): continue
    for x in d['variants']:
        es = x.get('edits') or ([{k: x[k] for k in ('file', 'old', 'new')}] if 'file' in x else [])
        name = re.sub(r'^m5\d ', '', x['name'])
        if name in seen or not any(e['old'] in b for e in es for b in changed.get(e['file'], [])): continue
        if any(now(e['file']).count(e['old']) != 1 for e in es):
            print('does not apply any more:', name, os.path.relpath(j, E)); continue
        seen.add(name)
        again.append({'name': name, 'from': os.path.relpath(j, E), 'edits': es, 'killers': x.get('killers') or d.get('files') or []})
# Two older lists are kept in scripts only: the W variants of cycle 50 and one of cycle 51 (lane-b2). Those whose text is in a changed declaration:
import ast
src = open(E + '/cycle-50/lane-a/mutations.py').read(); tree = ast.parse(src); env = {}
for n in tree.body:
    if isinstance(n, ast.Assign) and any(getattr(t, 'id', '') in ('T', 'OUT', 'HOOK', 'V') or isinstance(t, ast.Tuple) for t in n.targets):
        try: exec(compile(ast.Module([n], []), '', 'exec'), env)
        except Exception: pass
KILL = ['src/computation_write_events_test.mbt', 'src/computation_write_events_batch_test.mbt', 'src/computation_write_order_test.mbt',
        'src/computation_callback_event_copy_test.mbt', 'src/computation_batch_notification_test.mbt']
older = []
def old(name, src, es):
    if not any(o in b for f, o, _ in es for b in changed.get(f, [])): return
    if any(now(f).count(o) != 1 for f, o, _ in es): print('does not apply any more:', name, [now(f).count(o) for f, o, _ in es]); return
    older.append({'name': name, 'from': src, 'edits': [{'file': f, 'old': o, 'new': n} for f, o, n in es], 'killers': KILL})
for name, es in env['V'].items(): old(name, 'cycle-50/lane-a/mutations.py', es)
old('no-initialization-of-created-rows', 'cycle-51/lane-b2/variants.py', [('src/runtime/scheduler.mbt',
    '      if initialized_by_node[t_node_idx].contains(rid) {\n', '      if true || initialized_by_node[t_node_idx].contains(rid) {\n')])
json.dump({'files': [], 'variants': older}, open(os.path.join(OUT, 'older.json'), 'w'), ensure_ascii=False, indent=1)
print(len(older), 'older:', [x['name'] for x in older])
json.dump({'files': [], 'variants': again}, open(os.path.join(OUT, 'again.json'), 'w'), ensure_ascii=False, indent=1)
print(len(own), 'own;', len(again), 'again:', '; '.join(x['name'] for x in again))
print('without killers:', [x['name'] for x in again if not x['killers']])
