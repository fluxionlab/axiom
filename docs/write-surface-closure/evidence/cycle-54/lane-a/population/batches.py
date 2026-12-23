#!/usr/bin/env python3
# The batches of step (8) after the first step: every row left by unadjudicated.py is in exactly one batch.
# Input: the ids file of unadjudicated.py and b3/b3.txt. Checked here: each row once, none missing, at most 30 rows in a batch whose rows
# are decided by reading code, at most 20 judgements, and no batch rests on one of the same or a later wave.
# `B3` in a batch stands for the rows b3.txt gives that verdict. Judgements are an estimate (rows that differ only in facts a command gives count as one).
# The order after the acceptance of the first step (lane-a-acceptor/acceptance.md, 切法): A7 before A8, A5 before A9, HX-117 in A5, A6 before A8.
# A8 was over 30 rows on 4219524 (carry-segments.txt: 40 rows to adjudicate again); A11 takes those that can wait for it.
# A12 (cycle 55): HX-082 and HX-083 state what the rows of the open methods of Controller say, HX-087 those of ManagedRuntime. Run
# evidence/cycle-55/lane-b-m06/steps/open_methods.py again first: it has to give none for Controller, and for ManagedRuntime. A10 would be over 30 rows with them.
# HX-198..206 were added in cycle 55. The last six of A12 were adjudicated at the end of M-06: they come back only when carry-calibration.txt judges them 重裁.
# The `after` column is written by hand; what the bases cite is checked by lane-a-acceptor/scripts/cite_check.py before two batches are merged.
# A batch all of whose rows are adjudicated is printed with no rows. A0 has the rows of the first step that carry-calibration.txt judges 重裁 on M4.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/batches.py <ids file>
import re, sys
O = 'docs/write-surface-closure/evidence/cycle-54/lane-a'
ids = [l.strip() for l in open(sys.argv[1]) if l.strip()]
b3 = {l.split('\t')[0] for l in open(f'{O}/b3/b3.txt', encoding='utf-8') if l.split('\t')[1:2] == ['B3']}


def rng(s):
    out = []
    for p in s.split():
        k, a = p.split('-', 1)
        a = a.split('..')
        out += [f'{k}-{n:03d}' for n in range(int(a[0]), int(a[-1]) + 1)]
    return [i for i in out if i in left]


left = set(ids)
FIRST = 'TR-032 TR-054 TR-071 TR-148 SC-015 OV-002'
LAST = 'HX-042 HX-044..049 HX-120 HX-124 TR-130'   # locked rows that no row of A8 cites; of them TR-130 cites one of A8
# batch, wave, what decides it (read / command), judgements, what must be decided before, rows
B = [
    ('A0 rows of the first step, in place', 1, 'read', 5, '-', FIRST),
    ('A1 context write methods, where an owner is set', 1, 'read', 20, '-', 'TR-145..147 TR-149..163 SC-006..009 SC-011..014 SC-016..017'),
    ('A2 outbox, triggers, external processes, erasure', 1, 'read', 20, '-', 'TR-015 TR-017..019 TR-022..031 TR-033..042'),
    ('A3 B3 group', 2, 'command', 8, 'A1', 'B3'),
    ('A4 the asynchronous engine, forwarding rows', 2, 'read', 18, 'A1 A2', 'AD-001..011 TR-006..014 TR-127 HX-092 HX-094..097'),
    ('A5 output variants, sources of handles', 3, 'read', 19, 'A1 A4', 'OV-001 OV-003..018 SC-001..005 HX-117'),
    ('A6 the migration engine, stores and handles it gives out, setup hooks', 3, 'read', 17, 'A1', 'TR-086..097 HX-114..115 HX-001 HX-080..081 HX-121..123 HX-062 HX-073 HX-078..079'),
    ('A9 additions, first half', 4, 'read', 20, 'A1 A2 A4 A5', 'HX-131..168'),
    ('A7 what gives out handles and factories; trait methods', 4, 'read', 18, 'A1 A2 A3 A5', 'SC-018..042 HX-005 HX-074 HX-077 HX-084 HX-088..091'),
    ('A10 additions, second half', 5, 'read', 20, 'A9', 'HX-169..197'),
    ('A8 locked rows, in place', 5, 'read', 20, 'A1 A4 A6 A7', 'C'),
    ('A11 locked rows no row of A8 rests on, in place', 6, 'read', 4, 'A8', LAST),
    ('A12 what gives out Controller and ManagedRuntime, additions and rows of cycle 55', 6, 'read', 4, 'A2 A4 A5 A7 A9 A10', 'HX-082..083 HX-087 HX-198..206 HX-058 HX-085..086 TR-100..101 TR-111'),
]
C = {l.split('\t')[0] for l in open(f'{O}/population/carry-segments.txt', encoding='utf-8') if l.split('\t')[1:2] == ['重裁']}
seen, bad, wave = {}, 0, {}
print('batch\twave\tdecided by\trows\tjudgements (estimate)\tafter\tids')
for name, w, by, j, after, spec in B:
    key = name.split()[0]
    rows = sorted(b3 & left - C - set(rng(FIRST))) if spec == 'B3' else sorted(C & left - set(rng(LAST))) if spec == 'C' else [i for i in rng(spec) if spec in (FIRST, LAST) or i not in C and i not in b3]
    for i in rows:
        if i in seen:
            bad += 1; print(f'# twice: {i} {seen[i]} {key}')
        seen[i] = key
    if by == 'read' and len(rows) > 30 or j > 20:
        bad += 1; print(f'# over the limit: {key} {len(rows)} {j}')
    for a in after.split():
        if a != '-' and wave[a] >= w:
            bad += 1; print(f'# order: {key} after {a}')
    wave[key] = w
    print(f'{name}\t{w}\t{by}\t{len(rows)}\t{j}\t{after}\t{" ".join(rows)}')
miss = sorted(left - set(seen))
bad += len(miss)
print(f'# rows left {len(left)}, in batches {len(seen)}, missing {len(miss)} {" ".join(miss)}; judgements {sum(b[3] for b in B)}; problems {bad}')
sys.exit(bad > 0)
