#!/usr/bin/env bash
# Premise and position checks for the M-03 step (4) first calibration batch (cycle 30).
# Run from the repository root on the adjudication commit; reads only the working tree.
# usage: bash docs/write-surface-closure/evidence/cycle-30/premises.sh > docs/write-surface-closure/evidence/cycle-30/premises.txt
set -uo pipefail
P=docs/write-surface-closure/population.md
run() { echo "\$ $*"; bash -c "$*"; echo "[exit $?]"; echo; }

echo "## commit"
run "git rev-parse --short HEAD; git diff --stat 7a7b9b8 HEAD -- src README.mbt.md | tail -1; echo src-diff-vs-7a7b9b8-done"

echo "## (1) the 44 rows of section 3.6: each symbol's .mbti line carries @kernel.Cap"
run "grep -E '^\| SW-0[0-9]{2} ' $P | cut -d'|' -f4 | tr -d ' \`' | while read s; do l=\$(grep -nE \"^pub (async )?fn \$s\\(\" src/storage/pkg.generated.mbti); case \"\$l\" in *@kernel.Cap*) echo \"gated \$s\";; *) echo \"NOT-GATED \$s :: \$l\";; esac; done | sort | uniq -c | awk '{print \$2}' | sort | uniq -c"
run "grep -E '^\| SW-0[0-9]{2} ' $P | wc -l"

echo "## (2) blob-store accessors and rebinding"
run "grep -nE '^pub fn (ERStorage|Controller)::(blob_store|ensure_blob_store)\(' src/storage/pkg.generated.mbti src/runtime/pkg.generated.mbti"
run "grep -c 'set_blob_store' src/pkg.generated.mbti src/*/pkg.generated.mbti | awk -F: '{s+=\$2} END {print \"set_blob_store occurrences in .mbti:\", s}'"
run "grep -nE '^pub (async )?fn ERStorage::(new|read_external_blob|setup|with_blob_store)\(' src/storage/pkg.generated.mbti"
run "grep -nE '^pub (async )?fn ERStorage::' src/storage/pkg.generated.mbti | grep -v '@kernel.Cap' | sed -E 's/\(.*//' | awk -F'::' '{print \$2}' | tr '\n' ' '; echo"
run "grep -nE '^pub (async )?fn ' src/*/pkg.generated.mbti src/pkg.generated.mbti | grep '@storage.ERStorage' | grep -v '@kernel.Cap' | cut -c1-140"

echo "## (3) InMemoryBlobStore"
run "grep -nE 'InMemoryBlobStore' src/storage/pkg.generated.mbti src/pkg.generated.mbti"
run "grep -nE 'InMemoryBlobStore::new\(\)' src/storage/er_storage.mbt src/storage/blob_store.mbt"
run "grep -nE 'ExternalBlobStore' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -v '@kernel.Cap' | cut -c1-160"

echo "## (4) SetupAcceptanceHook"
run "sed -n '916,919p' src/runtime/pkg.generated.mbti"

echo "## (5) ActionWriteContext construction and the handler registry"
run "git grep -nE 'ActionWriteContext = \{' HEAD -- 'src/*.mbt'"
run "sed -n '72,73p;79p;411p' src/runtime/pkg.generated.mbti"
run "git grep -nE 'execute_dispatch_attempt_in_tx(_inner)?\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"
run "sed -n '312,318p' src/runtime/business_transaction.mbt; sed -n '3875,3880p' src/runtime/controller.mbt"

echo "## (6) PostCommitContext construction and dispatch"
run "git grep -nE 'PostCommitContext = \{' HEAD -- 'src/*.mbt'"
run "sed -n '626,627p;636p;423p' src/runtime/pkg.generated.mbti"
run "grep -nE 'dispatch_with_post_commit_depth\(' src/runtime/*.mbt | grep -v _test"

echo "## (7) setup: handle sources the scheduler initializes"
run "sed -n '414p;420p;425p;437,438p' src/runtime/pkg.generated.mbti"
run "sed -n '1357,1360p' src/runtime/protocol.mbt"
run "grep -nE 'resolve_schema_handles\(' src/runtime/controller.mbt"
run "grep -nE '^pub (async )?fn ManagedRuntime::setup' src/pkg.generated.mbti"
