# Reverse substitution for contract 3 class B, M-03 steps 1 and 2 (design contract 3 class B, rules 1-3, in this order).
#   1. `.<ACCESSOR>(@kernel.Cap::mint())` -> `.storage`   (newlines and a trailing comma inside the parentheses allowed)
#   2. drop every `@kernel.Cap::mint()` argument together with the comma and whitespace that follow it
#   3. only in the three root test files that used the facade re-export at the baseline:
#      `@driver.with_transaction(` -> `@axiom.with_transaction(`
# Nothing else is rewritten. Paths are taken relative to the current directory.
# Usage: python3 -I 05-reverse.py FILE...
import re, sys

ACCESSOR = 'storage'
FACADE_FILES = {
    'src/facade_test.mbt',
    'src/mesh_reference_archetype_test.mbt',
    'src/v2_routing_realtime_hierarchy_e2e_test.mbt',
}

for p in sys.argv[1:]:
    s = open(p).read()
    t = re.sub(r'\.' + re.escape(ACCESSOR) + r'\(\s*@kernel\.Cap::mint\(\),?\s*\)', '.storage', s)
    t = re.sub(r'@kernel\.Cap::mint\(\),\s*', '', t)
    t = re.sub(r'@kernel\.Cap::mint\(\)', '', t)
    if p in FACADE_FILES:
        t = t.replace('@driver.with_transaction(', '@axiom.with_transaction(')
    if t != s:
        open(p, 'w').write(t)
