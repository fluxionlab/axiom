#!/usr/bin/env python3
# The bases of batch A3 on the third of the four things of contract 1 C 「计算族保留行的依据（D-19）」: exactly one sentence says which request kinds P2 covers, and the kinds are
# those of the branches of the rule the basis cites, read from the lines of src/runtime/write_authorization.mbt. A write named without a branch has its own sentence: a context
# lent to a callback (the seven kinds of a computation, less those above), the output the scheduler writes (`RecordColumns` or `GlobalValue`, less those above;
# only `RecordColumns` for a handle whose constructor stops on every target but a `Property`: read from the source files of its type).
# Taken from the text of the bases and the source; nothing of a3_rows.py is used. usage (repository root, src/ = target): python3 -B a3_p2.py <c55-a3.py> <a3-additions.tsv>
import collections, glob, re, sys
SEVEN = 'EntityRows RelationLinks RecordColumns GroupHost GlobalValue InternalState Timer'.split()
P = 'evidence/cycle-54/lane-a/b3/p2-probes.tsv'
g = {'GROUPS': [], 'ROWS': {}}
exec(open(sys.argv[1], encoding='utf-8').read(), g)
bases = {i: v[3] for i, v in g['ROWS'].items()} | {l.split('\t')[0]: l.rstrip('\n').split('\t')[2] for l in open(sys.argv[2], encoding='utf-8')}
src = open('src/runtime/write_authorization.mbt', encoding='utf-8').read().split('\n')
side = collections.defaultdict(set)
for l in open('docs/write-surface-closure/' + P, encoding='utf-8'):
    if l[0] != '#':
        side[l.split('\t')[0]].add(l.split('\t')[1])
ONE = re.compile(r'P2 覆盖本行这些写的请求（([^）]*)），每一种都有拒绝与接受的探针（`' + re.escape(P) + r'`）。(?:(借给回调的上下文另能写的|调度器写输出时另问的)（([^）]*)）也各有拒绝与接受的探针。)?生命周期后果：')
names = lambda s: re.findall(r'`(\w+)`', s or '')


def arm(n):
    hit = [k for k in SEVEN + ['ProcessFence'] if any(re.match(r'\s*\(?' + k + r'\(', x) for x in src[n - 1:n + 1])]
    assert len(hit) == 1, (n, hit)
    return hit[0]


maker = {i: v[1].split('::')[0] for i, v in g['ROWS'].items() if v[1].endswith('::new')}
column_only = {t for t in set(maker.values()) for p in glob.glob('src/computations/*.mbt') if not p.endswith('test.mbt')
               for f in re.split(r'(?m)^///\|', open(p, encoding='utf-8').read())
               if re.search(r'(?m)^(?:pub )?fn ' + t + r'::', f) and ' must be mounted on a Property target' in f and re.search(r'Property\(entity~, property~\) =>\s*\(entity, property\)\s*_ =>\s*raise ', f)}


def wrong(b, output):
    m = ONE.findall(b)
    if len(m) != 1 or b.count('P2') != 1:
        return f'{b.count("P2")} mentions of P2, {len(m)} whole sentences'
    cited = {arm(int(n)) for n in re.findall(r'规则 `src/runtime/write_authorization\.mbt:(\d+)`', b)}
    said, why, more = names(m[0][0]), m[0][1], names(m[0][2])
    lent, out = '途中把上下文借给应用的回调' in b, '调度器另把 handle 交回的输出写进目标' in b
    want = [k for k in SEVEN if k not in cited and (lent or out and k in output)]
    if said != [k for k in SEVEN if k in cited] or cited - set(SEVEN):
        return f'says {said}, cites {sorted(cited)}'
    if more != want or bool(want) and why != ('借给回调的上下文另能写的' if lent else '调度器写输出时另问的'):
        return f'besides says {more}, should {want}'
    return '' if all(side[k] == {'refused', 'accepted'} for k in said + more) else 'a kind without both probes'


bad = {i: w for i, b in bases.items() if (w := wrong(b, ('RecordColumns',) if maker.get(i) in column_only else ('RecordColumns', 'GlobalValue')))}
print('constructors that take a Property only: ' + (' '.join(sorted(column_only)) or '-'))
print(f'bases {len(bases)}; the sentence on P2 missing or not what the basis cites: {len(bad)}' + ''.join(f'\n  {i}: {w}' for i, w in sorted(bad.items())))
sys.exit(bool(bad) or not bases)
