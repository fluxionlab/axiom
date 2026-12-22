#!/usr/bin/env python3
"""Acceptor: the assertions turned over by my variants (02-own-variants.txt) against the worker's
(variants-4fd225b.txt), both as baseline lines. Usage (repository root): python3 -I 05-comparison.py <dir of lane-b2>
My output has lines of 7a0a07e; the n-th assertion of a unit there is the n-th assertion of the unit at e225a67.
Only SQLite results are compared (the worker's variants other than bound-* ran on SQLite only)."""
import re, subprocess, sys

D = sys.argv[1]
P, R = 'src/runtime/v2_properties_and_routing_test.mbt', 'src/v2_patch_and_rsm_contracts_test.mbt'
UNITS = {'C2-53': (P, 'async test "Properties + RecordPatch full pipeline'),
         'C2-55': (P, 'async test "External ComputationBinding Invariant A'),
         'C2-56': (P, 'async fn run_d_c7_01_invariant_c_on_driver'),
         'C2-64': (R, 'async fn run_patch_eval_div_mod_zero_parity_suite')}
PAIRS = [('tw-guard-off', 'tw-no-guard'), ('app-guard-off', 'awc-no-guard'), ('tw-no-propagate', 'tw-no-propagate'),
         ('tw-no-before-commit', 'tw-no-before-commit'), ('rsm-initial-off', 'no-initial-state-on-insert'),
         ('initial-state-both-off', 'no-initial-state-on-insert-and-no-propagate'),
         ('guard-no-inline-fk', 'guard-without-inline-fk'), ('guard-no-merged-member', 'guard-without-inline-fk-of-members')]


def asserts(rev, path, head):
    L = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True).stdout.split('\n')
    i = next(k for k, l in enumerate(L) if l.startswith(head)); j = next(k for k in range(i, len(L)) if L[k] == '}')
    return [k + 1 for k in range(i, j) if re.match(r'^\s+assert_(eq|true|false)\(', L[k])]


MAP = {}
for u, (p, h) in UNITS.items():
    a, b = asserts('7a0a07e', p, h), asserts('e225a67', p, h)
    assert len(a) == len(b)
    for x, y in zip(a, b): MAP[(p, x)] = (u, y)
mine, cur, blk = {}, None, ''
for l in open(f'{D}/acceptor/02-own-variants.txt'):
    if l.startswith('## variant '): cur = l.split()[2]; mine[cur] = {u: set() for u in UNITS}
    elif l.startswith('-- ['): blk = l
    m = re.search(r'SOFT-FAIL (?:eq|true) (\S+?):(\d+):', l)
    if m and 'PostgreSQL' not in blk:
        u, n = MAP[(m.group(1), int(m.group(2)))]; mine[cur][u].add(n)
theirs, cur, u = {}, None, None
for l in open(f'{D}/variants-4fd225b.txt'):
    if l.startswith('## '): cur = l[3:].strip(); theirs[cur] = {}
    m = re.match(r'(C2-\d+) \[(\w+)', l)
    if m: u = m.group(1) if m.group(2) != 'postgres' else None
    m = re.search(r'FAILED: (.*?); not reached: (.*)', l)
    if m and u:
        theirs[cur][u] = ({int(x) for x in re.findall(r'(?<![\d(])(\d+)(?=\(| |$)', re.sub(r'\([^)]*\)', '', m.group(1)))},
                          {int(x) for x in re.findall(r'\d+', m.group(2))})
for a, b in PAIRS:
    print(f'{a}  <->  {b}')
    for u in UNITS:
        if u not in theirs[b]: print(f'   {u}: not run by the worker; mine {sorted(mine[a][u]) or "none"}'); continue
        f, miss = theirs[b][u]
        only_m, only_w = mine[a][u] - f, f - mine[a][u]
        s = 'same' if not only_m and not only_w else f'only mine {sorted(only_m)} (of these not reached in the worker\'s run: {sorted(only_m & miss)}), only the worker\'s {sorted(only_w)}'
        print(f'   {u}: {s}; mine {sorted(mine[a][u]) or "none"}')
