#!/usr/bin/env python3
# Prints the table of rows.md from checks.txt (the declarations each row cites). usage (repository root): rows.py
import re
D = 'docs/write-surface-closure/evidence/cycle-55/lane-d-u2/'
J = {'HX-074': '1', 'HX-077': '2', 'HX-084': '3', 'HX-005': '3', 'HX-001': '4', 'HX-080': '4', 'HX-081': '4', 'HX-078': '5', **dict.fromkeys(('TR-159', 'TR-160', 'TR-161', 'TR-162'), '6'),
     'HX-121': '10', 'HX-123': '10', **dict.fromkeys(('TR-150', 'TR-152', 'TR-153', 'TR-154', 'TR-155', 'TR-156', 'TR-157'), '7'), 'HX-052': '8', 'HX-085': '9', 'HX-086': '9'}
BY = {'HX-074': 'OOS-23；D-13 (iii)', 'HX-077': 'P-4 (c)，OOS-03', 'HX-084': 'P-1 口径 (a)，D-11', 'HX-005': 'P-1 口径 (a)，D-11；主 agent 准改', **dict.fromkeys(('HX-001', 'HX-080', 'HX-081'), 'D-03，D-18；契约 1 C 类「只交出句柄」'),
      'HX-078': 'P-4 (c)，OOS-03', **{r: 'D-19，P-1 口径 (a)' for r in J if r.startswith('TR-')}, 'HX-052': 'D-04', 'HX-085': '契约 1 C 类「只交出句柄」', 'HX-086': '契约 1 C 类「只交出句柄」'}
J.update(dict.fromkeys(('HX-082', 'HX-083', 'HX-154', 'HX-155', 'HX-185', 'HX-186', 'HX-187', 'HX-188', 'HX-189', 'HX-190', 'HX-205'), '不计（返工，归类没有变）'))
BY.update({'HX-121': 'P-1 口径 (a)，D-11；主 agent 准改', 'HX-123': 'P-1 口径 (a)，D-11；主 agent 准改'})
J['HX-005'] = '3、10'
cites = {}
for l in open(D + 'checks.txt', encoding='utf-8'):
    c = l.rstrip('\n').split('\t')
    if len(c) == 5 and c[0] in J:
        d = cites.setdefault(c[0], {}).setdefault(c[2].rsplit(':', 1)[0], [])
        if c[3] not in d: d.append(c[3])
cls, basis = {}, {}
for l in (l for f in ('population.md', 'population-additions.md') for l in open('docs/write-surface-closure/' + f, encoding='utf-8')):
    c = l[2:].split(' | ')
    if c[0] in J and len(c) == 7: cls[c[0]], basis[c[0]] = c[5], c[6]
def disp(c, basis):
    m = re.match(r'本项关闭（处置：([^；）]+)', c)
    if m: return m[1]
    if c == '内核跨包管道': return '加闸（加能力参数）' if '处置：加能力参数' in basis or '处置：依设计 D-04 加能力参数' in basis else '?'
    return '不适用' if c == '非人口成员' else '不关闭'
print('| 行 | 归类 | 处置 | 判断 | 所依的决定 | 引到的声明 |\n|---|---|---|---|---|---|')
for r in J:
    print(f'| {r} | {cls[r]} | {disp(cls[r], basis[r])} | {J[r]} | {BY.get(r, '同原裁定；N-261')} | ' + '；'.join(f'`{p[4:]}`：' + '、'.join(f'`{x}`' for x in n) for p, n in cites.get(r, {}).items()) + ' |')
