"""Takes one rule away in the tree of the current directory.  usage: variant.py <name> | list <prefixes>
R: the rules of a write (src/runtime/context_tx.mbt and its callers). M: one write method that does not go through it."""
import re, sys
R = 'src/runtime/'
X, L, P, C, S = R + 'context_tx.mbt', R + 'loan.mbt', R + 'protocol.mbt', R + 'controller.mbt', R + 'scheduler.mbt'
text = lambda f: open(f).read()
WARN = '#warnings("-unused_value-unused_field")\n'
edits = {
    'none': [],
    # what a failed write left stays; its savepoint stays, too, after the rollback
    'R01-not-taken-back': [(X, '        undone(written)\n        self.take_back()\n', '        undone(written)\n')],
    'R02-savepoint-left-open': [(X, '    self.conn.rollback_to_savepoint(self.savepoint)\n    self.conn.release_savepoint(self.savepoint)\n', '    self.conn.rollback_to_savepoint(self.savepoint)\n')],
    # what cannot be taken back is not remembered; a release that fails is no failure; it is not asked at the end of the callback, nor before the next operation
    'R03-never-broken': [(X, '  if failure is Some(_) {\n    self.keep', '  if failure is Some(_) && false {\n    self.keep')],
    'R04-release-of-undo-ignored': [(X, '    self.conn.rollback_to_savepoint(self.savepoint)\n    self.conn.release_savepoint(self.savepoint)\n', '    self.conn.rollback_to_savepoint(self.savepoint)\n    self.conn.release_savepoint(self.savepoint) catch { _ => () }\n')],
    'R05-broken-not-asked-at-the-end': [(L, '  tx.require_committable()\n', '  let _ = tx\n')],
    'R06-broken-not-asked-before-the-next': [(X, '  self.require_committable()\n  if self.lent_inside', '  if self.lent_inside')],
    # no turns; none for a read; the loan is not asked, at the beginning, after the wait
    'R07-no-turns': [(X, '  self.turn.acquire()\n  defer self.turn.release()\n', '')],
    'R08-reads-take-no-turn': [(X, '  self.in_turn(loan, () => statements(self.conn))\n', '  if loan is Some(loan) { loan.enter() }\n  defer (if loan is Some(loan) { loan.leave() })\n  self.require_free()\n  statements(self.conn)\n')],
    'R09-loan-not-asked-after-the-wait': [(X, '  if loan is Some(loan) {\n    loan.require_open()\n  }\n', '')],
    'R25-loan-not-asked': [(X, '  if loan is Some(loan) {\n    loan.enter()\n  }\n  defer (if loan is Some(loan) { loan.leave() })\n', ''), (X, '  if loan is Some(loan) {\n    loan.require_open()\n  }\n', '  let _ = loan\n')],
    # the events of a failed write are recorded: of the action, of a computation
    'R10-events-of-a-failure-action': [(C, '    undone=written => {\n', '    undone=written => {\n      self.events.append(written)\n')],
    'R11-events-of-a-failure-computation': [(P, '    undone=written => self.undone_events.append(written),\n', '    undone=written => {\n      record(written)\n      self.undone_events.append(written)\n    },\n')],
    # what is kept besides the events is done though the write failed
    'R12-settled-before-the-end': [(C, '    statements,\n  )\n}\n', '    async fn(tx, written) raise RuntimeError {\n      let result = statements(tx, written)\n      settle(result, written)\n      result\n    },\n  )\n}\n')],
    # the secret values of what was taken back are not registered: of the action, of a computation, by the propagation, of a host made by a hook
    'R13-secrets-of-undone-action': [(C, '      collect_secret_values_from_events(\n        self.storage.schema.plan(),\n        self.storage.table_map,\n        written,\n', '      collect_secret_values_from_events(\n        self.storage.schema.plan(),\n        self.storage.table_map,\n        [],\n')],
    'R14-secrets-of-undone-computation': [(P, '    undone=written => self.undone_events.append(written),\n', '    undone=_ => (),\n')],
    'R15-secrets-of-undone-propagation': [(S, '    events.append(ctx.undone_events)\n', '')],
    'R16-secrets-of-undone-host': [(P, '  errdefer self.undone_events.append(hosts)\n', '')],
    # a write inside another: the same name; its events, its hosts recorded at once
    'R17-inside-by-the-same-name': [(X, 'savepoint: self.savepoint + "_inside"', 'savepoint: self.savepoint')],
    'R18-hook-events-at-once': [(P, '          recorded_events: self.recorded_events.map(_ => written),\n', '')],
    'R19-hook-hosts-at-once': [(P, '          auto_created_host_events: Some(hosts),\n', '')],
    # a cancellation cuts off the savepoint, its release, the undoing; the first statement is begun by a task that is being cancelled
    'R20-savepoint-cancellable': [(X, '      let failure = to_the_end(() => self.conn.savepoint(self.savepoint))\n      if failure is Some(err) {\n        raise RuntimeError::Driver(err)\n      }\n', '      self.conn.savepoint(self.savepoint) catch {\n        err => raise RuntimeError::Driver(err)\n      }\n')],
    'R21-release-cancellable': [(X, '      let failure = to_the_end(() => self.conn.release_savepoint(self.savepoint))\n      if failure is Some(err) {\n        raise RuntimeError::Driver(err)\n      }\n', '      self.conn.release_savepoint(self.savepoint) catch {\n        err => raise RuntimeError::Driver(err)\n      }\n')],
    'R22-begun-though-cancelled': [(X, '      if @async.is_being_cancelled() {\n', '      if false {\n')],
    # a savepoint, a release that was refused is taken for done
    'R23-savepoint-refused-ignored': [(X, '      let failure = to_the_end(() => self.conn.savepoint(self.savepoint))\n      if failure is Some(err) {\n', '      let failure = to_the_end(() => self.conn.savepoint(self.savepoint))\n      if failure is Some(err) && false {\n')],
    'R24-release-refused-ignored': [(X, '      let failure = to_the_end(() => self.conn.release_savepoint(self.savepoint))\n      if failure is Some(err) {\n', '      let failure = to_the_end(() => self.conn.release_savepoint(self.savepoint))\n      if failure is Some(err) && false {\n')],
    # an error for which the kernel runs the dispatch again is not kept: handled, it commits
    'R26-conflict-not-kept': [(X, '      self.never_commit(err)\n      raise err\n', '      raise err\n')],
    # the rework. What the application raises goes before the conflict it has met; another failure does
    'R27-own-error-first': [(L, '    callback() catch {\n      err => raise tx.rerun_for().unwrap_or(err)\n    }\n', '    callback()\n')],
    'R28-last-failure-first': [(X, '  if self.failure is None || reruns_dispatch(err) {\n', '  if true || reruns_dispatch(err) {\n')],
    # what makes the dispatch fail is known inside the write only (the acceptor's O9 for a conflict); what is left running there is not kept
    'R29-kept-inside-only': [(X, '  if self.around is Some(around) {\n', '  if self.around is Some(around) && false {\n')],
    'R30-left-running-not-kept': [(L, '        if tx.around is Some(_) {\n', '        if tx.around is Some(_) && false {\n')],
    # the context around the code that runs inside a write: is not refused; those that wait stay waiting; is refused for good
    'R31-around-not-refused': [(X, '  if self.lent_inside {\n', '  if self.lent_inside && false {\n')],
    'R32-turn-kept-meanwhile': [(X, '  self.turn.release()\n  defer {\n    ignore(to_the_end(() => self.turn.acquire()))\n', '  defer {\n')],
    'R33-refused-afterwards': [(X, '    self.lent_inside = false\n', '')],
    # a savepoint whose making failed is left as it may be
    'R34-savepoint-that-failed-left': [(X, '      errdefer {\n        undone(written)\n        self.take_back()\n      }\n', ''), (X, '      if @async.is_being_cancelled() {\n', '      errdefer {\n        undone(written)\n        self.take_back()\n      }\n      if @async.is_being_cancelled() {\n')],
    # the acceptor's O4: after the wait, the loan around this one is not asked; O7: what an atomic write keeps stays though its row is deleted
    'R35-outer-loan-not-asked': [(L, '  if self.within is Some(outer) {\n    outer.require_open()\n  }\n', '')],
    'R36-baseline-stays-after-a-deletion': [(C, '    clear_tx_baselines_for_deleted_events(\n      self.storage,\n      self.tx_baseline_snapshots,\n      written,\n      0,\n    )\n', '    ignore(written)\n')],
}
OWN = {
    'O9-conflict-kept-inside-only': [(X, '      self.never_commit(err)\n      raise err\n', '      self.keep(err)\n      raise err\n')],
    'P1-left-running-kept-inside-only': [(L, '          tx.never_commit(self.still_running())\n', '          tx.keep(self.still_running())\n')],
    'P2-turn-back-cancellable': [(X, '    ignore(to_the_end(() => self.turn.acquire()))\n', '    self.turn.acquire() catch { _ => () }\n')],
    'P3-left-running-never-commits-anywhere': [(L, '        if tx.around is Some(_) {\n', '        if true {\n')],
    'P4-any-failure-goes-first': [(X, '  self.failure.filter(reruns_dispatch)\n', '  self.failure\n')],
    'P5-mark-removed-before-the-turn': [(X, '    ignore(to_the_end(() => self.turn.acquire()))\n    self.lent_inside = false\n', '    self.lent_inside = false\n    ignore(to_the_end(() => self.turn.acquire()))\n')],
}
# A method that writes as before: nothing is taken back, and what was recorded until a failure stays.
BYPASS = {
    'ActionWriteContext': (C, '''
///|
async fn[T] ActionWriteContext::unwhole(
  self : ActionWriteContext,
  settle~ : (T, Array[@storage.RecordMutationEvent]) -> Unit = (_, _) => (),
  statements : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.read(Some(self.loan), async fn(tx) raise RuntimeError {
    let written : Array[@storage.RecordMutationEvent] = []
    let result = statements(tx, written)
    settle(result, written)
    self.events.append(written)
    result
  })
}
'''),
    'ComputationContext': (P, '''
///|
async fn[T] ComputationContext::unwhole(
  self : ComputationContext,
  record : (Array[@storage.RecordMutationEvent]) -> Unit,
  statements : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.read(self.loan, async fn(tx) raise RuntimeError {
    let written : Array[@storage.RecordMutationEvent] = []
    let result = statements(tx, written)
    record(written)
    result
  })
}
'''),
}
for typ, (f, extra) in BYPASS.items():
    s = text(f)
    for part in s.split('///|\n'):
        m = re.search(r'^(?:pub )?async fn(?:\[\w+\])? ' + typ + r'::(\w+)\(', part, re.M)
        if m and 'self.write(' in part:
            edits['M-%s.%s' % (typ, m.group(1))] = [(f, part, part.replace('self.write(', 'self.unwhole(')), (f, None, extra)]
edits.update(OWN)
if __name__ == '__main__':
    if sys.argv[1] == 'list':
        print('\n'.join(k for k in edits if k[0] in sys.argv[2])); sys.exit()
    for f, old, new in edits[sys.argv[1]]:
        s = text(f)
        if old is None:
            open(f, 'w').write(s + new); continue
        if s.count(old) != 1:
            sys.exit('variant %s: %d places in %s' % (sys.argv[1], s.count(old), f))
        open(f, 'w').write(s.replace(old, new))
