#!/usr/bin/env bash
# In a clone of the commit under test: the views of one kind get the key of a
# binding again, where the node is made and where it is looked up.
set -uo pipefail
for v in 'EntityView(e.name)|"entity:" + e.name' 'RelationView(r.name)|"relation:" + r.name'; do
  echo "== ${v%%|*} is Binding(${v#*|})"
  A=${v%%|*} B=${v#*|} python3 - <<'P'
import os
a,b=os.environ['A'],'Binding('+os.environ['B']+')'
for p in ['src/core/compile.mbt','src/core/compiler_passes.mbt']:
    s=open(p).read(); assert a in s; open(p,'w').write(s.replace(a,b))
P
  for t in native js; do moon test --target $t src/core/plan_node_identity_test.mbt 2>&1 | grep -oE '\("[^"]*"\) failed|Total tests.*|^Error: .*|^  \+?"?\(?"?-?ReadCommitted.*' ; done
  git checkout -q -- src
done
