"""Second re-acceptance: writes own.json (the acceptor's variants), again.json and older.json (earlier variants whose edit lies in a
declaration changed between 2b6bf46 and 978c3e8, selected as variants/make.py does it, without the rework's own two lists).

usage: python3 -I r3-make.py <tree> <output dir>
"""
import glob, json, os, re, subprocess, sys
TREE, OUT = sys.argv[1], sys.argv[2]
E = os.path.join(TREE, 'docs/write-surface-closure/evidence')
src = open(os.path.join(E, 'cycle-54/lane-a-fix-acceptor/variants/make.py')).read()
def git(*a): return subprocess.run(['git', '-C', TREE, *a], capture_output=True, text=True, check=True).stdout
def now(f): return open(os.path.join(TREE, f)).read()
def blocks(s): return re.split(r'(?m)^///\|\n', s)
mine = []
P, R, SC, A = 'src/runtime/protocol.mbt', 'src/runtime/read_query.mbt', 'src/runtime/scheduler.mbt', 'src/runtime/async_hook.mbt'
HOOK, SECRET = ['src/hook_events_changed_test.mbt'], ['src/secret_rule_changed_later_test.mbt']
def v(name, killers, *edits):
    for f, o, n in edits: assert now(f).count(o) == 1, (name, now(f).count(o))
    mine.append({'name': name, 'edits': [{'file': f, 'old': o, 'new': n} for f, o, n in edits], 'killers': killers})
v('r3 a copied event keeps the old row', HOOK, (P, 'old_record=event.old_record.map(fn(r) { r.clone() }),', 'old_record=event.old_record,'))
v('r3 a copied event keeps the row', HOOK, (P, 'record=event.record.map(fn(r) { r.clone() }),\n    old_record', 'record=event.record,\n    old_record'))
v('r3 a copied event keeps the changed keys', HOOK, (P, 'changed_keys=event.changed_keys.copy(),\n  )\n}\n\n///|\n/// Copies of `events`', 'changed_keys=event.changed_keys,\n  )\n}\n\n///|\n/// Copies of `events`'))
v('r3 lookups are copied after the rows are read', SECRET,
  (R, '  let lookups = lookups.copy()\n  let hydrated = match self {\n    ReadExecutor::Driver(driver) =>\n      storage.hydrate_equi_joins(driver, records, lookups) catch {',
      '  let hydrated = match self {\n    ReadExecutor::Driver(driver) =>\n      storage.hydrate_equi_joins(driver, records, lookups.copy()) catch {'))
body = next(b for b in blocks(now(R)) if 'fn Controller::execute_get_query_with_audit_ids(' in b)
m = re.search(r'  let effective_modifier = merge_get_modifier\(policy_mod, caller_mod\)\.map\(m => \{\n    \.\.m,\n    order_by: m\.order_by\.copy\(\),\n  \}\)\n', body)
print(body[m.end():m.end() + 1500])
part = src[src.index('files = [f for f in git('):]
part = part.replace("'5f3fc84', '39cf46a'", "'2b6bf46', '978c3e8'").replace("'5f3fc84:'", "'2b6bf46:'").replace("'whole-acceptor' not in j", "'whole-acceptor' not in j")
part = part.replace('    try: d = json.load(open(j))', "    if 'lane-a-rework2' in j: continue\n    try: d = json.load(open(j))")
assert '5f3fc84' not in part and 'lane-a-rework2' in part
own = mine
exec(part)
json.dump({'files': [], 'variants': mine}, open(os.path.join(OUT, 'own.json'), 'w'), ensure_ascii=False, indent=1)
