#!/usr/bin/env bash
# The acceptor's probes, on src/ of 62b9c9bf in a copy, native: seven tests of the repository on the source as it is, then each
# variant with the test that must fail.
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <new empty dir>
set -uo pipefail
T=$1/clone; [ -e "$T" ] && { echo "$T exists"; exit 2; }
mkdir -p "$T"; git archive 62b9c9bf | tar -x -C "$T"; cd "$T" || exit 2; git init -q .; git add -A; git -c user.name=p -c user.email=p@localhost commit -qm base
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error|FAILED' | cut -c1-600; }
OWNER=(src/computations/computations_test.mbt 'Same-transaction host+child creation avoids double counting*')
SM=(src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports other columns*')
LATE=(src/async_definition_registered_meanwhile_test.mbt 'a definition registered while the engine waits*')
BOX=(src/async_computations/external_process_test.mbt 'Multi-process host isolation, standalone*')
echo "# as it is"
run "${OWNER[@]}"; run "${SM[@]}"; run "${LATE[@]}"; run "${BOX[@]}"
run src/computation_context_kept_test.mbt 'kept computation context: closed after every callback that is given one'
run src/given_values_changed_later_test.mbt 'a sequence changed after it was compared with the declared one*'
run src/computations/sequence_reserve_transaction_test.mbt 'sequence reservation: what is retried*'
variant() { # name, file, python replacement old, new; then the test
  echo "# $1"; python3 - "$2" "$3" "$4" <<'P'
import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1,(p,s.count(a)); open(p,'w').write(s.replace(a,b))
P
  shift 4; run "$@"; git checkout -q -- src; }
variant 'V1 the lent context has no owner' src/runtime/protocol.mbt 'callback({ ..self, loan: Some(loan), })' 'callback({ ..self, loan: Some(loan), active_owner: None, })' "${OWNER[@]}"
variant 'V2 no exception for a state machine' src/runtime/protocol.mbt '    state_machine_target(reported, declared, state_machine_owned)' '    { ignore(state_machine_target(reported, declared, state_machine_owned)); None }' "${SM[@]}"
variant 'V3 the setup of the task tables also takes a definition that came meanwhile' src/async_computations/engine.mbt '  for entry in self.entries {
    setup_async_task_table(' '  for i = 0; i < self.entries.length(); i = i + 1 {
    let entry = self.entries[i]
    setup_async_task_table(' "${LATE[@]}"
variant 'V4 the external process engine makes _Outbox_ only where the schema has an OutboxSpec' src/async_computations/external_process.mbt '  setup_outbox_table(storage.schema_dialect, driver)' '  if storage.schema.outboxes.length() > 0 { setup_outbox_table(storage.schema_dialect, driver) }' "${BOX[@]}"
