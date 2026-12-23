#!/usr/bin/env python3
# HX-232 to HX-245: which request kinds a context lent there can make and have granted. The rule (src/runtime/write_authorization.mbt) grants a kind by the target of the owner of the
# context, not by the handle or the method. So for each row: can the context it is given have an owner with any target the rule has a branch for?
#   PinnedHandle   wraps the handle of every binding the schema declares (ComputationRegistry::build_handle_from_binding): any target.
#   the nine rows of built-in handles   the code of the application, given the context of whichever computation it runs for, makes the handle itself and calls the method with that context.
#                  That takes: a public constructor and a public registration of the callback, both without a capability; and nothing on the way to the callback that looks at the owner.
# usage (repository root, src/ = target): python3 -B kinds.py > kinds.txt
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../lane-c-a3-r2'))
import no_write as nw
R = open('src/runtime/pkg.generated.mbti', encoding='utf-8').read(); C = open('src/computations/pkg.generated.mbti', encoding='utf-8').read()
rows = {m[1]: (m[2], m[3]) for m in re.finditer(r'^\| (HX-2(?:3[2-9]|4[0-5])) \|[^|]*\| `impl \S+ for (\w+) :: (\w+)` \|', open('docs/write-surface-closure/population-additions.md', encoding='utf-8').read(), re.M)}
assert len(rows) == 14
REG = {'CustomHandle': 'register_custom_handlers', 'RealDictionaryHandle': {'compute_full': 'register_dictionary_compute', 'compute_incremental': 'register_dictionary_incremental'},
       'TransformHandle': 'register_transform_event_target', 'RecordStateMachineHandle': 'register_state_target', 'StateMachineHandle': 'register_state_target'}
free = lambda text, name: [l for l in text.split('\n') if re.match(r'pub (async )?fn ' + re.escape(name) + r'\(', l) and '@kernel.Cap' not in l]
print('# branches of the rule: request kind, targets of the owner it is granted for')
src = open('src/runtime/write_authorization.mbt', encoding='utf-8').read(); body = src[src.index('match (request, owner.map('):]
for k, t in (('EntityRows', 'Entity'), ('RelationLinks', 'Relation'), ('RecordColumns', 'Property, Properties'), ('GroupHost', 'Property, of a binding with auto_create_host and a KeyEquiJoin'), ('GlobalValue', 'Global'), ('InternalState', 'any'), ('Timer', 'any; with or without a host by target')):
    assert re.search(r'\b' + k + r'\(', body)
    print(f'{k}\t{t}')
print('# row, method, how a context of any owner comes to it, declarations of src/computations on the way down that look at the owner of the context')
bad = 0
for i, (ty, m) in sorted(rows.items()):
    if ty == 'PinnedHandle':
        print(f'{i}\t{ty} :: {m}\twraps the handle of every binding\t-'); continue
    new, reg = free(C, f'{ty}::new'), REG[ty] if isinstance(REG[ty], str) else REG[ty][m]
    r = free(C, f'ComputationCallbacks::{reg}')
    k = next(k for k in nw.D if nw.D[k]['ty'] == ty and nw.D[k]['n'] == m and nw.D[k]['impl'])
    seen, st = {k}, [k]
    while st:
        for x in nw.callees(st.pop()):
            if x not in seen and nw.D[x]['pkg'] == 'src/computations':
                seen.add(x); st.append(x)
    looks = sorted(nw.name(x) for x in seen if re.search(r'active_owner|authorize_write|ComputationOwner|with_owner_scope|owner_target', nw.D[x]['text']))
    bad += not new or not r or bool(looks)
    print(f'{i}\t{ty} :: {m}\t{ty}::new public without a capability: {"yes" if new else "NO"}; ComputationCallbacks::{reg} public without one: {"yes" if r else "NO"}\t{" ".join(looks) or "none"} (of {len(seen)})')
assert free(R, 'ComputationRegistry::register_custom_factory') and free(R, 'ComputationRegistry::register_factory')
print(f'# rows where one of the seven kinds cannot be reached so: {bad}')
sys.exit(bool(bad))
