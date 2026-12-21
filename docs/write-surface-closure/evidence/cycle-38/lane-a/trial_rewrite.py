#!/usr/bin/env python3
"""One-off, for the controls of contract 3 class B rule 5 (M-05 step (1a)): rewrites a scratch export in place to
the forms that M-05 step (1b) will use, at every M-05 call site the compiler reported, except in README.mbt.md
(its six units are class 2 and are rewritten through interaction dispatch in step (5)).
  Controller receiver:     <recv>.<M>(  ->  <recv>.test_writer(@test_support.TestCap::mint()).<M>(
  ManagedRuntime receiver: <recv>.<M>(  ->  <recv>.controller.test_writer(@test_support.TestCap::mint()).<M>(
Also adds "fluxionlab/axiom/internal/test_support" to the `for "test"` / `for "wbtest"` import block of every
package whose test files it rewrites (the runtime package imports it in its main block already).
Usage: python3 -I trial_rewrite.py <copy-dir> <m05-sites.tsv>
"""
import collections, os, re, sys

copy, tsv = sys.argv[1:3]
os.chdir(copy)
sites = collections.defaultdict(list)
for line in open(tsv).read().splitlines()[1:]:
    path, ln, col, recv, meth, _ = line.split('\t')
    if path.endswith('README.mbt.md'):
        continue
    sites[path].append((int(ln), int(col), recv, meth))
pkgs = set()
n = 0
for path, lst in sites.items():
    lines = open(path).read().split('\n')
    for ln, col, recv, meth in sorted(lst, key=lambda x: (x[0], -x[1])):
        row = lines[ln - 1]
        assert row[col - 1:col - 1 + len(meth)] == meth, (path, ln, col, meth)
        ins = ('controller.' if recv == 'ManagedRuntime' else '') + 'test_writer(@test_support.TestCap::mint()).'
        lines[ln - 1] = row[:col - 1] + ins + row[col - 1:]
        n += 1
    open(path, 'w').write('\n'.join(lines))
    pkgs.add((os.path.dirname(path), 'wbtest' if path.endswith('_wbtest.mbt') else 'test'))
for d, kind in sorted(pkgs):
    if d == 'src/runtime':
        continue
    p = os.path.join(d, 'moon.pkg')
    s = open(p).read()
    imp = '  "fluxionlab/axiom/internal/test_support",\n'
    m = re.search(r'import \{\n((?:[^}\n]*\n)*?)\} for "' + kind + '"', s)
    if m:
        if 'internal/test_support' not in m.group(1):
            s = s[:m.end(1)] + imp + s[m.end(1):]
    else:
        s = s.rstrip('\n') + '\n\nimport {\n' + imp + '} for "' + kind + '"\n'
    open(p, 'w').write(s)
print(f'rewritten call sites: {n}; files: {len(sites)}; test import blocks touched: {sorted(pkgs)}')
