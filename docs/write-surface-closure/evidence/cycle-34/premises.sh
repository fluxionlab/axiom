#!/usr/bin/env bash
# Facts cited by the M-03 step (4) batch B adjudication (cycle 34). One-off, not a gate.
# Run from the repository root on the adjudication commit; reads the working tree, except section (0),
# which runs two derive scripts on a scratch tree whose src/ is 0a81e35 (the tree their tables describe).
# usage: bash docs/write-surface-closure/evidence/cycle-34/premises.sh > docs/write-surface-closure/evidence/cycle-34/premises.txt
set -uo pipefail
run() { echo "\$ $*"; bash -c "$*"; echo "[exit $?]"; echo; }
NT="':!*_test.mbt' ':!*_wbtest.mbt'"
MBTI="src/pkg.generated.mbti src/*/pkg.generated.mbti"
D=docs/write-surface-closure/evidence/cycle-6/derive

echo "## commit"
run "git rev-parse --short HEAD; git diff --stat 49bba66 HEAD -- src README.mbt.md | tail -1; echo src-diff-vs-49bba66-done"

echo "## (0) handle base set on 0a81e35 (population.md 1 (x)): are the PostCommitContext field types in it?"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git archive 0a81e35 src | tar -x -C "$tmp"; mkdir -p "$tmp/$D"; cp -R $D/. "$tmp/$D/"
( cd "$tmp" && git init -q . && git add -A && git -c user.name=p -c user.email=p@localhost commit -qm p )
run "cd $tmp && python3 -B $D/handle_types.py --derived | wc -l"
run "cd $tmp && python3 -B $D/handle_types.py --derived | grep -nxE 'PostCommitContext|InteractionContext|RecordMutationEvent|Json|String|Map' || echo none-of-these"

echo "## (1) driver group (population.md 1 (viii)-2): what the driver package can see"
run "sed -n '/^import {/,/^}/p' src/driver/pkg.generated.mbti"
run "sed -n '1,7p' src/driver/moon.pkg"
run "grep -vE '^(//|\$)' src/internal/kernel/pkg.generated.mbti"
run "cat src/internal/kernel/moon.pkg"
run "git grep -n -E '@kernel' HEAD -- 'src/driver/*.mbt' $NT"
echo "## (1b) the eight driver hand-out lines (symbols of HX-042-HX-049) on this tree"
run "grep -nE '^pub async fn\[T\] with_(isolated_pg_db|transaction)\(|^pub (async )?fn (PostgresDriver::open|SqliteDriver::open|SqliteDriver::open_memory)\(|^  async fn (begin_transaction|commit|rollback|execute|query)\(' src/driver/pkg.generated.mbti"
run "grep -nE 'with_isolated_pg_db|with_transaction' src/pkg.generated.mbti"
run "sed -n '461,515p' src/driver/pg_common.mbt | grep -nE 'test_pg_base_url|axiom_test_|CREATE DATABASE|PostgresDriver::open|f\(db\)|drop_isolated_pg_db' "
run "grep -nE '^pub (async )?fn (PostgresDriver::open|SqliteDriver::open|SqliteDriver::open_memory)\(' src/driver/pg_native.mbt src/driver/pg_js.mbt src/driver/sqlite_native.mbt src/driver/sqlite_js.mbt"
run "grep -nE '^pub\(open\) trait DatabaseDriver|async fn (begin_transaction|commit|rollback)\(' src/driver/traits.mbt"

echo "## (2) direct hand-out of storage / transaction / driver handles outside src/driver (population.md 1 (viii)-4), on this tree"
run "grep -nE '(-> |: )(&)?(@storage\.)?ERStorage\b|(-> |: )&(@driver\.)?(TransactionConn|DatabaseDriver)\b|FaultInjectingDriver::(inner|wrap)\(' src/pkg.generated.mbti \$(ls src/*/pkg.generated.mbti | grep -v '^src/driver/') | grep -vE '^[^:]+:[0-9]+:  async fn ' "
run "awk '/^pub struct Controller \{/,/^}/' src/runtime/pkg.generated.mbti"
run "sed -n '7,17p' src/storage/er_storage.mbt"

echo "## (3) HX-002: AsyncCleanupHookContext and where its tx comes from"
run "sed -n '53,61p' src/async_computations/pkg.generated.mbti"
run "sed -n '1120,1132p' src/async_computations/engine.mbt"
run "sed -n '1262,1277p' src/async_computations/engine.mbt"
run "grep -nE 'cleanup_async_tasks' src/async_computations/pkg.generated.mbti"

echo "## (4) HX-050, HX-051: FaultInjectingDriver"
run "sed -n '380,383p;394,396p;405p;473,477p' src/migration/fault_injector.mbt"
run "git grep -n -E 'FaultInjectingDriver::wrap\(' HEAD -- 'src/*.mbt' $NT"
run "grep -nE 'FaultInjectingDriver' src/facade.mbt src/pkg.generated.mbti"
run "grep -nE '^pub impl @driver.DatabaseDriver for FaultInjectingDriver' src/migration/fault_injector.mbt | sed -n '1p;\$p'"

echo "## (5) HX-124: set_read_replica_driver and every use of the field"
run "grep -nE 'Controller::(set_read_replica_driver|read_replica_driver|new)\(' src/runtime/pkg.generated.mbti"
run "git grep -n -E 'read_replica_driver' HEAD -- 'src/*.mbt' $NT"
run "sed -n '1146,1151p' src/runtime/controller.mbt; sed -n '3888,3912p' src/runtime/controller.mbt"
run "sed -n '5,8p' src/runtime/read_query.mbt; grep -oE 'storage\.[a-z_]+\(' src/runtime/read_query.mbt | sort | uniq -c"
run "grep -nE '\.execute\(|\.query\(|_in_tx\(tx|put\(|delete\(' src/runtime/read_query.mbt || echo no-raw-sql-or-sink-call-in-read_query"
run "git grep -n -E 'reader : ReadExecutor' HEAD -- 'src/*.mbt' $NT"
run "for f in all-edges2 s5-edges storage-edges rebind-edges; do echo \"\$f \$(grep -c -E 'execute_readonly_get_dispatch|execute_get_query|ReadExecutor' $D/\$f.tsv)\"; done"

echo "## (6) SN-007: ERStorage::setup on this tree"
run "grep -nE 'ERStorage::(setup|new|with_blob_store)\(' src/storage/pkg.generated.mbti"
run "awk 'NR>=527 && NR<=618 && /driver\.(execute|query)\(|setup_real_dictionary_table|setup_dispatch_idempotency_table|CREATE SEQUENCE|scan_max_auto_id|sync_next_id_with_query|for .* in |Dialect::/ {print NR\": \"\$0}' src/storage/er_storage.mbt"
run "git grep -n -E 'DROP|ALTER' HEAD -- 'src/storage/*.mbt' $NT | grep -vE '^HEAD:[^:]+:[0-9]+:[[:space:]]*//'"
run "sed -n '46p' src/storage/er_storage.mbt"
run "grep -nE '@storage\.ERStorage' $MBTI | grep -vE ':pub (async )?fn ERStorage::'"

echo "## (7) HX-057 condition (1): every .mbti line naming PostCommitContext outside its own methods, impls and declaration"
run "grep -nE '(^|[^A-Za-z0-9_])PostCommitContext([^A-Za-z0-9_]|\$)' $MBTI | grep -vE ':(pub (async )?fn PostCommitContext::|pub (\([a-z]+\) )?struct PostCommitContext |pub impl .* for PostCommitContext\$)'"

echo "## (8) HX-057 condition (2): public methods and fields of PostCommitContext"
run "awk '/^pub struct PostCommitContext \{/,/^pub impl RecordReader for PostCommitContext/' src/runtime/pkg.generated.mbti"
run "grep -hoE '^pub (async )?fn PostCommitContext::[A-Za-z0-9_]+' $MBTI | sed -E 's/^pub (async )?fn //' | sort -u | while read m; do r=\$(grep -hE \"^\\| [A-Z]{2}-[0-9]+ \\| [^|]+ \\| \\\`\$m\\\` \\|\" docs/write-surface-closure/population.md docs/write-surface-closure/population-additions.md | awk -F'|' '{print \$2}' | tr -d ' ' | paste -sd, -); echo \"\$m -> \${r:-NO ROW}\"; done"
run "awk '/^pub\\(open\\) trait RecordReader \\{/,/^}/' src/runtime/pkg.generated.mbti"
run "for f in all-edges2 s5-edges storage-edges rebind-edges writeset-edges; do echo \"\$f: \$(grep -cE 'PostCommitContext' $D/\$f.tsv) lines; callers: \$(grep -E 'PostCommitContext' $D/\$f.tsv | cut -f4 | sort -u | paste -sd';' -)\"; done"
run "grep -nE 'self\.(driver|storage|controller)\b' src/runtime/post_commit.mbt | awk -F: '\$1>=233 && \$1<=600'"
run "awk 'NR>=233 && NR<=600 && /\.execute\(|\.query\(|_in_tx\(|put\(|\.delete\(/ {print NR\": \"\$0}' src/runtime/post_commit.mbt || true; echo raw-or-write-calls-listed"
echo "## (8b) the data fields: what the kernel does with the same objects after the callbacks"
run "sed -n '683,698p' src/runtime/post_commit.mbt"
run "sed -n '837,876p' src/runtime/post_commit.mbt"
run "git grep -n -E 'with fn after_commit\(' HEAD -- 'src/*.mbt' $NT; for f in src/async_computations/external_process.mbt:1550 src/async_computations/outbox.mbt:2359 src/async_computations/scheduled_trigger.mbt:1403; do p=\${f%:*}; n=\${f#*:}; sed -n \"\${n},\$((n+6))p\" \$p; done"
run "awk 'NR>=4027 && NR<=4112 && /redacted_ctx|redacted_events|redacted_after_ctx|run_post_commit_phase|mutations:|after_dispatch_context:/ {print NR\": \"\$0}' src/runtime/controller.mbt"
run "awk 'NR>=4560 && NR<=4640 && /redacted_ctx|redacted_events|redacted_after_ctx|run_post_commit_phase|mutations:|after_dispatch_context:/ {print NR\": \"\$0}' src/runtime/controller.mbt"
run "sed -n '1856,1884p' src/runtime/business_transaction.mbt | grep -nE 'run_post_commit_phase|mutations|after_dispatch_context|ctx'"
run "git grep -n -E '\.mutations([^A-Za-z_]|\$)|\.after_dispatch_context([^A-Za-z_]|\$)|extract_deferred_trigger_due_at_ms\(' HEAD -- 'src/*.mbt' $NT | grep -vE '^HEAD:[^:]+:[0-9]+:[[:space:]]*///'"
run "sed -n '3502,3520p;3534,3545p' src/async_computations/scheduled_trigger.mbt"
run "awk 'NR>=3300 && NR<=3350 && /SELECT|query\(|execute\(|UPDATE|INSERT|DELETE/ {print NR\": \"\$0}' src/async_computations/scheduled_trigger.mbt"
run "awk 'NR>=3124 && NR<=3260 && /host_control_rearmed|tx\.execute|tx\.query|run_in_retryable_framework_transaction|UPDATE/ {print NR\": \"\$0}' src/async_computations/scheduled_trigger.mbt"

run "git grep -n -E '\\.(latest_record|final_records)\\(' HEAD -- 'src/*.mbt' $NT || echo no-kernel-caller"
run "sed -n '1918,1940p' src/runtime/business_transaction.mbt | grep -nE 'dispatch_results|mutations|after_dispatch_context'"

echo "## (9) HX-057 condition (3): the rows of the write methods, the construction point and the private fields"
run "grep -E '^\| (TR-142|TR-143|TR-144) \|' docs/write-surface-closure/population.md | awk -F'|' '{print \$2\"|\"\$4\"|\"\$7}' | sed -E 's/  +/ /g'"
run "grep -oE '^\| (TR-142|TR-143|TR-144) \|.*' docs/write-surface-closure/population.md | grep -oE '^\| TR-14[234] |唯一的构造点[^，；。]*|接收者同 TR-143' | paste - - "
run "git grep -nE ': PostCommitContext = \{' HEAD -- 'src/*.mbt' $NT"
run "sed -n '233,244p' src/runtime/post_commit.mbt"
run "grep -nE 'Controller::register_post_commit' src/runtime/pkg.generated.mbti; awk '/^pub fn Controller::register_post_commit/,/^}/' src/runtime/post_commit.mbt"
