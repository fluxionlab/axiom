#!/usr/bin/env bash
# Removes one rule at a time in a clone and runs the three files of the four tests, native and js; prints each test that fails.
# usage: variants.sh <repository> <commit> <empty directory to use>       (run it under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
git clone -q --shared "$1" "$3" && cd "$3" && git checkout -q "$2" || exit 9
ln -s "$1/node_modules" node_modules
for v in none B5 B6 J5 G8; do
  git checkout -q -- src
  python3 -I - "$v" <<'PY' || exit 8
import sys
C, B, S = 'src/runtime/controller.mbt', 'src/runtime/business_transaction.mbt', 'src/runtime/scheduler.mbt'
call = lambda pad: ''.join(pad + l + '\n' for l in ['collect_secret_values_from_events(', '  self.schema.plan(),', '  self.storage.table_map,', '  events,', '  secret_values,', ')'])
after = lambda pad: ''.join(pad + l + '\n' for l in ['let clean_after_dispatch_context = redact_json_map_secrets(', '  after_dispatch_context, secret_keys, secret_values,', ')'])
edits = {
    'none': [],
    # the event source does not register the values of its events before the context is cleaned
    'B5': [(C, call(' ' * 10) + after(' ' * 10), after(' ' * 10))],
    # a dispatch registers them after the context it keeps is cleaned
    'B6': [(C, call('  ') + after('  '), after('  ') + call('  '))],
    # the refusal for the isolation does not end the transaction
    'J5': [(B, '          self.aborted = true\n          raise lifted\n', '          self.aborted = !(lifted is RuntimeError::InsufficientIsolation(..))\n          raise lifted\n')],
    # the hosts created in the step that failed are not handed on
    'G8': [(S, '    events.append(auto_created_events)\n', '')],
}
for f, old, new in edits[sys.argv[1]]:
    t = open(f, encoding='utf-8').read()
    assert t.count(old) == 1, (sys.argv[1], f, t.count(old))
    open(f, 'w', encoding='utf-8').write(t.replace(old, new))
PY
  for t in native js; do
    for f in src/runtime/after_dispatch_context_secrets_test.mbt src/runtime/computation_step_secrets_test.mbt src/business_transaction_dispatch_isolation_test.mbt; do
      echo "== $v | $t | $(basename $f)"
      moon test --target $t $f 2>&1 | grep -E '^\[fluxionlab|^Total|[Ee]rror' | cut -c1-420
    done
  done
done
