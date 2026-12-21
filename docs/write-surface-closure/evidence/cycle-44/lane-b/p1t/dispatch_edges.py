#!/usr/bin/env python3
# M-04 step (2a) third batch (cycle 44 lane B): the trait-dispatch edges of task file P-22 supplementary conclusion 5.
# One-off evidence tool, not a gate, not maintained.
#
# usage (repository root): python3 -B dispatch_edges.py <chain-tables-dir> <dispatch-dir> <out-dir>
#   <chain-tables-dir> : the tables chain.sh derived on the commit (sink-encl.tsv, all-edges2.tsv)
#   <dispatch-dir>     : dispatch_probe.py's output on the same commit (sites.tsv, impls.tsv)
#   <out-dir>          : gets sink-encl.tsv (copied unchanged), all-edges2.tsv (the chain's rows, then the dispatch
#                        rows), dispatch-edges.tsv (the dispatch rows only)
# Rule (P-22 supplementary conclusion 5 (b)): for every call site in non-test src/ that the compiler resolves to a
# trait method T::M, one edge from the declaration enclosing the call to every implementation of T::M in non-test
# src/: each `impl T for X with M`, and the trait's own default `impl T with M` if there is one. Every probed site
# of non-test src/ has a trait-object, type-parameter or Self receiver (sites.tsv column 4), so no site is narrowed
# to one type's implementation. A dispatch row has the seven columns of all-edges2.tsv (callee decl, callee name,
# caller decl, caller name, caller vis, caller kind, call site) and an eighth, `dispatch <T>::<M>`.
import collections, os, shutil, sys

tables, ddir, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
impls = collections.defaultdict(list)
for l in open(os.path.join(ddir, 'impls.tsv'), encoding='utf-8'):
    t, m, at, name, ty, kind = l.rstrip('\n').split('\t')
    if kind == 'src':
        impls[(t, m)].append((at, name))
rows, bad = [], 0
for l in open(os.path.join(ddir, 'sites.tsv'), encoding='utf-8'):
    site, t, m, typ, encl, ename, vis, kind, where, _ = l.rstrip('\n').split('\t')
    if where != 'src':
        continue
    if not (typ.startswith('&') or typ in ('Self',) or typ.startswith('trait ') or len(typ) <= 2):
        print(f'concrete receiver, not handled: {site} {typ}', file=sys.stderr); bad = 1
    for at, name in impls.get((t, m), []):
        rows.append((at, name, encl, ename, vis, kind, site, f'dispatch {t}::{m}'))
rows = sorted(set(rows))
shutil.copyfile(os.path.join(tables, 'sink-encl.tsv'), os.path.join(out, 'sink-encl.tsv'))
with open(os.path.join(out, 'dispatch-edges.tsv'), 'w', encoding='utf-8') as f:
    for r in rows:
        f.write('\t'.join(r) + '\n')
with open(os.path.join(out, 'all-edges2.tsv'), 'w', encoding='utf-8') as f:
    f.write(open(os.path.join(tables, 'all-edges2.tsv'), encoding='utf-8').read())
    for r in rows:
        f.write('\t'.join(r) + '\n')
print(f'dispatch edges {len(rows)}; sites of non-test src without an implementation in non-test src: '
      f'{sum(1 for l in open(os.path.join(ddir, "sites.tsv"), encoding="utf-8") if l.split(chr(9))[8] == "src" and not impls.get(tuple(l.split(chr(9))[1:3])))}')
sys.exit(bad)
