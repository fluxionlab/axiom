#!/usr/bin/env python3
# Prints, for every line of population.md that differs from BASE, the characters taken out and put in.
# usage (repository root): rowdiff.py BASE
import difflib, subprocess, sys
A = 'docs/write-surface-closure/population.md'
old = subprocess.run(['git', 'show', f'{sys.argv[1]}:{A}'], capture_output=True, text=True, check=True).stdout.split('\n')
new = open(A, encoding='utf-8').read().split('\n')
print('lines', len(old), len(new))
for a, b in zip(old, new):
    if a == b: continue
    i = 0; print(a[:10])
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if op != 'equal': print('  -', repr(a[i1:i2]), '\n  +', repr(b[j1:j2]))
