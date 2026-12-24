"""Prints a table of overhead.txt: the mean of the medians of the runs, before and after.  usage: overhead.py < overhead.txt"""
import re, sys
from collections import OrderedDict
run = None; d = OrderedDict(); st = {}
for l in sys.stdin:
    m = re.match(r'== (\w+) (before|after)', l)
    if m: run = m.groups(); continue
    m = re.match(r'OVERHEAD (\S+) \| (.*?) \| statements (\d+) \| savepoint statements (\d+) \| .*?: (\d+), least', l)
    if m:
        d.setdefault((run[0], m[1], m[2]), {}).setdefault(run[1], []).append(int(m[5]))
        st[(m[1], m[2], run[1])] = (int(m[3]), int(m[4]))
print('| 数据库 | 一次派发 | 语句，前 → 后 | native，毫秒 | js，毫秒 |\n|---|---|---|---|---|')
mean = lambda x: sum(x) / len(x) / 1000
for (t, on, name), v in d.items():
    if t != 'native': continue
    def cell(t):
        v = d[(t, on, name)]; a, b = mean(v['before']), mean(v['after'])
        return f'{a:.3g} → {b:.3g}（{(b - a) / a * 100:+.0f}%）'
    a, b = st[(on, name, 'before')], st[(on, name, 'after')]
    print(f'| {on} | {name} | {sum(a)} → {sum(b)} | {cell("native")} | {cell("js")} |')
