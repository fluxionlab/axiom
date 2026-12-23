#!/usr/bin/env bash
# Probe zm1: every statement calls of MigrationEngine::migrate send through execute, over ten existing test files of src/migration,
# one test at a time (native, SQLite). Run in a clone at b6663a91 only: it changes src/ there. usage (in the clone): probe.sh > raw.txt
# then: probe_summary.py raw.txt
set -euo pipefail
python3 - <<'E'
p='src/driver/sqlite_native.mbt'; s=open(p).read()
def add(s,a,b):
    assert s.count(a)==1; return s.replace(a,b)
a='impl TransactionConn for SqliteTxConn with fn execute(self, sql, params) {\n  self.ensure_active()\n'
s=add(s,a,a+'  if probe_on.val { println("ZM|tx|" + sql.replace_all(old="\\n", new=" ")) }\n')
a='pub impl DatabaseDriver for SqliteDriver with fn execute(self, sql, params) {\n'
s=add(s,a,a+'  if probe_on.val { println("ZM|driver|" + sql.replace_all(old="\\n", new=" ")) }\n')
s+='\n///|\npub let probe_on : Ref[Bool] = Ref::new(false)\n'
open(p,'w').write(s)
p='src/migration/migrate.mbt'; s=open(p).read()
a='  let driver = controller.driver(@kernel.Cap::mint())\n  let lock_guard = acquire_migration_lock('
s=add(s,a,'  @driver.probe_on.val = true\n  defer { @driver.probe_on.val = false }\n  println("ZM|begin|")\n'+a)
open(p,'w').write(s)
E
for f in execution_contract computation_replaced state_machine_and_audit_contract v2_column_promotion_and_takeover v2_set_backfill_and_keyset_resume async_task_table_retired_name_migration hard_delete_output v2_rsm_hierarchy_and_lock_regression v2_bool_agg_backfill given_values_changed_later; do
  k=$(grep -cE '^(async )?test' src/migration/${f}_wbtest.mbt)
  for ((i=0;i<k;i++)); do echo "ZM|file|$f"; moon test --target native src/migration/${f}_wbtest.mbt -i $i 2>&1; done; done
