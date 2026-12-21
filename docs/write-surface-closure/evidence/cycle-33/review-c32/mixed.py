#!/usr/bin/env python3
"""Trial (review c33): handle-base-set types whose write-reaching rows fall into two or more
non-closure classes, and every population row that hands such a type out.
Run from a tree whose src/ is 0a81e35 and docs/ is the commit under review:
  python3 -I mixed.py <population.md> <types-file>
Class of a row: its class column if locked (not 未归类), else the tentative class of appendix H.
A row counts as remaining write unless its class/disposition is 本项关闭 with 删除/改为私有/加闸."""
import re, sys
pop, typesf = sys.argv[1], sys.argv[2]
types = [t.strip() for t in open(typesf) if t.strip() and not t.startswith('#')]
rows, appH = {}, {}
sec = None
for l in open(pop, encoding='utf-8'):
    if l.startswith('### 3.'): sec = l.split()[1]
    if l.startswith('## 附录 H'): sec = 'H'
    if l.startswith('## ') and not l.startswith('## 3.') and not l.startswith('## 附录 H'):
        if sec == 'H': sec = None
    m = re.match(r'^\| `?([A-Z]{2}-\d+)`? \|', l)
    if not m: continue
    c = [x.strip() for x in l.rstrip('\n').split(' | ')]
    if sec == 'H':
        appH[m.group(1)] = dict(lock=c[1], disp=c[2], tent=c[4], step=c[5])
    elif sec and sec.startswith('3.'):
        rows[m.group(1)] = dict(sec=sec, src=c[1], sym=c[2].strip('`'), pos=c[3].strip('`'), reach=c[4], cls=c[5])
def klass(i):
    r, h = rows[i], appH.get(i, {})
    if not r['cls'].startswith('未归类'): return r['cls'], 'locked'
    return h.get('tent', '?') + ' / disp ' + h.get('disp', '?'), 'tentative'
def remaining(i):
    k, _ = klass(i)
    if k.startswith('本项关闭') and ('处置：保留' not in k): return None
    if 'disp 删除' in k or 'disp 加闸' in k or 'disp 改为私有' in k: return None
    base = re.sub(r'（.*$', '', k.split(' / ')[0]).strip()
    return base
mbti = {}
def line(pos):
    f, n = pos.rsplit(':', 1)
    if f not in mbti: mbti[f] = open(f, encoding='utf-8').read().split('\n')
    return mbti[f][int(n) - 1]
print('# types:', len(types))
for t in types:
    meth = [i for i, r in rows.items() if r['sec'] == '3.1' and (r['sym'].startswith(t + '::') or r['sym'].startswith(t + '.'))]
    rem = {}
    for i in meth:
        k = remaining(i)
        if k: rem.setdefault(k, []).append(i)
    if len(rem) < 2: continue
    print(f'\n## {t}: write-reaching rows in 3.1 = {len(meth)}; remaining classes = {len(rem)}')
    for k, ids in sorted(rem.items()): print(f'  {k}: {", ".join(sorted(ids))}')
    closed = [i for i in meth if remaining(i) is None]
    print(f'  closed by this item (not remaining): {", ".join(sorted(closed)) or "-"}')
    pat = re.compile(r'(?<![A-Za-z0-9_])(@[a-z_]+\.)?&?' + re.escape(t) + r'\b')
    ho = []
    for i, r in rows.items():
        if '.mbti:' not in r['pos'] or not r['reach'].startswith('交出句柄'): continue
        try: L = line(r['pos'])
        except Exception: continue
        # skip the type's own methods (receiver Self) and its declaration
        if re.match(r'^pub (async )?fn ' + re.escape(t) + '::', L): continue
        if pat.search(L): ho.append(i)
    print(f'  hand-out rows naming {t} (.mbti position, 交出句柄):')
    for i in sorted(ho):
        k, st = klass(i)
        print(f'    {i} {rows[i]["sym"]} @ {rows[i]["pos"]} | {st}: {k} | step {appH.get(i,{}).get("step")}')
