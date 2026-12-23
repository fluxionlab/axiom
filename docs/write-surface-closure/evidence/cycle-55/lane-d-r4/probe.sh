#!/usr/bin/env bash
# Probes of this step, native, in copies of the commits. The tests named are tests of the repository; a test that needs PostgreSQL connects to the
# isolated container only. usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
P=$PWD/docs/write-surface-closure/evidence/cycle-55/lane-d-r4/probe_writer_hooks_test.mbt.txt
copy() { T=$1; rm -rf "$T"; mkdir -p "$T"; git archive "$2" | tar -x -C "$T"; cp "$P" "$T/src/probe_writer_hooks_test.mbt"; }
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^PROBE|^Total tests|failed|rror' ; }
R=$PWD
for c in d9076f6 87702f60; do
  cd "$R" || exit 2; copy "$1/clone-$c" $c; cd "$1/clone-$c" || exit 2
  echo "# $c"; run src/probe_writer_hooks_test.mbt 'probe: the second hook'
done
# what the changed sentences and the unchanged ones about the rule rest on, on 87702f60
run src/hook_events_changed_test.mbt 'what a hook does to the events it was given is not seen by the next hook'
run src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports*'
run src/write_takes_effect_whole_test.mbt 'a timer: the context*'
run src/computation_timer_test.mbt 'the timer engine takes a request only from the computation it is for'
run src/computation_state_scope_test.mbt 'a computation sets and cancels no timer of another, and none on a host of another'
run src/computation_state_scope_test.mbt 'a computation reaches no state of another computation'
run src/runtime/state_authorization_wbtest.mbt 'state authorization: every method*'
run src/computation_write_authorization_test.mbt 'computation write authorization:*'
