#!/usr/bin/env python3
# The difference 17fc0742..427fe9b5 of the two population files, taken apart: which rows, which words, and whether the words fit the row.
#   1 only column 7 of 120 rows differs, and undoing the edits listed here gives the old row back, byte for byte
#   2 the kinds in the sentence on P2 are the arms of the rule the basis cites (src/runtime/write_authorization.mbt:<line>), each with a refused and an accepted probe
#   3 the extra sentence stands in the rows that lend the context (and names the rest of the seven) or whose output the scheduler writes (and names what it asks besides)
#   4 the rows that keep the old words on the host: which methods they are
# usage (repository root): python3 -B check120.py
import collections, re, subprocess
D = 'docs/write-surface-closure/'; A, B = '17fc0742', '427fe9b5'
def show(r, p): return subprocess.run(['git', 'show', f'{r}:{D}{p}'], capture_output=True, text=True, check=True).stdout
SEVEN = 'EntityRows RelationLinks RecordColumns GroupHost GlobalValue InternalState Timer'.split()
src = subprocess.run(['git', 'show', '3292a25a:src/runtime/write_authorization.mbt'], capture_output=True, text=True, check=True).stdout.split('\n')
def arm(n): return next(k for k in SEVEN + ['ProcessFence'] if any(k + '(' in x for x in src[n - 1:n + 1]))
side = collections.defaultdict(set)
for l in show(B, 'evidence/cycle-54/lane-a/b3/p2-probes.tsv').split('\n'):
    if l and l[0] != '#': side[l.split('\t')[0]].add(l.split('\t')[1])
both = {k for k in side if side[k] == {'refused', 'accepted'}}
KS = r'((?:`\w+`、?)+)'
P2 = re.compile(r'P2 覆盖本行这些写的请求（' + KS + r'），每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes\.tsv`）。')
LENT = re.compile(r'借给回调的上下文另能写的（' + KS + r'）也各有拒绝与接受的探针。')
SCH = re.compile(r'调度器写输出时另问的（' + KS + r'）也各有拒绝与接受的探针。')
FOUR = re.compile(r'计算族保留行的依据（D-19），说的是经借出的上下文做的写：.*?各行「由声明决定」的全部对象。')
HOST = {
 'A': ('表由定义定，载荷由计算的代码定；宿主只在目标是一列或几列时有，取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id。', '表由定义定，宿主与载荷由计算的代码定。'),
 'B': ('状态的种类与值由计算的代码定；键的其余部分也由它定，但其中的宿主，内核运行 handle 时取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id，应用的代码自己把上下文转给 handle 时由那段代码给', '状态的种类、键的其余部分与值由计算的代码定'),
 'C': ('给不给宿主由规则按目标核对；哪一行由名字与宿主定，宿主的来处同上', '给不给宿主由规则按目标核对，哪一行由计算的代码定'),
}
kinds = lambda s: re.findall(r'`(\w+)`', s)
rows = {}; bad = []
for p in ('population.md', 'population-additions.md'):
    x, y = show(A, p).split('\n'), show(B, p).split('\n'); assert len(x) == len(y)
    for a, b in zip(x, y):
        m = re.match(r'^\| (\w\w-\d+) \|', b)
        if a != b: rows[m[1]] = (a, b)
        if m and '步 A3；' in b: assert a != b, m[1]
c = collections.defaultdict(list)
for i, (a, b) in rows.items():
    t = b
    if '步 A3；' in b:
        g = P2.findall(b); cited = {arm(int(n)) for n in re.findall(r'规则 `src/runtime/write_authorization\.mbt:(\d+)`', b)}
        if len(g) != 1 or kinds(g[0]) != [k for k in SEVEN if k in cited] or not cited <= both: bad.append((i, 'kinds', g, cited))
        c['P2 ' + ' '.join(kinds(g[0]))].append(i)
        lent, sch, l, s = '途中把上下文借给应用的回调' in b, '调度器另把 handle 交回的输出写进目标' in b, LENT.findall(b), SCH.findall(b)
        if (len(l) == 1) != lent or (l and kinds(l[0]) != [k for k in SEVEN if k not in cited]): bad.append((i, 'lent', l))
        if (len(s) == 1) != (sch and not lent) or (s and kinds(s[0]) != [k for k in ('RecordColumns', 'GlobalValue') if k not in cited]): bad.append((i, 'scheduler', s))
        if l: c['lent: the rest of the seven'].append(i)
        if s: c['scheduler: ' + ' '.join(kinds(s[0]))].append(i)
        t = SCH.sub('', LENT.sub('', P2.sub('', t)))
        for k, (new, old) in HOST.items():
            assert t.count(new) <= 1
            if new in t: c['host ' + k].append(i); t = t.replace(new, old)
    else:
        f = FOUR.findall(b)
        if f:
            c[f'four items, form {sorted({x for x in [f[0]]})[0].count("被包的是内建 handle 时由它自己调；")}'].append(i); t = FOUR.sub('', t)
        if t != a:
            t = t.replace('能力交给上面写到的方法', '能力只交给上面写到的方法'); c['one word deleted'].append(i)
    if t != a: bad.append((i, 'undo does not give the old row'))
print('rows', len(rows), '; A3', sum('步 A3；' in b for _, b in rows.values()), '; kinds with both probes', ' '.join(k for k in SEVEN if k in both))
for k, v in c.items(): print(f'{k}: {len(v)}: {" ".join(v)}')
print('# rows of A3 that keep 「状态的种类、键的其余部分与值由计算的代码定」 or 「哪一行由计算的代码定」 on a timer')
for i, (a, b) in rows.items():
    if '步 A3；' in b and (HOST['B'][1] in b or HOST['C'][1] in b): print(i, re.search(r'`([^`]+)`', b.split('|')[3])[1])
print('BAD', len(bad)); [print(x) for x in bad]
