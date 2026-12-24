# in a clone at fdca4de9 (src/ of 21e7066f), native; the tests make and drop their own axiom_test_ databases on 127.0.0.1:55439
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|FAILED|failed:|error|!=' | cut -c1-300 | head -8; }
T='a migration tells the hooks of the timers its computations set*'
echo '# as delivered'; run src/timers_set_in_migration_test.mbt "$T"
run src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports other columns*'
echo '# V1: a simulation is given the hooks too (SC-009, the sentence on simulation)'
perl -0pi -e 's/if audit is Some\(\{ mode: Simulate, \.\. \}\) \{/if audit is Some({ mode: Simulate, .. }) \&\& false {/' src/migration/recompute_executor.mbt; git diff --stat -- src | cat
run src/timers_set_in_migration_test.mbt "$T"; git checkout -q -- src
echo '# V2: rebuild_context gives no hooks (SC-007 to SC-009, the sentence on timers)'
perl -0pi -e 's/hooks=self\.hooks,\n    active_owner=Some\(owner\)/hooks=[],\n    active_owner=Some(owner)/' src/runtime/controller.mbt; git diff --stat -- src | cat
run src/timers_set_in_migration_test.mbt "$T"; git checkout -q -- src
