#!/usr/bin/env python3
# The statements of the asynchronous engine on a commit. For every declaration of src/async_computations/{engine,ddl,handle}.mbt that
# sends a statement or takes an entry of the engine: the lines that send one (`.execute(`, `.query(`), the lines that build a DML or DDL
# text, the lines that admit the entry, the lines that hand a capability on, and the callers by name in the three files. Then every
# place outside the tests, in all of src/, that names one of the functions listed in NAMES, and every place that builds an entry or the
# bound hook. By name: over-approximated.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a4a/statements.py COMMIT
import re, subprocess, sys
rev = sys.argv[1]
def git(*a, ok=(0,)):
    r = subprocess.run(['git', *a], capture_output=True, text=True)
    assert r.returncode in ok, r.stderr
    return r.stdout
PKG = 'src/async_computations/'
MARKS = [
    ('statement', re.compile(r'\.(execute|query)\(')),
    ('text', re.compile(r'"(INSERT INTO|UPDATE|DELETE FROM|CREATE (TABLE|INDEX)[A-Z ]*) ?')),
    ('admission', re.compile(r'\b(admit|admit_all|admit_for_hook|admitted_entry|bound_entry)\(')),
    ('capability', re.compile(r'@kernel\.Cap::mint\(\)')),
]
decls = []
for f in ('engine.mbt', 'ddl.mbt', 'handle.mbt'):
    ls = git('show', f'{rev}:{PKG}{f}').split('\n')
    st = [i for i, l in enumerate(ls) if l.startswith('///|')] + [len(ls)]
    for a, b in zip(st, st[1:]):
        code = [(i + 1, l) for i, l in enumerate(ls[a:b], a) if not l.lstrip().startswith('//')]
        head = next(((i, l) for i, l in code if re.match(r'(pub )?(impl .* with )?(async )?fn ', l)), None)
        if head:
            name = re.search(r'\bfn (?:\w+::)?(\w+)', head[1]).group(1)
            decls.append((f, head[0], head[1].rstrip('({ '), name, code))
for f, at, head, name, code in decls:
    hits = [(k, i, l.strip()) for i, l in code for k, r in MARKS if r.search(l) and i != at]
    if not hits:
        continue
    print(f'{PKG}{f}:{at}\t{head}')
    for k, i, l in hits:
        print(f'\t{k}\t:{i}\t{l}')
    call = re.compile(r'(?<![\w])' + name + r'\(')
    for f2, at2, _, name2, code2 in decls:
        for i, l in code2:
            if i != at2 and call.search(l):
                print(f'\tcalled by {name2}\t{f2}:{i}')
def grep(pattern):
    print(f'$ git grep -nE {pattern!r} {rev} -- src, without tests')
    for l in git('grep', '-nE', pattern, rev, '--', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt', ok=(0, 1)).splitlines():
        p, n, t = l.split(':', 3)[1:]
        if not t.lstrip().startswith('//'):
            print(f'\t{p}:{n}\t{t.strip()}')
NAMES = ('resolve_task_table_name', 'setup_async_task_table', 'insert_pending_task_in_tx', 'invalidate_unapplied_in_tx',
         'detach_host_tasks_on_delete_in_tx', 'cleanup_single_task_table_in_tx')
for n in NAMES:
    grep(rf'(^|[^A-Za-z0-9_]){n}([^A-Za-z0-9_]|$)')
grep(r'entries\.push\(|ControllerBoundHook::\{|bound\.push\(|async_hooks\.push\(')
grep(r'ahook\.')
grep(r'\.(task_table_name|registered_computation_ids)\(')
