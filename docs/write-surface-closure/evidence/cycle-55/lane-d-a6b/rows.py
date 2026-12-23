#!/usr/bin/env python3
# Prints the table of rows.md from checks.txt (the declarations each row cites). usage (repository root): rows.py
D = 'docs/write-surface-closure/evidence/cycle-55/lane-d-a6b/'
J = {'OV-005': '1', 'TR-093': '2', 'HX-114': '3', 'HX-115': '4', 'HX-198': '5', 'HX-199': '5', 'HX-200': '6', 'HX-201': '7', 'HX-202': '8',
     'HX-204': '9', 'HX-206': '10', 'TR-140': '不计', 'TR-141': '不计', 'TR-124': '不计', 'TR-125': '不计', 'TR-126': '不计'}
cites = {}
for l in open(D + 'checks.txt', encoding='utf-8'):
    c = l.rstrip('\n').split('\t')
    if len(c) == 5 and c[0] in J:
        d = cites.setdefault(c[0], {}).setdefault(c[2].rsplit(':', 1)[0], [])
        if c[3] not in d: d.append(c[3])
cls = {}
for l in (l for f in ('population.md', 'population-additions.md') for l in open('docs/write-surface-closure/' + f, encoding='utf-8')):
    c = l[2:].split(' | ')
    if c[0] in J and len(c) == 7: cls[c[0]] = c[5]
print('| 行 | 归类 | 判断 | 引到的声明 |\n|---|---|---|---|')
for r in J:
    print(f'| {r} | {cls[r]} | {J[r]} | ' + '；'.join(f'`{p[4:]}`：' + '、'.join(f'`{x}`' for x in n) for p, n in cites[r].items()) + ' |')
