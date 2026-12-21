#!/usr/bin/env python3
# Lists every `file:line` written in the basis cell of the cycle 34 rows (M-03 step (4) batch B), with the line it
# names on the working tree (run it on the adjudication commit 2997531, or on any commit whose src/ is that of 49bba66).
# A bare `:n` continues the last full path written before it (the convention of the basis texts).
# Text scanned: in population.md, the part of the basis cell of each listed row from the marker on (the twelve rows of
# N-43 are re-adjudicated in place: the text before the marker was written at M-02 with positions on 0a81e35).
# Errors: a line number past the end of the file, or an empty line.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-34/positions.py
import re
POP = 'docs/write-surface-closure/population.md'
IDS = ['HX-002', 'HX-042', 'HX-044', 'HX-045', 'HX-046', 'HX-047', 'HX-048', 'HX-049', 'HX-050', 'HX-051', 'HX-124',
       'SN-007', 'HX-057']
MARK = '裁定：第 34 圈，位置取自 2997531'
rows = {}
for line in open(POP, encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX|SN)-\d{3}) \|', line)
    if m and m.group(1) in IDS:
        rows[m.group(1)] = line.rstrip('\n').split(' | ')[-1]
bad = 0
files = {}
def get(path):
    if path not in files:
        files[path] = open(path, encoding='utf-8').read().split('\n')
    return files[path]
for rid in IDS:
    text = rows[rid]
    assert text.count(MARK) == 1, rid
    text = text[text.index(MARK):]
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
        try:
            l = get(path)[int(n) - 1]
        except Exception as e:
            l = f'ERROR {e}'; bad += 1
        if not l.strip():
            bad += 1; l = 'EMPTY LINE'
        print(f'{path}:{n}\t{l.strip()[:150]}')
print('rows', len(IDS), 'errors', bad)
