# One-off: for each declaration that encloses a storage write sink on behalf of a computation
# (protocol.mbt ComputationContext write methods, scheduler output application), list the checks it calls.
import re, sys
def decls(path):
    L = open(path, encoding='utf-8').read().split('\n')
    starts = [i for i, l in enumerate(L) if re.match(r'^(pub )?(async )?fn ', l)]
    for j, s in enumerate(starts):
        e = starts[j + 1] if j + 1 < len(starts) else len(L)
        yield s + 1, L[s], '\n'.join(L[s:e])
targets = {'src/runtime/protocol.mbt': range(540, 960), 'src/runtime/scheduler.mbt': [1334, 1395, 1507]}
checks = ['require_internal_state_key', 'require_entity_owner', 'require_relation_owner', 'require_global_owner',
          'require_property_owner', 'require_patch_properties_owned', 'allow_external_process_fence',
          'unowned property', 'active_owner']
for p, rng in targets.items():
    for ln, head, body in decls(p):
        if ln in rng:
            g = [x for x in checks if x in body]
            print(f"{p}:{ln}\t{re.sub(r'\(.*', '', head)}\t{','.join(g) if g else 'NONE'}")
