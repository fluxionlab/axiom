#!/usr/bin/env bash
# usage: bash census.sh [rev]   (from the repository root; default HEAD)
# Same-class census for card 1, started from "who executes a statement on a task table":
# (1) every SQL statement call (`.execute(` / `.query(`) in the asynchronous engine's files, with its enclosing
#     function; (2) every caller of those functions; (3) every place an engine entry is read from the engine's
#     arrays, and where the admission rule is called; (5) the migration engine's statements on task table names and
#     where their names come from (schema bindings, the previous manifest), with the check that covers them.
#     The rows of the ledger's census table are derived from this.
set -uo pipefail
REV=${1:-HEAD}
FILES="src/async_computations/engine.mbt src/async_computations/ddl.mbt"
show() { git show "$REV:$1"; }
enclosing() { # file line -> enclosing top-level function header
  show "$1" | head -n "$2" | grep -nE '^(pub )?(async )?fn |^(pub )?impl .* with fn ' | tail -1
}
echo "# census on $(git rev-parse --short "$REV")"
echo "## (1) statement calls and their enclosing function"
for f in $FILES; do
  show "$f" | grep -nE '\.(execute|query)\(' | cut -d: -f1 | while read -r l; do
    echo "$f:$l <- $(enclosing "$f" "$l")"
  done
done
echo
echo "## (2) callers of the statement functions (outside their own definitions)"
for fn in setup_async_task_table invalidate_unapplied_in_tx insert_pending_task_in_tx detach_host_tasks_on_delete_in_tx \
  mark_task_status_in_tx cleanup_single_task_table_in_tx; do
  for f in $FILES; do
    show "$f" | grep -nE "\b$fn\(" | grep -vE '^[0-9]+:(async )?fn ' | cut -d: -f1 | while read -r l; do
      echo "$fn called at $f:$l in $(enclosing "$f" "$l")"
    done
  done
done
echo
echo "## (3) reads of engine entries, and admission calls"
show src/async_computations/engine.mbt | grep -nE 'self\.entries|require_entry\(|admitted_entry\(|admit_all\(|admit_for_hook\(|admit\(|admission_refusal\(|\.serve\(|bound_tables\(|controller_tables\(|hook\.tables|register_async_hook\(' |
  while IFS= read -r line; do
    l=${line%%:*}
    echo "engine.mbt:$line   [in $(enclosing src/async_computations/engine.mbt "$l" | cut -d: -f2-)]"
  done
echo
echo "## (4) other non-test files of the package naming a task table"
git grep -n "task_table_name" "$REV" -- 'src/async_computations/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' |
  grep -vE ':src/async_computations/(engine|ddl)\.mbt:' | sed "s/^$REV://"
echo
echo "## (5) migration: statements on task table names, their name sources, and the check"
MF="src/migration/ddl_executor.mbt src/migration/recompute_executor.mbt src/migration/keyset_batch.mbt src/migration/migrate.mbt src/migration/diff.mbt src/migration/diff_validation.mbt src/migration/setup_acceptance.mbt src/migration/destructive_audit.mbt"
for fn in invalidate_async_task_table_by_name_in_tx invalidate_retired_async_task_tables_in_tx setup_async_task_table \
  extract_manifest_async_task_table collect_schema_async_task_targets require_distinct_async_task_tables plan_migration_schema \
  run_migration_recomputations_in_tx run_batched_short_tx_phase2; do
  for f in $MF; do
    show "$f" | grep -nE "\b$fn\(" | grep -vE '^[0-9]+:(pub )?(async )?fn ' | cut -d: -f1 | while read -r l; do
      echo "$fn called at $f:$l in $(enclosing "$f" "$l")"
    done
  done
done
