#!/usr/bin/env bash
# Runs probe.mbt.txt and tests of the repository on src/ of 3292a25a in a copy, native, for the sentences this step changed: the probe on SQLite; of the
# tests, several also open the isolated PostgreSQL.
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive 3292a25a | tar -x -C "$T"; cp "$here/probe.mbt.txt" "$T/src/runtime/t1_probe_test.mbt"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error' ; }
echo '## probe.mbt.txt'; moon test --target native src/runtime/t1_probe_test.mbt 2>&1 | grep -vE '^(Finished|Warning)' | grep -E '^(read-only|no event|control|dispatches|event rows|batch|events of|boxes|Total)|failed|error'
run src/runtime/computation_target_key_test.mbt 'computation target key: a handle offered as declared*'
run src/async_task_table_late_registration_test.mbt '*'
run src/runtime/v2_hierarchy_retention_audit_test.mbt 'Controller::maintain_entity_retention SQL ROW_NUMBER*'
run src/runtime/v21_post_commit_auto_erase_internal_test.mbt 'Same-transaction tail-phase auto erase_subject*'
