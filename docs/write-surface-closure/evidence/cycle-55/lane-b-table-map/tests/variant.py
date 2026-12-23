"""Takes one rule away in the tree of the current directory.  usage: variant.py <name> | list
T, P: the rules of this step, and the two of the acceptor for the end of a hook. R, M: those of lane-b-half-write, as they were."""
import glob, importlib.util, os, re, sys
at = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../lane-b-half-write/tests/variant.py')
spec = importlib.util.spec_from_file_location('before', at); before = importlib.util.module_from_spec(spec); spec.loader.exec_module(before)
X, P, C, S = before.X, before.P, before.C, before.S
TM, ST, SR = 'src/storage/table_map.mbt', 'src/storage/er_storage.mbt', 'src/async_computations/scheduled_trigger.mbt'
END = '    ignore(to_the_end(() => self.turn.acquire()))\n    self.lent_inside = No\n'
PUSH = 'self.hooks.push(hook, of_kernel=%s)'
edits = dict(before.edits)
edits['R13-secrets-of-undone-action'] = [(f, a.replace('self.storage.table_map,', 'self.storage.table_map(@kernel.Cap::mint()),'), b.replace('self.storage.table_map,', 'self.storage.table_map(@kernel.Cap::mint()),')) for f, a, b in edits['R13-secrets-of-undone-action']]
# Said of what `lent_inside` is now.
edits['R06-broken-not-asked-before-the-next'] = [(X, '  self.require_committable()\n  if !(self.lent_inside is No)', '  if !(self.lent_inside is No)')]
edits['R07-no-turns'] = [(X, '  self.take_turn()\n  defer self.turn.release()\n', '')]
edits['R31-around-not-refused'] = [(X, '  if !(self.lent_inside is No) {\n', '  if !(self.lent_inside is No) && false {\n')]
edits['R32-turn-kept-meanwhile'] = [(X, '  self.turn.release()\n  defer {\n', '  defer {\n'), (X, '    ignore(to_the_end(() => self.turn.acquire()))\n', '')]
edits['R33-refused-afterwards'] = [(X, '    self.lent_inside = No\n', '')]
edits.update({
    # the graph the scheduler runs by is handed out
    'T1-own-graph-handed-out': [(C, '  ComputationSourceMap::build_with_schema(sched.handles, self.schema)\n', '  sched.source_map\n')],
    # an engine is a hook of the application; every hook is the kernel's; hooks nobody registered are the kernel's
    'T2-engine-as-the-applications': [(C, PUSH % 'true', PUSH % 'false')],
    'T3-the-applications-as-an-engine': [(C, PUSH % 'false', PUSH % 'true')],
    'T4-unregistered-as-an-engine': [(P, '{ hook, of_kernel: false, }', '{ hook, of_kernel: true, }')],
    # whose a hook is, is lost: in a context made anew, at the setup
    'T5-lost-when-made-anew': [(C, '    hooks: self.hooks,\n  }\n}', '    hooks: RuntimeHooks::of_application(self.hooks.iter().collect()),\n  }\n}')],
    'T6-lost-at-the-setup': [(S, '    ..ComputationContext::new(@kernel.Cap::mint(), storage~, tx~, now_ms~),\n    hooks,\n', '    ..ComputationContext::new(@kernel.Cap::mint(), storage~, tx~, now_ms~),\n    hooks: RuntimeHooks::of_application(hooks.iter().collect()),\n')],
    # an engine is given to the entry of the application
    'T7-attached-by-the-other-entry': [(SR, 'controller.register_engine_hook(@kernel.Cap::mint(), bound)', 'controller.register_hook(bound)')],
    # the acceptor's: the end of a hook does not wait for the turn when it is cancelled; the refusal ends before the turn is back
    'P2-turn-back-cancellable': [(X, '    ignore(to_the_end(() => self.turn.acquire()))\n', '    self.turn.acquire() catch { _ => () }\n')],
    'P5-allowed-before-the-turn': [(X, END, '    self.lent_inside = No\n    ignore(to_the_end(() => self.turn.acquire()))\n')],
    # a hook that never gives way: those that wait are refused all the same; are refused when their turn comes before the write goes on;
    # that others had the turn while the hook ran is not kept for those who come after the hook has ended
    'G1-refused-without-giving-way': [(X, '      self.lent_inside = HasEnded\n', '      self.lent_inside = HasGivenWay\n')],
    'G2-does-not-wait-again': [(X, '  while self.lent_inside is HasEnded {\n    self.turn.release()\n    self.turn.acquire()\n  }\n', '')],
    'G3-giving-way-is-forgotten': [(X, '  if self.lent_inside is Runs {\n    self.lent_inside = HasGivenWay\n  }\n}', '}')],
    # a mapping has one kind of its conditions in common with the schema it is made from
    'D1-pairs-of-exists': [(TM, '      MatchExp::Exists(\n        target_entity~,\n        join_pairs=join_pairs.copy(),', '      MatchExp::Exists(\n        target_entity~,\n        join_pairs~,')],
    'D2-pairs-of-not-exists': [(TM, '      MatchExp::NotExists(\n        target_entity~,\n        join_pairs=join_pairs.copy(),', '      MatchExp::NotExists(\n        target_entity~,\n        join_pairs~,')],
    'D3-checks': [(TM, 'check_expr: spec.check_expr.map(own_scalar_expr)', 'check_expr: spec.check_expr')],
    'D4-where-of-constraints': [(TM, '      where_clause: spec.where_clause.map(own_bool_exp),\n      check_expr', '      where_clause: spec.where_clause,\n      check_expr')],
    'D5-where-of-indexes': [(TM, 'indexes[i] = { ..spec, where_clause: spec.where_clause.map(own_bool_exp), }', 'indexes[i] = { ..spec, where_clause: spec.where_clause, }')],
    'D6-entities': [(TM, '  for _, mapping in entities {\n    own_conditions(mapping.managed_constraints, mapping.indexes)', '  for _, mapping in entities {\n    own_conditions(mapping.managed_constraints.copy(), mapping.indexes.copy())')],
    'D7-relations': [(TM, '  for _, mapping in relations {\n    own_conditions(mapping.managed_constraints, mapping.indexes)', '  for _, mapping in relations {\n    own_conditions(mapping.managed_constraints.copy(), mapping.indexes.copy())')],
    'D8-arrays-and-objects-of-a-value': [(TM, '    Array(items) => Json::array(items.map(own_json))\n', '    Array(_) => value\n'), (TM, '      Json::object(own)\n', '      value\n')],
    # by the interface only (outsider.sh): each road by which an application had the mapping, the graph, the entry
    'I1-map-by-the-context': [(P, 'pub fn ComputationContext::table_map(\n  self : ComputationContext,\n  _cap : @kernel.Cap,\n)', 'pub fn ComputationContext::table_map(\n  self : ComputationContext,\n)')],
    'I2-map-of-the-storage': [(ST, '  priv table_map : EntityToTableMap\n', '  table_map : EntityToTableMap\n')],
    'I3-map-by-the-accessor': [(ST, 'pub fn ERStorage::table_map(\n  self : ERStorage,\n  _cap : @kernel.Cap,\n)', 'pub fn ERStorage::table_map(\n  self : ERStorage,\n)')],
    'I4-graph-of-the-scheduler': [(S, '  priv source_map : ComputationSourceMap\n', '  source_map : ComputationSourceMap\n')],
    'I5-entry-of-the-engines': [(C, 'pub fn Controller::register_engine_hook(\n  self : Controller,\n  _cap : @kernel.Cap,\n', 'pub fn Controller::register_engine_hook(\n  self : Controller,\n')],
})
if __name__ == '__main__':
    if sys.argv[1] == 'list':
        print('\n'.join(edits)); sys.exit()
    todo = edits[sys.argv[1]]
    # A parameter taken away is taken from the calls too; a context is named `ctx` in the packages of the computations.
    calls = {'I1': r'()(\bctx\s*\.table_map\()@kernel\.Cap::mint\(\)', 'I3': r'(\bctx\s*)?(\.table_map\()@kernel\.Cap::mint\(\)', 'I5': r'()(\.register_engine_hook\()@kernel\.Cap::mint\(\), '}.get(sys.argv[1][:2])
    for f in glob.glob('src/**/*.mbt', recursive=True) if calls else []:
        s = open(f).read(); t = re.sub(calls, lambda m: m[0] if m[1] else m[2], s)
        if t != s: open(f, 'w').write(t)
    for f, old, new in todo:
        s = open(f).read()
        if old is None:
            open(f, 'w').write(s + new); continue
        if s.count(old) != 1:
            sys.exit('variant %s: %d places in %s' % (sys.argv[1], s.count(old), f))
        open(f, 'w').write(s.replace(old, new))
