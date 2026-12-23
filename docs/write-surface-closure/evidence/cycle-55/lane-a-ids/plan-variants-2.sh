#!/usr/bin/env bash
# In a clone of the commit under test: the cells the acceptance asked for (its
# variants P3, P4, A4 and A6), each against the tests kept in the package.
set -uo pipefail
run() {
  for t in native js wasm-gc; do
    echo "-- $t"
    moon test --target $t src/core/plan_node_identity_test.mbt src/core/computation_id_owner_test.mbt 2>&1 |
      grep -oE '\("[^"]*"\) failed|Total tests.*|^Error: .*'
  done
}
variant() { # name, old, new, in src/core/compile.mbt
  echo "== $1"
  A=$2 B=$3 python3 - <<'P'
import os
p='src/core/compile.mbt'; s=open(p).read(); a=os.environ['A']
assert s.count(a)==1, s.count(a)
open(p,'w').write(s.replace(a,os.environ['B']))
P
  run
  git checkout -q -- src
}
echo "== none"; run
variant 'P3 a producer is the consumer when the texts are the same' \
  'let is_same_node = producer.key == consumer.key' \
  'let is_same_node = producer.key.shown() == consumer.key.shown()'
variant 'P4 the order shows entity views only by name' \
  'EntityView(name) => "entity:" + name' 'EntityView(name) => name'
variant 'P4 the order shows relation views only by name' \
  'RelationView(name) => "relation:" + name' 'RelationView(name) => name'
variant 'A4 only next to each other in the list' \
  '    computation_ids[id] = b
' '    computation_ids.clear()
    computation_ids[id] = b
'
variant 'A6 columns of a relation are left out' \
  '    let id = b.computation_id()
' '    let id = match b.target {
      Property(record~, ..) if schema.find_relation(record) is Some(_) => b.id
      _ => b.computation_id()
    }
'
