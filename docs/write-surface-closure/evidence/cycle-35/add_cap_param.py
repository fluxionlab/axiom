# One-off (M-04 step (1)): add a `_cap : @kernel.Cap,` parameter to the definitions of the twelve symbols named by
# D-04 for this step. Methods with a receiver get it right after `self : <Type>,`; the two Scheduler constructors
# (no receiver) get it as the first parameter. Same position as the M-03 gated symbols (`Self, @kernel.Cap, ...`;
# `with_transaction(@kernel.Cap, ...)`). Run from the repository root.
import re
TARGETS = {
    'src/runtime/controller.mbt': ['Controller::run_in_retryable_framework_transaction', 'Controller::propagate_mutations_in_tx',
                                   'Controller::propagate_mutations_with_phase1_in_tx', 'Controller::notify_before_commit_in_tx'],
    'src/runtime/idempotency.mbt': ['Controller::claim_idempotency_in_tx', 'Controller::finish_idempotency_in_tx'],
    'src/runtime/scheduler.mbt': ['Scheduler::new', 'Scheduler::new_with_schema', 'Scheduler::initialize_all_with_async_hooks',
                                  'Scheduler::initialize_all', 'Scheduler::propagate_with_async_hooks', 'Scheduler::propagate'],
}
done = {}
for f, syms in TARGETS.items():
    lines = open(f).read().split('\n')
    for i, line in enumerate(lines):
        m = re.match(r'^pub (async )?fn(\[[^\]]*\])? (\w+::\w+)\($', line)
        if not m or m.group(3) not in syms:
            continue
        sym = m.group(3)
        nxt = lines[i + 1]
        if re.match(r'^  self : \w+,$', nxt):
            lines[i + 1] = nxt + '\n  _cap : @kernel.Cap,'
        else:
            lines[i] = line + '\n  _cap : @kernel.Cap,'
        done[sym] = f'{f}:{i + 1}'
    open(f, 'w').write('\n'.join(lines))
allsyms = [s for v in TARGETS.values() for s in v]
print(len(done), 'definitions patched; missing', [s for s in allsyms if s not in done])
for s in allsyms:
    print(s, done.get(s))
