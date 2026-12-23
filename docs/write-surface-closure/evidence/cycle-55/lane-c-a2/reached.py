#!/usr/bin/env python3
# For each row of batch A2: the declarations of src/async_computations that it reaches by name and that send a statement or call another
# package with a capability, and every line outside engine_schema.mbt that reaches for the schema an engine was built from. That
# schema can only be had through a method of EngineSchema that compares; a line that goes around them (`.schema.schema`,
# `.schema.table_map`) is marked AROUND. By name means over-approximated: `f(` counts as a call of every declaration of the package
# named f, except where the receiver tells otherwise: a value of another package (OTHER), an engine by its variable (VALUES), `self`.
# Last line: the public ComputationContext methods without a capability parameter that give back a context or take an owner.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a2/reached.py COMMIT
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
        m = next(((i, l, m) for i, l in code if (m := re.match(r'(?:pub )?(?:impl (.*?) with )?(?:async )?fn (?:\[\w+\] ?)?(?:(\w+)::)?(\w+)', l))), None)
        if m:
            i, l, g = m
            own = g.group(2) or (g.group(1).split(' for ')[-1] if g.group(1) else None)
            decls.append(dict(name=g.group(3), own=own, trait=bool(g.group(1)), file=p[len(PKG):], at=i, end=b, head=l, body='\n'.join(x for _, x in code), code=code))
ROWS = [
    ('TR-015', 'ExternalProcessEngine with fn on_setup('), ('TR-017', 'ExternalProcessEngine with fn before_commit('),
    ('TR-018', 'ExternalProcessEngine::settle_external_process('), ('TR-019', 'fn settle_external_process('),
    ('TR-022', 'ManagedWorker::poll_outbox_once('), ('TR-023', 'ManagedWorker::poll_triggers_once('), ('TR-024', 'ManagedWorker::tick_once('),
    ('TR-025', 'OutboxEngine with fn on_setup('), ('TR-026', 'OutboxEngine with fn before_commit('), ('TR-027', 'OutboxEngine with fn on_erase_subject('),
    ('TR-028', 'OutboxEngine::claim_outbox_batch_in_tx('), ('TR-029', 'OutboxEngine::claim_outbox_batch('), ('TR-030', 'OutboxEngine::ack_outbox('),
    ('TR-031', 'OutboxEngine::fail_outbox('), ('TR-033', 'OutboxEngine::replay_dead_letter('), ('TR-034', 'OutboxEngine::cleanup_terminal_entries('),
    ('TR-035', 'ScheduledTriggerEngine with fn on_setup('), ('TR-036', 'ScheduledTriggerEngine with fn on_schedule_timer('),
    ('TR-037', 'ScheduledTriggerEngine with fn before_commit('), ('TR-038', 'ScheduledTriggerEngine::drain_due_triggers('),
    ('TR-039', 'fn drain_due_triggers('), ('TR-040', 'ScheduledTriggerEngine::reclaim_expired_leases('),
    ('TR-041', 'ScheduledTriggerEngine::cancel_trigger('), ('TR-042', 'ScheduledTriggerEngine::cleanup_terminal_triggers('),
]
CALL = re.compile(r'(@\w+\.)?(?:\b(\w+)(::|\.))?\b(\w+)\(')
VALUES = {'engine': 'ScheduledTriggerEngine', 'eng': 'ScheduledTriggerEngine', 'outbox_eng': 'OutboxEngine'}
OTHER = ('controller', 'storage', 'driver', 'tx', 'd', 'ctx', 'handle', 'clock')
READ = re.compile(r'(?<!controller)\.schema\s*\.')
SINK = re.compile(r'\.execute\(|"(?:UPDATE|DELETE FROM|INSERT INTO) |\) UPDATE "|@kernel\.Cap::mint\(\)')
CROSS = re.compile(r'\.\s*(\w+)\(\s*@kernel\.Cap::mint\(\)')
RAW = re.compile(r'\.schema\s*\.\s*(schema|table_map)\b')
def callees(d):
    body = d['body']
    out = []
    for q in CALL.finditer(body):
        pkg, recv, sep, name = q.groups()
        if pkg:
            continue
        for e in decls:
            if e['name'] != name or e is d or e['trait'] and sep != '.':
                continue
            if sep == '::' and e['own'] != recv:
                continue
            if sep == '.':
                if not e['own']:
                    continue
                want = VALUES.get(recv) or (d['own'] if recv == 'self' else None)
                if want and e['own'] != want or recv in OTHER:
                    continue
            if not sep and e['own'] and body[max(0, q.start() - 1):q.start()] != '.':
                continue
            out.append(e)
    return out
for row, mark in ROWS:
    root = [d for d in decls if mark in d['head']]
    assert len(root) == 1, (row, len(root))
    todo, seen = root[:], [root[0]]
    while todo:
        for e in callees(todo.pop()):
            if e not in seen:
                seen.append(e); todo.append(e)
    reads = [(e['file'], i, l.strip()) for e in seen if e['file'] != 'engine_schema.mbt' for i, l in e['code'] if READ.search(l) or RAW.search(l)]
    print(f"{row}\t{root[0]['file']}:{root[0]['at']}\tdeclarations reached {len(seen)}\treads of an engine's schema {len(reads)}")
    for f, i, l in sorted(reads):
        print(f"\t{f}:{i}\tschema\t{'AROUND ' if RAW.search(l) else ''}{l}")
    for e in sorted(seen, key=lambda e: (e['file'], e['at'])):
        if SINK.search(e['body']):
            print(f"\t{e['file']}:{e['at']}-{e['end']}\t{(e['own'] + '::' if e['own'] else '') + e['name']}\t{' '.join(sorted(set(CROSS.findall(e['body'])))) or 'own statement'}")
n = back = 0
for l in git('show', f'{rev}:src/runtime/pkg.generated.mbti').split('\n'):
    if re.match(r'pub (async )?fn ComputationContext::', l) and '@kernel.Cap' not in l:
        n += 1
        if re.search(r'\bSelf\b|ComputationContext', l.rsplit(' -> ', 1)[1]) or 'owner' in l.lower().split('(', 1)[1]:
            back += 1; print('\t' + l)
print(f'# {rev}: ComputationContext methods without a capability {n}, giving back a context or taking an owner {back}')
