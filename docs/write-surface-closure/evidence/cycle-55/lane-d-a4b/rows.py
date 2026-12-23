#!/usr/bin/env python3
# Prints the table of rows.md from checks.txt (the declarations each row cites). usage (repository root): rows.py
D = 'docs/write-surface-closure/evidence/cycle-55/lane-d-a4b/'
J = {'TR-013': 1, 'TR-127': 2, 'HX-092': 3, 'HX-094': 4, 'HX-090': 4, 'HX-095': 5, 'HX-091': 5, 'HX-096': 6, 'HX-097': 7, 'HX-089': 7,
     'OV-011': 8, 'OV-012': 9, 'OV-014': 10, 'OV-015': 11, 'OV-016': 11, 'OV-018': 12}
cites = {}
for l in open(D + 'checks.txt', encoding='utf-8'):
    c = l.rstrip('\n').split('\t')
    if len(c) == 5 and c[0] in J:
        d = cites.setdefault(c[0], {}).setdefault(c[2].rsplit(':', 1)[0], [])
        if c[3] not in d: d.append(c[3])
cls = {}
for l in open('docs/write-surface-closure/population.md', encoding='utf-8'):
    c = l[2:].split(' | ')
    if c[0] in J and len(c) == 7: cls[c[0]] = c[5]
print('| 行 | 归类 | 判断 | 引到的声明 |\n|---|---|---|---|')
for r in J:
    print(f'| {r} | {cls[r]} | {J[r]} | ' + '；'.join(f'`{p[4:]}`：' + '、'.join(f'`{x}`' for x in n) for p, n in cites[r].items()) + ' |')
