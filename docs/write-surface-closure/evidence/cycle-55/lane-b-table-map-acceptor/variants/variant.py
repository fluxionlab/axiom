"""The acceptor's variants: takes one rule away in the tree of the current directory.  usage: variant.py <name>"""
import sys
X, P, C, S = ['src/runtime/%s.mbt' % f for f in ('context_tx', 'protocol', 'controller', 'scheduler')]
GRAPH = '  ComputationSourceMap::build_with_schema(sched.handles, self.schema)\n'
part = lambda f: [(C, GRAPH, '  { ..ComputationSourceMap::build_with_schema(sched.handles, self.schema), %s: sched.source_map.%s, }\n' % (f, f))]
edits = {
 'A1-order-shared': part('topo_order'),
 'A2-lifecycle-subscribers-shared': part('record_lifecycle_data_subscribers'),
 'A3-waits-again-only-once': [(X, '  while self.lent_inside is HasEnded {', '  if self.lent_inside is HasEnded {')],
 'A4-a-hook-that-raises-has-not-ended': [(X, '    if self.lent_inside is Runs {\n      self.lent_inside = HasEnded\n    }\n    ignore', '    ignore'), (X, '  code(self.inside())\n', '  let result = code(self.inside())\n  if self.lent_inside is Runs {\n    self.lent_inside = HasEnded\n  }\n  result\n')],
 'A5-given-way-forgotten-at-the-end': [(X, '    if self.lent_inside is Runs {\n      self.lent_inside = HasEnded\n    }\n    ignore', '    self.lent_inside = HasEnded\n    ignore')],
 'A6-lost-in-a-dispatch': [(P, '    hooks,\n    full_old_record_entities,\n    active_owner: None,\n    allow_external_process_fence: false,\n', '    hooks: RuntimeHooks::of_application(hooks.iter().collect()),\n    full_old_record_entities,\n    active_owner: None,\n    allow_external_process_fence: false,\n')],
 'A7-the-applications-as-an-engine': [(C, 'self.hooks.push(hook, of_kernel=false)', 'self.hooks.push(hook, of_kernel=true)')],
 'A8-giving-way-not-noticed': [(X, '  if self.lent_inside is Runs {\n    self.lent_inside = HasGivenWay\n  }\n}', '}')],
 'A9-turn-back-cancellable': [(X, '    ignore(to_the_end(() => self.turn.acquire()))\n', '    self.turn.acquire() catch { _ => () }\n')],
 'A10-one-of-the-application-makes-all': [(P, '      if of_kernel {\n', '      if self.hooks.entries.all(entry => entry.of_kernel) && of_kernel {\n')],
}
if __name__ == '__main__':
    if sys.argv[1] == 'list': print('\n'.join(edits)); sys.exit()
    for f, old, new in edits[sys.argv[1]]:
        s = open(f).read()
        if s.count(old) != 1: sys.exit('variant %s: %d places in %s' % (sys.argv[1], s.count(old), f))
        open(f, 'w').write(s.replace(old, new))
