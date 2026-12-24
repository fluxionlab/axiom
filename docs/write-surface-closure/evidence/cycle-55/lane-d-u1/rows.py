#!/usr/bin/env python3
# Prints the table of rows.md from checks.txt (the declarations each row cites). usage (repository root): rows.py
import re
D = 'docs/write-surface-closure/evidence/cycle-55/lane-d-u1/'
J = {'HX-142': '1', 'HX-155': '2', 'HX-185': '2', 'HX-186': '2', 'HX-187': '2', 'HX-189': '2', 'HX-190': '2', 'HX-172': '3', 'HX-205': '4', 'HX-209': '5',
     'HX-121': '6', 'HX-123': '6', 'SC-029': '7', 'SC-030': '7', 'HX-117': '8', 'HX-197': '9', 'HX-082': '10', 'HX-083': '10', 'HX-087': '11', 'HX-005': '12',
     **dict.fromkeys(('TR-147', 'HX-188', 'TR-158', 'HX-154', 'TR-167', 'HX-211', 'HX-210', 'HX-207', 'HX-208'), '不计')}
BY = {'HX-142': '账本 N-222 (3)', 'HX-155': 'TR-163；D-19', 'HX-185': 'HX-052；D-04', 'HX-186': 'TR-145；D-19', 'HX-187': 'TR-146；D-19', 'HX-189': 'TR-148；D-19',
      'HX-190': 'TR-149；D-19', 'HX-172': '契约 1 B (7)，P-1 口径 (a)', 'HX-205': 'P-4 (b)，D-04；账本 N-177 (5)', 'HX-209': '契约 1 B (5)', 'HX-121': 'P-1 口径 (a)，D-11',
      'HX-123': 'P-1 口径 (a)，D-11', 'SC-029': 'P-1 口径 (a)，D-11', 'SC-030': 'P-1 口径 (a)，D-11', 'HX-117': 'D-04；契约 1 C 类「只交出句柄」', 'HX-197': '契约 1 B (7)，P-1 口径 (a)',
      'HX-082': 'P-4 (d)，补充结论四，D-05', 'HX-083': 'P-4 (d)，补充结论四，D-05', 'HX-087': '契约 1 C 类「剩下的写分属两类以上」', 'HX-005': 'P-1 口径 (a)，D-11，D-12',
      'TR-147': 'D-04', 'HX-188': 'D-04（同 TR-147）', 'TR-158': 'D-11 (iv)，D-04', 'HX-154': 'D-11 (iv)（同 TR-158）', 'TR-167': 'D-04；账本 N-253 (2)', 'HX-211': '账本 N-253 (2)（同 TR-167）',
      'HX-210': '账本 N-253 (2)（同 TR-165）', 'HX-207': '账本 N-195 (2)', 'HX-208': '账本 N-195 (2)'}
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
    print(f'| {r} | {cls[r]} | {disp(cls[r], basis[r])} | {J[r]} | {BY[r]} | ' + '；'.join(f'`{p[4:]}`：' + '、'.join(f'`{x}`' for x in n) for p, n in cites.get(r, {}).items()) + ' |')
