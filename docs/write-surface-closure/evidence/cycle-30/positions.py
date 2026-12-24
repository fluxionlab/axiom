#!/usr/bin/env python3
# Lists every `file:line` written by the cycle 30 adjudication texts, with the line it names on the working tree.
# A bare `:n` continues the last full path written before it (the convention of the basis texts).
# Text scanned: in population.md, the whole basis cell of each of the six rows (for HX-080 and HX-078 this
# includes the text written at M-02, whose positions were taken on 0a81e35; the listing shows what they name on
# the working tree).
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-30/positions.py
import re, sys
POP = 'docs/write-surface-closure/population.md'
IDS = ['HX-080', 'HX-078', 'HX-120', 'TR-001', 'TR-113', 'TR-142']
MARK = 'M-03 第 (4) 步首批校准，第 30 圈'
rows = {}
for line in open(POP, encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX)-\d{3}) \|', line)
    if m and m.group(1) in IDS:
        rows[m.group(1)] = line.rstrip('\n').split(' | ')[-1]
bad = 0
for rid in IDS:
    text = rows[rid]
    assert MARK in text, rid
    last = None
    print(f'## {rid}')
    for m in re.finditer(r'`((?:src|docs)/[^`:]+)(?::(\d+))?`|`:(\d+)`', text):
        if m.group(1):
            path, n = m.group(1), m.group(2)
            last = path
            if n is None:
                continue
        else:
            path, n = last, m.group(3)
        if path.endswith('.md') or path.startswith('docs/'):
            try:
                l = open(path, encoding='utf-8').read().split('\n')[int(n) - 1]
            except Exception as e:
                l = f'ERROR {e}'; bad += 1
        else:
            try:
                l = open(path, encoding='utf-8').read().split('\n')[int(n) - 1]
            except Exception as e:
                l = f'ERROR {e}'; bad += 1
        if not l.strip():
            bad += 1; l = 'EMPTY LINE'
        print(f'{path}:{n}\t{l.strip()[:150]}')
print('errors', bad)
