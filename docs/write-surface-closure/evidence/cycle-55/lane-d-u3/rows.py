#!/usr/bin/env python3
# Prints rows.md: every row of c55-u5.py with its class and the judgement it counts under. usage (repository root): rows.py
import re, runpy
m = runpy.run_path('docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-u5.py'); ids = {**m['AGAIN'], **m['ADDED']}
two = set('TR-001 TR-014 TR-018 TR-019 TR-038 TR-086 TR-087 TR-096 TR-112 TR-127 TR-128 TR-129 TR-132 TR-143 TR-164 AD-008'.split()); three = {'HX-062', 'HX-073', 'HX-079'}
print('# 补四样的 79 行与改一句的 3 行：归类、处置与判断怎样计\n\n由 `rows.py` 得出。归类与处置都不变。判断的编号见 `proposal.md` 第 6 节；TR-013 传播的一句与 TR-093 都计在判断 1。返工的 8 行不计判断，不在表里；其中 HX-005、HX-084、HX-121、HX-123 在这一个提交里又补了写声明一句，计在判断 1。\n')
print('| 行 | 符号 | 归类 | 处置 | 判断 |\n|---|---|---|---|---|'); n = 0
for f in ('population', 'population-additions'):
    for l in open(f'docs/write-surface-closure/{f}.md', encoding='utf-8'):
        k = re.match(r'^\| ([A-Z]{2}-\d+) \|', l)
        if k and k[1] in ids:
            c = l[2:-3].split(' | '); n += 1
            print(f'| {k[1]} | {c[2]} | {c[5]} | 不关闭 | {3 if k[1] in three else 2 if k[1] in two else 1} |')
assert n == len(ids) == 82
