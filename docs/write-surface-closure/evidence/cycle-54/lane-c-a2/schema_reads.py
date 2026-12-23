#!/usr/bin/env python3
# (1) For the declarations below and every declaration of src/async_computations they reach by name, the lines that read an engine's
#     schema or the table map made from it (`self.schema`, `self.table_map`). By name means over-approximated: a call `.f(` counts as a
#     call of every function or method named f in the package.
# (2) The public ComputationContext methods without a capability parameter whose signature gives back a ComputationContext.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-54/lane-c-a2/schema_reads.py COMMIT
import re, subprocess, sys
rev = sys.argv[1]
def git(*a):
    return subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
PKG = 'src/async_computations/'
decls = []
for p in git('ls-tree', '-r', '--name-only', rev, PKG).split():
    if not p.endswith('.mbt') or p.endswith('test.mbt'):
        continue
    ls = git('show', f'{rev}:{p}').split('\n')
    st = [i for i, l in enumerate(ls) if l.startswith('///|')] + [len(ls)]
    for a, b in zip(st, st[1:]):
        code = [(i + 1, l) for i, l in enumerate(ls[a:b], a) if not l.lstrip().startswith('//')]
        m = next((m for _, l in code if (m := re.match(r'(?:pub )?(?:impl .* with )?(?:async )?fn (?:\w+::)?(\w+)', l))), None)
        if m:
            head = next(l for _, l in code if l.strip())
            decls.append((m.group(1), p[len(PKG):], a + 1, b, head, code))
ROOTS = [
    ('TR-018', 'ExternalProcessEngine::settle_external_process('), ('TR-019', 'fn settle_external_process('),
    ('TR-028', 'OutboxEngine::claim_outbox_batch_in_tx('), ('TR-029', 'OutboxEngine::claim_outbox_batch('),
    ('TR-030', 'OutboxEngine::ack_outbox('), ('TR-033', 'OutboxEngine::replay_dead_letter('),
    ('TR-034', 'OutboxEngine::cleanup_terminal_entries('), ('TR-036', 'ScheduledTriggerEngine with fn on_schedule_timer('),
    ('TR-040', 'ScheduledTriggerEngine::reclaim_expired_leases('), ('TR-041', 'ScheduledTriggerEngine::cancel_trigger('),
    ('TR-042', 'ScheduledTriggerEngine::cleanup_terminal_triggers('),
    ('control (must not be 0)', 'OutboxEngine::fail_outbox('),
]
READ = re.compile(r'\bself\s*\.\s*(schema|table_map)\b')
total = 0
for row, mark in ROOTS:
    root = [d for d in decls if mark in d[4]]
    assert len(root) == 1, (row, len(root))
    todo, seen = root[:], {root[0][1:3]}
    hits = []
    while todo:
        d = todo.pop()
        body = '\n'.join(l for _, l in d[5])
        hits += [f'{d[1]}:{i} {l.strip()}' for i, l in d[5] if READ.search(l)]
        names = set(re.findall(r'\b(\w+)\(', body))
        for e in decls:
            if e[0] in names and e[1:3] not in seen:
                seen.add(e[1:3]); todo.append(e)
    if row.startswith('TR'):
        total += len(hits)
    else:
        assert hits
    print(f'{row}\tdeclarations reached {len(seen)}\treads of an engine schema {len(hits)}')
    for h in hits:
        print('\t' + h)
n = back = 0
for l in git('show', f'{rev}:src/runtime/pkg.generated.mbti').split('\n'):
    if re.match(r'pub (async )?fn ComputationContext::', l) and '@kernel.Cap' not in l:
        n += 1
        ret = l.rsplit(' -> ', 1)[1]
        if re.search(r'\bSelf\b|ComputationContext', ret) or 'owner' in l.lower().split('(', 1)[1]:
            back += 1; print('\t' + l)
print(f'# {rev}: reads of an engine schema {total}; ComputationContext methods without a capability {n}, giving back a context or taking an owner {back}')
