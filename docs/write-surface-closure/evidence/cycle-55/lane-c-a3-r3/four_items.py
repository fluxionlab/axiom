#!/usr/bin/env python3
# The four things of contract 1 C 「计算族保留行的依据（D-19）」 in the bases of lane C that are classed 由声明驱动的框架写 (batch A3, HX-232 to HX-285), each searched for by itself:
#   1 the write declarations it writes through, 2 the binding the owner comes from, 3 the probes of P2 for its request kinds, 4 the rows of appendix F of what follows
# and, in one line each, the rows of the class outside lane C that lack one on this branch. usage (repository root): python3 -B four_items.py > four_items.txt
import collections, re, sys
D = 'docs/write-surface-closure/'
SAYS = [('writes', re.compile(r'规则 `src/runtime/write_authorization\.mbt:\d+`|P1 (?:把它们)?都列为 GUARDED')), ('binding', re.compile(r'属主[^。]*绑定')), ('P2', re.compile(r'P2 覆盖.*?p2-probes\.tsv')), ('appendix F', re.compile(r'生命周期后果：[^。]*附录 F'))]
WHY = [(range(246, 248), 'takes no context; the layer that would lend one does not run in this method'), (range(248, 282), 'reads only and hands on nothing that writes; what a method of a handle among them gives back the kernel writes, rows OV'),
       (range(282, 283), 'hands on a PostCommitContext, no computation context and no transaction; what it can write is TR-142, TR-143, TR-144, named in the row'),
       (range(283, 286), 'registers an engine as a RuntimeHook, makes and chooses no computation handle; what the hooks write is of the rows of the hooks')]
mine, other, bad = collections.OrderedDict(), collections.defaultdict(list), 0
for f in ('population.md', 'population-additions.md'):
    for l in open(D + f, encoding='utf-8'):
        m = re.match(r'^\| ([A-Z]{2}-\d+) \|', l)
        if not m or '| 由声明驱动的框架写 |' not in l or '裁定：第' not in l:
            continue
        b, n = l[l.rfind('裁定：第'):], int(m[1][3:])
        lack = [k for k, rx in SAYS if not rx.search(b)]
        if '步 A3；' in b or m[1][:2] == 'HX' and 232 <= n <= 285:
            why = next((w for r, w in WHY if m[1][:2] == 'HX' and n in r), None) if lack else None
            mine[m[1]] = (lack, why); bad += bool(lack) and why is None
        elif lack:
            other[' '.join(lack)].append(m[1])
c = collections.OrderedDict()
for i, (lack, why) in mine.items():
    c.setdefault((' '.join(lack) or 'nothing', why or ('-' if not lack else 'HAS TO SAY IT')), []).append(i)
print(f'# rows of lane C in the class: {len(mine)}; that lack one of the four and have to say it: {bad}')
for (k, w), v in c.items():
    print(f'{len(v)}\tlacks: {k}\t{w}\t{" ".join(v)}')
print('# the other rows of the class on this branch that lack one, not of this step')
for k, v in other.items():
    print(f'{len(v)}\tlacks: {k}\t{" ".join(v)}')
sys.exit(bool(bad))
