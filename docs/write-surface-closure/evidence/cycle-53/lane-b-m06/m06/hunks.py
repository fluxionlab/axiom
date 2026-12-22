#!/usr/bin/env python3
"""Where the changes to the test files lie on the baseline: every hunk of `git diff -U0 <from> <to>` for the files named, with the
top-level declaration it falls in (or the comment between declarations), and whether test-changes.md lists that range in the
section of M-06 step (1), as a cell `<file>` | <name> | <first>–<last>.

At <from> the files have to equal the baseline e225a67 once the substitutions of contract 3 are reversed; then these hunks are all
the differences there are. evidence/cycle-51/lane-b/rev_compare.py says so by not listing them under DIFFERS.

usage: python3 -I hunks.py <from> <to> <file>...     (from the repository root)"""
import os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
FROM, TO, FILES = sys.argv[1], sys.argv[2], sys.argv[3:]
SRC = open(os.path.join(HERE, '../../../cycle-38/lane-a/classify.py')).read()
sys.argv = ['classify.py', FROM, '', '', '/dev/null']
exec(SRC[SRC.index('import collections'):SRC.index('def main():')].replace("os.makedirs(out, exist_ok=True)", ''))
SECTION = '### M-06 第 (1) 步'
parts = open(os.path.join(HERE, '../../../../test-changes.md')).read().split(SECTION)
listed = {}
for m in re.finditer(r'\| `(src/[^`]+)` \| (.+?) \| (\d+)–(\d+) \|', parts[-1].split('\n## ')[0] if len(parts) > 1 else ''):
    listed.setdefault(m.group(1), []).append((int(m.group(3)), int(m.group(4))))
total = missing = 0
for f in FILES:
    here, orig = show(FROM, f), show('e225a67', f)
    names = {(u['kind'], u['name'], u['occ']): u for u in units_of(orig, False)}
    us = units_of(here, False)
    out_lines = subprocess.run(['git', 'diff', '-U0', FROM, TO, '--', f], capture_output=True, text=True).stdout.splitlines()
    for l in out_lines:
        m = re.match(r'^@@ -(\d+)(?:,(\d+))? ', l)
        if not m:
            continue
        a, c = int(m.group(1)), int(m.group(2) or 1)
        b = a + max(c, 1) - 1
        found = [(names[(u['kind'], u['name'], u['occ'])], u['name']) for u in us if u['start'] <= b and a <= u['end']]
        cut = here.split('\n')[a - 1:b]
        if all(x.startswith('//') and not x.startswith('///') for x in cut):  # also a comment after the last line of a declaration
            found = []
        if found:
            ranges = [(o['start'], o['end'], n) for o, n in found]
        else:
            k = orig.split('\n').index(cut[0]) + 1
            ranges = [(k, k + c - 1, 'comment outside the declarations')]
        for s, e, n in ranges:
            total += 1
            ok = any(x <= s and e <= y for x, y in listed.get(f, []))
            missing += not ok
            print(f"{'listed ' if ok else 'MISSING'} {f} {a}-{b}: baseline {s}-{e} {n[:120]}")
print(f'{total} part(s), not listed: {missing}')
