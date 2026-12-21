# Acceptor c44 lane B, one-off: one shortest call path (P1 descent, stopping at guarded declarations) from the P1
# entries (union of groups) to each target key. usage (checkout root): python3 -I path.py <tables> <target-key>...
import sys, collections, importlib.util, io, contextlib
T = sys.argv[1]; targets = sys.argv[2:]
spec = importlib.util.spec_from_file_location('p1x', 'docs/write-surface-closure/evidence/cycle-40/lane-b/p1/p1x.py')
C = 'require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned'.split()
sys.argv = ['p1x', T, 'all'] + C
mod = importlib.util.module_from_spec(spec)
with contextlib.redirect_stdout(io.StringIO()):
    try: spec.loader.exec_module(mod)
    except SystemExit: pass
entries = []
for g in mod.groups: entries += [(g, k) for k in mod.entries_of(g)]
par = {}; q = collections.deque()
for g, k in entries:
    if k not in par: par[k] = ('ENTRY:' + g, None); q.append(k)
while q:
    x = q.popleft()
    if mod.guarded(x): continue
    for y in sorted(mod.down.get(x, ())):
        if y not in par: par[y] = (x, None); q.append(y)
for t in targets:
    if t not in par: print(f'{t}\tnot reached'); continue
    path = [t]
    while not par[path[-1]][0].startswith('ENTRY:'): path.append(par[path[-1]][0])
    print(par[path[-1]][0] + ' ' + ' -> '.join(f'{k} [{mod.names.get(k, "?")}]' for k in reversed(path)))
