#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor/env.sh
cd $R/var; cp $R/probes/zz_*.mbt src/
python3 - <<'P'
p='src/migration/ddl_executor.mbt'; s=open(p).read()
a='''  schema.computation_bindings
  .iter()
  .any(binding => binding.spec is (RealTime(_) | Custom(_)))'''
assert s.count(a)==1; open(p,'w').write(s.replace(a,'  !schema.computation_bindings.is_empty()'))
P
for g in native js; do t any-binding.txt var $g src/zz_acc_table_test.mbt; t any-binding.txt var $g src/timers_set_in_migration_test.mbt; done
git checkout -q -- src; rm -f src/zz_acc_*
