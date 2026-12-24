# for each key: reached by P1 entries (path.py logic) and the REPORT/GUARDED declarations below it (P1 descent)
import sys, collections, importlib.util, io, contextlib
T = sys.argv[1]; keys = sys.argv[2:]
spec = importlib.util.spec_from_file_location('p1x', 'docs/write-surface-closure/evidence/cycle-40/lane-b/p1/p1x.py')
C = 'require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned'.split()
sys.argv = ['p1x', T, 'all'] + C
mod = importlib.util.module_from_spec(spec)
with contextlib.redirect_stdout(io.StringIO()):
    try: spec.loader.exec_module(mod)
    except SystemExit: pass
union = []
for g in mod.groups: union += mod.entries_of(g)
seen_all, rep_all, grd_all = mod.run(union)
for k in keys:
    seen, rep, grd = mod.run([k])
    print(f'{k}\treached-by-entries={k in seen_all}\tbelow: ' + ', '.join(sorted(mod.names.get(x, x) for x in rep)) + (' | guarded: ' + ', '.join(sorted(mod.names.get(x, x) for x, _ in grd)) if grd else ''))
