#!/usr/bin/env python3
# D-19 P1 「沿用条件」: an excluded declaration stays excluded without being read again only if its text has not changed
# since the commit on which the reason was read, after the normalisation of contract 3 B (1)(2) (accessor call back to field
# read, then the capability argument, then the capability parameter). One-off evidence tool; the normalisation and the lookup
# of declarations are those of evidence/cycle-29/carry.py.
# usage (repository root): python3 -B exclusion_carry.py <target> <work dir>
import importlib.util, os, sys
E = 'docs/write-surface-closure/evidence'
spec = importlib.util.spec_from_file_location('carry', f'{E}/cycle-29/carry.py')
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)
target, work = sys.argv[1:3]
os.makedirs(work, exist_ok=True)
READ_ON = {'evidence/cycle-41': '5031a92', 'evidence/cycle-44': 'd7035e6', 'evidence/cycle-45': '6ccb8df', 'evidence/cycle-53': 'c74be0f', 'evidence/cycle-55': '3292a25'}
log, bad = [], 0
tt = c.materialise(os.getcwd(), target, work, 'full', log)[2]


def find(tree, name):
    out = []
    for p in tree.all_packages():
        for f in tree.package_files(p):
            if not c.is_test(f):
                out += [(f, b[0], b[3]) for b in tree.mbt_blocks(f) if b[2] and (b[2] == 'fn ' + name or b[2] == key(name))]
    return out


def key(name):
    return c.decl_key(name.replace(' :: ', ' with fn ') + '(')


print('declaration\treason read on\tthere\ton ' + target + '\ttext')
for l in open(f'{E}/cycle-53/lane-a/p1/exclusion.tsv', encoding='utf-8'):
    if l.startswith('#') or not l.strip():
        continue
    name, where = l.rstrip('\n').split('\t')
    rev = next(v for k, v in READ_ON.items() if where.startswith(k))
    a, b = find(c.materialise(os.getcwd(), rev, work, 'full', log)[2], name), find(tt, name)
    verdict = 'same' if len(a) == len(b) == 1 and a[0][2] == b[0][2] else 'differs' if len(a) == len(b) == 1 else 'NOT-UNIQUE'
    bad += verdict != 'same'
    pos = lambda x: ','.join(f'{f}:{n}' for f, n, _ in x) or '-'
    print(f'{name}\t{rev}\t{pos(a)}\t{pos(b)}\t{verdict}')
print(f'# not the same: {bad} (positions are those of the normalised trees)')
