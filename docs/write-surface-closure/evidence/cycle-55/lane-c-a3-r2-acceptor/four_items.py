#!/usr/bin/env python3
# HX-232 to HX-285: which of them have to say the four things of contract 1 C 「计算族保留行的依据（D-19）」 (ledger N-269 (3)), and which of the four they say.
# In scope: a computation's writes happen through the row, i.e. its function hands on a context or a transaction, or a handle that runs later.
# What the function hands on is taken from callees.txt (the mint sites reached from it) and from its signature in no_write.txt, not from the wording.
# usage (repository root, documents of 00293eaf): python3 -B four_items.py
import os, re, collections
H = os.path.dirname(os.path.abspath(__file__)); D = 'docs/write-surface-closure/'
call = {l.split(' | ')[0]: l.split(' | ')[1] for l in open(H + '/callees.txt', encoding='utf-8') if ' | ' in l}
sig = {l.split('\t')[0]: l.rstrip('\n').split('\t')[-1] for l in open(D + 'evidence/cycle-55/lane-c-a3-r2/no_write.txt', encoding='utf-8') if '\treached ' in l}
add = open(D + 'population-additions.md', encoding='utf-8').read(); pop = open(D + 'population.md', encoding='utf-8').read()
WHY = {'lend': 'in scope: lends the context it is given', 'plan': 'takes no context; the lending layer it reaches does not run',
       'attach': 'registers an engine as a RuntimeHook, no ComputationHandle; what the hooks write is of the rows of the hooks',
       'post': 'hands on a PostCommitContext, neither a computation context nor a transaction; its three writes are TR-142, TR-143, TR-144, named in the row',
       'read': 'reads only; hands on nothing that writes'}
n = collections.defaultdict(list)
for i in range(232, 286):
    l = re.search(rf'^\| HX-{i} \|.*$', add, re.M)[0]; t = l[l.rfind('裁定：第'):]; s = re.search(r'`([^`]+)`', l.split('|')[3])[1]
    c, g = call[s], sig[s]
    k = 'attach' if 'register_engine_hook' in c else 'lend' if 'lend' in c and 'ComputationContext' in g else 'plan' if 'lend' in c else 'post' if s.endswith('rerun_post_commit') else 'read'
    n[k].append(i)
    if k == 'lend':
        to = re.findall(r'归 (HX-\d+)', t)
        print(f'HX-{i}', 'write declarations', 'yes' if 'P1' in t or 'TR-1' in t else 'no', '; binding of the owner', 'yes' if '绑定' in t else 'no', '; P2', 'yes' if 'P2' in t else 'no', '; appendix F', 'yes' if '附录 F' in t else 'no',
              '; sends to', ' '.join(f"{x} ({'A3' if re.search(rf'^\| {x} .*步 A3；', add + pop, re.M) else 'not adjudicated on this lane'})" for x in to))
for k, v in n.items():
    print(f'# {len(v)} {WHY[k]}: ' + ' '.join(f'HX-{x}' for x in v))
