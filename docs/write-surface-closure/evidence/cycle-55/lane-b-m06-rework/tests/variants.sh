#!/usr/bin/env bash
# Takes one rule away at a time in a clone and runs the tests that guard it; prints each test that fails.
# usage: variants.sh <repository> <commit> <empty directory to use> [variant...]     (under the lock of the variants)
# S, D, E: the three fixes in src/runtime. Q: the reservation of sequence numbers. R: the engines nobody told.
# `methods` runs one variant for every method of ActionWriteContext that the loan covers, on native only.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3; shift 3
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
py="$dir/.git/variant.py"
cat > "$py" <<'PY'
import re, sys
C, B, L = 'src/runtime/controller.mbt', 'src/runtime/business_transaction.mbt', 'src/runtime/loan.mbt'
Q, A = 'src/computations/scoped_sequence.mbt', 'src/async_computations/'
WT = 'return @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {\n'
WE = '        count,\n      )\n    }) catch {\n'
undo = '''        errdefer {
          undone = self.undo_savepoint(sp_name)
'''
edits = {
    'none': [],
    # the scope is closed after the commit
    'S1': [(B, '      defer {\n        bt.active = false\n      }\n', ''), (B, '    Some(bt) => {\n      let drained', '    Some(bt) => {\n      bt.active = false\n      let drained')],
    # what the body left running does not keep the transaction from committing
    'S2': [(B, '    if bt.is_running() {\n      raise', '    if false {\n      raise')],
    # the scope can be used while a dispatch runs
    'S3': [(B, '  if self.dispatching {\n', '  if false {\n')],
    # a dispatch refused because another one runs does not end the transaction under Abort
    'S4': [(B, '    errdefer (if self.active &&\n', '    errdefer (if false && self.active &&\n')],
    # nor does one refused for its options
    'S5': [(B, '  errdefer (if self.on_dispatch_error ==\n', '  errdefer (if max_retries.unwrap_or(0) >= 0 && self.on_dispatch_error ==\n')],
    # the rollback to the savepoint is not shielded from the cancellation: does not compile
    'D1': [(B, '  let undone = @async.protect_from_cancel(async fn() -> Bool noraise {\n', '  let undone = (async fn() -> Bool noraise {\n'), (B, '      _ => false\n    }\n  })\n  if !undone', '      _ => false\n    }\n  })()\n  if !undone')],
    # the rollback of a dispatch stands in the catch, which a cancellation passes
    'D2': [(B, undo, '        errdefer {\n'), (B, '''          let lifted = lift_runtime_error(interaction_name, err)
          if undone''', '''          undone = self.undo_savepoint(sp_name)
          let lifted = lift_runtime_error(interaction_name, err)
          if undone''')],
    # that of a read-only dispatch
    'D3': [(B, '          errdefer self.undo_savepoint(sp_name) |> ignore\n', ''), (B, '          err => raise lift_runtime_error(interaction_name, err)\n', '          err => { self.undo_savepoint(sp_name) |> ignore; raise lift_runtime_error(interaction_name, err) }\n')],
    # that of with_savepoint
    'D4': [(B, '      let _ = self.undo_savepoint(sp_name)\n      truncate', '      truncate'), (B, '''    err =>
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(self.name, err),''', '''    err => {
      self.undo_savepoint(sp_name) |> ignore catch { _ => () }
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(self.name, err),'''), (B, '''        self.known_secret_values,
      )
  }
}
''', '''        self.known_secret_values,
      )
    }
  }
}
''')],
    # a rollback the database refused is passed over
    'D5': [(B, '  if !undone {\n    self.aborted = true\n', '  if false {\n    self.aborted = true\n')],
    # a cancelled dispatch does not end the transaction under Abort
    'D6': [(B, '  errdefer (if self.on_dispatch_error ==\n', '  errdefer (if !@async.is_being_cancelled() && self.on_dispatch_error ==\n')],
    # what the rolled-back savepoint had deferred is announced
    'D7': [(B, '      truncate_array(self.deferred, saved_deferred_len)\n', '')],
    # the loan does not end
    'E1': [(L, '  self.open = false\n', '  self.open = self.open\n')],
    # it ends when the action returns or fails, not when it is cancelled
    'E2': [(C, '            loan.close()\n', '            if !@async.is_being_cancelled() { loan.close() }\n')],
    # an operation still running does not make the dispatch fail
    'E3': [(C, '        loan.require_nothing_running()\n', '')],
    # nor a business transaction, when the action failed or was cancelled
    'E4': [(B, '          if left_running.val {\n', '          if false {\n')],
    # the rollback of a reservation stands in the catch
    'Q1': [(Q, WT, 'let work = async fn(tx : &@driver.TransactionConn) -> ReservedSequenceRange raise Error {\n'),
           (Q, WE, '''        count,
      )
    }
    return (async fn() -> ReservedSequenceRange raise Error {
      let tx = driver.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      try { let v = work(tx)
        driver.commit(tx)
        v } catch { e => { driver.rollback(tx) catch { _ => () }
        raise e } }
    })() catch {
''')],
    # a conflict is not tried again
    'Q2': [(Q, '        if attempt < max_attempts &&\n', '        if false && attempt < max_attempts &&\n')],
    # one attempt less
    'Q3': [(Q, '  let max_attempts : Int32 = 6\n', '  let max_attempts : Int32 = 5\n')],
    # any error is tried again
    'Q4': [(Q, '          retryable_sequence_error_detail(rt_err) is Some(_) {\n', '          (retryable_sequence_error_detail(rt_err) is Some(_) || true) {\n')],
    # an engine nobody told is let through
    'R1': [(A + 'engine_schema.mbt', '  match self.refusal(self.registered) {', '  match (if self.registered is Unchecked { None } else { self.refusal(self.registered) }) {')],
}
for n, f, e in (('R2', 'outbox', 'OutboxEngine'), ('R3', 'scheduled_trigger', 'ScheduledTriggerEngine'), ('R4', 'external_process', 'ExternalProcessEngine')):
    # on_setup answers for registering
    head = 'pub impl @runtime.RuntimeHook for ' + e + ' with fn on_setup(\n  self,\n  storage,\n  driver,\n) {\n'
    edits[n] = [(A + f + '.mbt', head + '  let _ = self.schema.declared_for(storage.schema)\n', head + '  self.schema.registered_at(storage.schema)\n  let _ = self.schema.declared()\n')]
v = sys.argv[1]
if v.startswith('M:'):
    t = open(C, encoding='utf-8').read()
    n, k = re.subn(r'(pub (?:async )?fn ActionWriteContext::' + v[2:] + r'\((?:.|\n)*?\{\n)  self\.loan\.enter\(\)\n  defer self\.loan\.leave\(\)\n', r'\1', t, count=1)
    assert k == 1, v
    open(C, 'w', encoding='utf-8').write(n)
elif v == 'list':
    t = open(C, encoding='utf-8').read()
    a, b = t.index('pub struct ActionWriteContext'), t.index('pub struct Controller {')
    print('\n'.join(m.group(1) for m in re.finditer(r'fn ActionWriteContext::(\w+)\((?:(?!\n}\n)(?:.|\n))*?self\.loan\.enter\(\)', t[a:b])))
else:
    for f, old, new in edits[v]:
        t = open(f, encoding='utf-8').read()
        assert t.count(old) == 1, (v, f, t.count(old), old)
        open(f, 'w', encoding='utf-8').write(t.replace(old, new))
PY
files="src/runtime/business_transaction_scope_kept_test.mbt src/runtime/business_transaction_cancelled_test.mbt src/action_context_kept_test.mbt"
run() { # variant, targets, files
  git checkout -q -- src; python3 -I "$py" "$1" || exit 8
  for t in $2; do for f in $3; do
    echo "== $1 | $t | $(basename "$f")"
    moon test --target "$t" "$f" 2>&1 | grep -E '^\[fluxionlab|^Total|[Ee]rror' | cut -c1-430
  done; done
}
for v in ${*:-none S1 S2 S3 S4 S5 D1 D2 D3 D4 D5 D6 D7 E1 E2 E3 E4}; do
  if [ "$v" = methods ]; then for m in $(python3 -I "$py" list); do run "M:$m" native src/action_context_kept_test.mbt; done
  else case "$v" in
    Q*) run "$v" "native js" src/computations/sequence_reserve_transaction_test.mbt ;;
    R*) run "$v" "native js" src/engine_registration_test.mbt ;;
    *) run "$v" "native js" "$files" ;;
  esac; fi
done
