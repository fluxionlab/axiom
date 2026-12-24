# candidate reverse notation (file-scoped): in the three root test files that used the facade re-export,
# @driver.with_transaction( -> @axiom.with_transaction(   (run after 05-reverse.py has dropped the capability argument)
import sys
FILES = {'src/facade_test.mbt', 'src/mesh_reference_archetype_test.mbt', 'src/v2_routing_realtime_hierarchy_e2e_test.mbt'}
for p in sys.argv[1:]:
    if p not in FILES: continue
    s = open(p).read(); t = s.replace('@driver.with_transaction(', '@axiom.with_transaction(')
    if t != s: open(p, 'w').write(t)
