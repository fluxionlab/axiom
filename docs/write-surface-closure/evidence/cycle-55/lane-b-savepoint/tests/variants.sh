#!/usr/bin/env bash
# Takes one rule away at a time in a clone and runs the tests that guard it; prints each test that fails.
# usage: variants.sh <repository> <commit> <empty directory to use> [variant...]     (under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3; shift 3
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
py="$dir/.git/variant.py"
cat > "$py" <<'PY'
import sys
B = 'src/runtime/business_transaction.mbt'
N, J, C = 'src/driver/pg_native.mbt', 'src/driver/pg_js.mbt', 'src/driver/pg_common.mbt'
FIELD = '  priv mut closed : Bool\n'
MAKE = '      ..self,\n      closed: false,\n'
FIRST = '        savepoint_seq: 0,\n      },\n      closed: false,\n'
SP = '    Some(Savepoint) =>\n      raise RuntimeError'
SP_END = '          "\' is open; until it ends, only the scope its callback was given can be used",\n      )\n'
CLOSE = '        inner.closed = true\n'
LEFT = '        if inner.occupant is Some(_) {\n          self.state.aborted = true\n        }\n'
RAISE = '    if inner.occupant is Some(_) {\n      raise RuntimeError'
OWN = '      ..self,\n      state: { ..self.state, running: 0, },\n      closed: false,\n'
OCC = '  self.occupy(Savepoint)\n  defer self.vacate()\n'
SLEEP = """              if delay > 0 {
                @async.sleep(delay)
              }
              continue
"""
READING = '  if self.state.reading > 0 {\n'
IN = '  self.state.reading = self.state.reading + 1\n'
OUT = '  defer {\n    self.state.reading = self.state.reading - 1\n  }\n  let found = f()\n'
FIRSTONLY = '  if slot.failure is None {\n    slot.failure = Some(err)\n  }\n'
READS = ['find_records', 'find_one', 'lock_records', 'find_relations', 'get_global_value', 'count', 'aggregate', 'find_page', 'hydrate_lookups']
def field(name, type_, inner, first):
    return [(B, FIELD, FIELD + f'  priv mut {name} : {type_}\n'), (B, MAKE, MAKE + f'      {name}: {inner},\n'), (B, FIRST, FIRST + f'      {name}: {first},\n')]
edits = {
    'none': [],
    # the scope a savepoint is open on is not refused
    'P1-around-not-refused': [(B, SP, '    Some(Savepoint) if self.closed =>\n      raise RuntimeError'), (B, SP_END, SP_END + '    Some(Savepoint) => ()\n')],
    # nested: only the outermost scope is refused
    'P2-only-outermost-refused': field('depth', 'Int32', 'self.depth + 1', '0') + [(B, SP, '    Some(Savepoint) if self.depth > 0 => ()\n' + SP), (B, '  prefix + self.state.savepoint_seq.to_string()\n', '  self.depth = self.depth + 0\n  prefix + self.state.savepoint_seq.to_string()\n')],
    # nested: only the scope next to the innermost is refused
    'P3-only-next-refused': field('around', 'BusinessTransactionScope?', 'Some(self)', 'None') + [(B, OCC, OCC + '  let around = self.around\n  self.around = around\n  if around is Some(a) {\n    a.occupant = None\n  }\n  defer (if around is Some(a) { a.occupant = Some(Savepoint) })\n')],
    # the scope of a savepoint is not closed
    'P4-not-closed': [(B, CLOSE, '        inner.closed = false\n')],
    # it is closed when the callback returns or raises, not when it is cancelled
    'P5-not-closed-when-cancelled': [(B, CLOSE, '        inner.closed = !@async.is_being_cancelled()\n')],
    # what the callback left running does not end the transaction
    'P6-left-running-not-aborted': [(B, LEFT, '')],
    # ... nor is it told where the callback returned
    'P7-left-running-not-told': [(B, RAISE, '    if false {\n      raise RuntimeError')],
    'P8-left-running-ignored': [(B, LEFT, ''), (B, RAISE, '    if false {\n      raise RuntimeError')],
    # every scope has a state of its own: one cannot commit, the others do not know
    'P9-state-of-its-own': [(B, MAKE, OWN)],
    # the names start again in every scope
    'P10-names-again': field('seq', 'Int32', '0', '0') + [(B, '  self.state.savepoint_seq = self.state.savepoint_seq + 1\n  prefix + self.state.savepoint_seq.to_string()\n', '  self.state.savepoint_seq = 0\n  self.seq = self.seq + 1\n  prefix + self.seq.to_string()\n')],
    # a dispatch refused on a closed scope does not end the transaction under Abort
    'P11-refused-on-closed-not-aborted': [(B, '    errdefer (if self.state.active &&\n', '    errdefer (if self.is_active() &&\n')],
    # the scope stays occupied after the savepoint
    'P12-never-free-again': [(B, OCC, '  self.occupy(Savepoint)\n')],
    # what runs is known only to its own scope when the secret values are let go of
    'P13-running-of-the-body-scope-only': [(B, '  self.state.running > 0\n', '  self.occupant is Some(_)\n')],
    # the three that lived through the last acceptance
    'O3-scope-free-in-backoff': [(B, SLEEP, SLEEP.replace('                @async.sleep(delay)\n', '                self.occupant = None\n                @async.sleep(delay)\n                self.occupant = Some(Dispatch)\n'))],
    'O4-secrets-cleared-while-running': [(B, '          if !bt.is_running() {\n', '          if true {\n')],
    'O10-retry-after-failed-rollback': [(B, '          if undone && is_bt', '          if is_bt')],
    # a read does not keep a savepoint and a dispatch from beginning
    'R1-not-refused-beside-a-read': [(B, READING, '  if self.state.reading > 1000 {\n')],
    # ... only one on its own scope does: what a savepoint left behind is not seen
    'R2-reads-of-the-scope-only': field('reads', 'Int32', '0', '0') + [(B, READING, '  if self.reads > 0 {\n'), (B, IN, IN + '  self.reads = self.reads + 1\n  defer {\n    self.reads = self.reads - 1\n  }\n')],
    # a read that failed or was cancelled stays counted
    'R3-counted-for-ever-after-a-failure': [(B, OUT, '  let found = f()\n  self.state.reading = self.state.reading - 1\n')],
    # what was read in a savepoint that is over is handed out
    'R4-handed-out-after-the-savepoint': [(B, '  let found = f()\n  if !self.is_active() {\n', '  let found = f()\n  if false {\n')],
    # a read is refused beside a read
    'R5-one-read-at-a-time': [(B, IN, '  if self.state.reading > 0 {\n    raise RuntimeError::Unsupported("a read is running")\n  }\n' + IN)],
    # a dispatch refused beside a read leaves the transaction as it was, under Abort too
    'R6-refused-beside-a-read-not-aborted': [(B, '    self.occupy(Dispatch)\n  }\n', '    self.assert_usable()\n  }\n  self.occupy(Dispatch)\n')],
    # the answer to COMMIT is not looked at
    'C1-answer-ignored': [(C, '  if answer == "COMMIT" {\n', '  if answer != "" {\n')],
    'C2-answer-ignored-on-native': [(N, '  check_commit_answer(answer, slot.failure)\n', '  check_commit_answer(answer + "COMMIT", slot.failure) catch {\n    _ => ()\n  }\n')],
    'C3-answer-ignored-on-js': [(J, '  check_commit_answer(answer, slot.failure)\n', '  check_commit_answer(answer + "COMMIT", slot.failure) catch {\n    _ => ()\n  }\n')],
    # a conflict is told as any other failure, or any other failure as a conflict
    'C4-conflict-not-told': [(C, '    Some(RetryableConflict(sqlstate~, ..)) =>\n', '    Some(RetryableConflict(sqlstate~, ..)) if sqlstate is None =>\n')],
    'C5-everything-a-conflict': [(C, '    _ => raise DriverError::QueryFailed(sqlstate=Some("25P02"), message~)\n', '    _ => raise DriverError::RetryableConflict(sqlstate=Some("25P02"), message~)\n')],
    # the last failure is told, not the first
    'C6-last-failure': [(f, FIRSTONLY, '  slot.failure = Some(err)\n') for f in (N, J)],
    # what a savepoint took back, or what an earlier transaction met, is still told
    'C7-kept-after-the-savepoint': [(f, a + '  slot.failure = None\n', a) for f, a in ((N, '    [],\n  )\n  c_pg_res_clear(res)\n'), (J, '    [],\n  )\n'))],
    'C8-kept-into-the-next-transaction': [(f, '  slot.failure = None\n  let tid = ', '  let tid = ') for f in (N, J)],
    # the connection is thrown away
    'C9-connection-destroyed': [(f, '  self.release_conn(slot, false)\n  check_commit_answer(', '  self.release_conn(slot, answer != "COMMIT")\n  check_commit_answer(') for f in (N, J)],
}
# one method that reads does not count as a read
for m in READS:
    edits['R7-uncounted-' + m] = [('method', m, '')]
v = sys.argv[1]
if v == 'list':
    print('\n'.join(edits)); sys.exit()
for f, old, new in edits[v]:
    if f == 'method':
        t = open(B, encoding='utf-8').read()
        at = t.index('  self.read(async fn() raise RuntimeError {\n', t.index(f'pub async fn BusinessTransactionScope::{old}('))
        t = t[:at] + '  self.uncounted(' + t[at + len('  self.read('):]
        t += '\n///|\nasync fn[T] BusinessTransactionScope::uncounted(\n  self : BusinessTransactionScope,\n  f : async () -> T raise RuntimeError,\n) -> T raise RuntimeError {\n  self.assert_usable()\n  f()\n}\n'
        open(B, 'w', encoding='utf-8').write(t)
        continue
    t = open(f, encoding='utf-8').read()
    assert t.count(old) == 1, (v, f, t.count(old), old)
    open(f, 'w', encoding='utf-8').write(t.replace(old, new))
PY
R=src/runtime/business_transaction
first() {   # the files that guard the rule
  case $1 in
    P*) echo ${R}_savepoint_scope_test.mbt ${R}_running_dispatch_test.mbt ;;
    O*) echo ${R}_running_dispatch_test.mbt ;;
    R*) echo ${R}_running_read_test.mbt ;;
    C*) echo src/driver/commit_answered_by_rollback_test.mbt src/runtime/commit_answered_by_rollback_test.mbt ;;
  esac
}
all="${R}_savepoint_scope_test.mbt ${R}_running_dispatch_test.mbt ${R}_running_read_test.mbt ${R}_scope_kept_test.mbt ${R}_cancelled_test.mbt ${R}_scope_lifecycle_test.mbt src/runtime/commit_answered_by_rollback_test.mbt src/driver/commit_answered_by_rollback_test.mbt"
for v in ${*:-$(python3 -I "$py" list)}; do
  git checkout -q -- src; python3 -I "$py" "$v" || exit 8
  for t in native js; do
    for files in "$(first "$v")" "$all"; do   # every file, where the first ones let the variant through
      [ -n "$files" ] || continue
      echo "== $v | $t | $(echo $files | wc -w | tr -d ' ') files"
      perl -e 'alarm 240; exec @ARGV' moon test --target "$t" $files > .git/out 2>&1
      grep -E '^\[fluxionlab.* failed|^Total|^Error' .git/out | cut -c1-200
      grep -qE '^Total|^Error' .git/out || { echo "did not end within 240 s"; break; }
      grep -q 'failed: 0\.' .git/out || break
    done
  done
done
