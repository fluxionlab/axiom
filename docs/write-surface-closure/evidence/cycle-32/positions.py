#!/usr/bin/env python3
# Lists every `file:line` written in the basis cell of the cycle 32 rows (M-03 step (4) batch A), with the line it
# names on the working tree (run it on the adjudication commit de04ad1, or on any commit whose src/ is that of 49bba66).
# A bare `:n` continues the last full path written before it (the convention of the basis texts).
# Text scanned: in population.md, the whole basis cell of each listed row; for TR-001 this includes the text written
# at cycle 30 (its positions were taken on a commit whose src/ is the same).
# Errors: a line number past the end of the file, or an empty line.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-32/positions.py
import re
POP = 'docs/write-surface-closure/population.md'
IDS = ['TR-004', 'TR-005', 'TR-112', 'TR-114', 'TR-116', 'TR-117', 'TR-118', 'TR-119', 'TR-120', 'TR-121',
       'TR-128', 'TR-129', 'TR-130', 'TR-131', 'TR-132', 'TR-143', 'TR-144',
       'HX-063', 'HX-064', 'HX-065', 'HX-071', 'HX-072', 'HX-075', 'TR-001']
MARK = '裁定：第 32 圈，位置取自 de04ad1'
rows = {}
for line in open(POP, encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX)-\d{3}) \|', line)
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
    assert MARK in text, rid
    if rid != 'TR-001':
        assert text.startswith(MARK), rid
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
