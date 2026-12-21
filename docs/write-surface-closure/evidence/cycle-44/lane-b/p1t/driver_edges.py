#!/usr/bin/env python3
# One-off (cycle 44 lane B): the dispatch edges of the two driver traits that dispatch_probe.py does not probe
# (DatabaseDriver, TransactionConn), added on top of tables-dispatch/. Not a gate, not maintained.
# usage (repository root): python3 -B driver_edges.py <chain-tables-dir> <dispatch-tables-dir> <out-dir>
# Call sites: the chain's S3 sites (`.execute(`) and every S4 site (`.query(`, DML and read) outside the driver and
# storage packages; each is a call of execute or query on a driver trait object. The receiver's trait is not resolved:
# each site gets an edge to every non-test src/ implementation of that method in both traits (over-approximation).
# Calls inside src/storage/ are not sites of the chain; they are reached only through ERStorage write or read methods.
# Implementations: `impl … DatabaseDriver for X with fn M(` and `impl … TransactionConn for X with fn M(` in non-test
# src/ (git grep). Output: out-dir/sink-encl.tsv (copied), all-edges2.tsv (the dispatch table's rows, then these),
# driver-edges.tsv (these only; 8th column `dispatch-driver <T>::<M>`).
import os, re, shutil, subprocess, sys

T, TD, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
shutil.copy(os.path.join(TD, 'sink-encl.tsv'), os.path.join(out, 'sink-encl.tsv'))
g = subprocess.run(['git', 'grep', '-nE', r'^(pub )?impl (@driver\.)?(DatabaseDriver|TransactionConn) for [A-Za-z0-9_]+ with fn (execute|query)\(',
                    '--', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt'], capture_output=True, text=True, check=True).stdout
impls = {'execute': [], 'query': []}
for l in filter(None, g.split('\n')):
    p, n, rest = l.split(':', 2)
    m = re.match(r'^(?:pub )?impl (@driver\.)?(DatabaseDriver|TransactionConn) for (\w+) with fn (execute|query)\(', rest)
    name = f'impl {m.group(1) or ""}{m.group(2)} for {m.group(3)} :: {m.group(4)}'
    impls[m.group(4)].append((f'{p}:{n}', name, m.group(2)))
sites = []
for f, meth in (('sites-s3.tsv', 'execute'), ('sites-s4.tsv', 'query')):
    for l in open(os.path.join(T, f), encoding='utf-8'):
        sites.append((l.split('\t')[0], meth))
enc = subprocess.run(['python3', '-B', 'docs/write-surface-closure/evidence/cycle-6/derive/wsc_pop.py', 'enclose', '.'],
                     input='\n'.join(a for a, _ in sites) + '\n', capture_output=True, text=True, check=True).stdout.split('\n')
enc = [e.split('\t') for e in enc if e]
rows = []
for (at, meth), e in zip(sites, enc):
    caller, cname, cvis, ckind = e[0], e[1], e[2], e[3]
    caller = at.split(':')[0] + ':' + e[4]
    for iat, iname, tr in impls[meth]:
        rows.append('\t'.join([iat, iname, caller, cname, cvis, ckind, at, f'dispatch-driver {tr}::{meth}']))
with open(os.path.join(out, 'driver-edges.tsv'), 'w', encoding='utf-8') as f:
    f.write(''.join(r + '\n' for r in rows))
with open(os.path.join(out, 'all-edges2.tsv'), 'w', encoding='utf-8') as f:
    f.write(open(os.path.join(TD, 'all-edges2.tsv'), encoding='utf-8').read())
    f.write(''.join(r + '\n' for r in rows))
print('implementations:', {k: [n for _, n, _ in v] for k, v in impls.items()})
print('sites', len(sites), 'driver edges', len(rows))
