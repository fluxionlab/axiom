#!/usr/bin/env python3
# What changed in the population files since a commit, row by row: which part of a base is new, and that without the new parts the old text is there again.
# usage (repository root): python3 -B diff120.py 17fc0742 > diff120.txt
import collections, re, subprocess, sys
D, base = 'docs/write-surface-closure/', sys.argv[1]
A = D + 'evidence/cycle-55/lane-c-a3-r2-acceptor/'
P2 = re.compile(r'P2 覆盖本行这些写的请求（([^）]*)），[^。]*。(?:(借给回调的上下文另能写的|调度器写输出时另问的)（([^）]*)）[^。]*。)?')
HOST = {'A': ('宿主与载荷由计算的代码定。', '载荷由计算的代码定；宿主只在目标是一列或几列时有，取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id。'),
        'B': ('状态的种类、键的其余部分与值由计算的代码定', '状态的种类与值由计算的代码定；键的其余部分也由它定，但其中的宿主，内核运行 handle 时取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id，应用的代码自己把上下文转给 handle 时由那段代码给'),
        'C': ('给不给宿主由规则按目标核对，哪一行由计算的代码定', '给不给宿主由规则按目标核对；哪一行由名字与宿主定，宿主的来处同上')}
FOUR = re.compile(r'计算族保留行的依据（D-19），说的是经借出的上下文做的写：.*?生命周期后果：[^。]*。')
want = dict(l.rstrip('\n').split('\t') for l in open(A + 'p2-kinds.txt', encoding='utf-8') if l[0] != '#')
hosts = dict(zip('ABC', (set(l.split()) for l in open(A + 'host-rows.txt', encoding='utf-8') if l[0] != '#')))
c, seen, bad, out = collections.Counter(), collections.defaultdict(set), [], []
for f in ('population.md', 'population-additions.md'):
    old = subprocess.run(['git', 'show', f'{base}:{D}{f}'], capture_output=True, text=True, check=True).stdout.split('\n'); new = open(D + f, encoding='utf-8').read().split('\n')
    assert len(old) == len(new)
    for a, b in zip(old, new):
        if a == b: continue
        i, t, parts, extra = (re.match(r'^\| ([A-Z]{2}-\d+) \|', b) or [0, b[:40]])[1], b, [], ''
        m = P2.findall(t)
        if m:
            t = P2.sub('', t, count=1); parts.append('P2'); k = ' '.join(re.findall(r'`(\w+)`', m[0][0])); extra = (m[0][1] + ' ' + m[0][2]).strip()
            if k != want.get(i): bad.append((i, 'kinds'))
        for k, (x, y) in HOST.items():
            if y in t: t = t.replace(y, x, 1); parts.append(k); seen[k].add(i)
        if FOUR.search(t): t = FOUR.sub('', t, count=1); parts.append('four')
        if t != a and t.replace('能力交给上面写到的方法', '能力只交给上面写到的方法', 1) == a: t = a; parts.append('只')
        if t != a: bad.append((i, 'another difference'))
        c['+'.join(parts)] += 1; out.append((i, '+'.join(parts), extra or '-'))
if {k: seen[k] for k in 'ABC'} != hosts: bad.append(('hosts', 'not the rows of host-rows.txt'))
print(f'# rows that changed since {base}: {len(out)}; with another difference, other kinds than p2-kinds.txt or other rows than host-rows.txt: {bad or 0}')
for k, v in c.most_common(): print(f'# {v} {k}')
for r in out: print('\t'.join(r))
sys.exit(bool(bad) or len(out) != 120)
