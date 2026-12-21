# which population declarations (given) reach each target via static edges of the tables (upward)
import sys, collections
T = sys.argv[1]; pops = dict(x.split('=') for x in sys.argv[2].split(',')); targets = sys.argv[3:]
up = collections.defaultdict(set); names = {}
for l in open(T + '/all-edges2.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t')
    if len(f) < 6 or f[6].startswith('dispatch:'): continue
    up[f[0]].add(f[2]); names[f[0]] = f[1]; names[f[2]] = f[3]
for t in targets:
    seen, st = set(), [t]
    while st:
        x = st.pop()
        if x in seen: continue
        seen.add(x); st.extend(up.get(x, ()))
    hit = [r for k, r in pops.items() if k in seen]
    direct = sorted(names.get(c, c) for c in up.get(t, ()))
    print(f'{t}\t{names.get(t)}\trows={",".join(sorted(hit))}\tcallers={"; ".join(direct)[:300]}')
