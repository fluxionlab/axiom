# Acceptor (cycle 44 lane B), one-off. D-19 P1 "经 trait 方法的调用": add, for every non-test call of a trait method
# name, an edge from the call's enclosing declaration to every non-test implementation of that method (trait default
# implementations included). Over-approximation by method name (a same-named non-trait call also gets the edges).
# Static upward closure is extended (closure.py, compiler probe) from every enclosing declaration of a call of a
# method that has an implementation reaching a write sink, until a fixpoint.
# usage (checkout root): python3 -I dispatch_fix.py <chain-tables-dir> <impls.tsv> <sites.tsv> <out-dir>
import sys, os, subprocess, collections
T, IMPLS, SITES, OUT = sys.argv[1:5]
os.makedirs(OUT, exist_ok=True)
CL = 'docs/write-surface-closure/evidence/cycle-6/derive/closure.py'
edges = [l.rstrip('\n').split('\t') for l in open(T + '/all-edges2.tsv', encoding='utf-8') if l.strip()]
sinks = {l.split('\t')[0] + ':' + l.split('\t')[1] for l in open(T + '/sink-encl.tsv', encoding='utf-8') if l.strip()}
probed = set()
for l in open(T + '/all-seeds.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t'); probed.add(f[0] + ':' + f[1])
for e in edges: probed.add(e[2])
impls = collections.defaultdict(list); iname = {}
for l in open(IMPLS, encoding='utf-8'):
    m, tr, k, h = l.rstrip('\n').split('\t'); impls[m].append(k); iname[k] = h
sites = [l.rstrip('\n').split('\t') for l in open(SITES, encoding='utf-8') if l.strip()]
names = {}
for e in edges: names[e[0]] = e[1]; names[e[2]] = e[3]
for s in sites: names.setdefault(s[2], s[3])
def reach_sink(D):
    up = collections.defaultdict(set)
    for e in edges: up[e[0]].add(e[2])
    for a, b in D: up[b].add(a)
    R, st = set(), list(sinks)
    while st:
        x = st.pop()
        if x in R: continue
        R.add(x); st.extend(up.get(x, ()))
    return R
log = open(OUT + '/fixpoint-log.txt', 'w', encoding='utf-8')
it = 0
while True:
    it += 1
    D = {(s[2], k) for s in sites for k in impls.get(s[0], [])}
    R = reach_sink(D)
    W = sorted(m for m, ks in impls.items() if any(k in R for k in ks))
    enc = {(s[2], s[4]) for s in sites if s[0] in W}
    new = sorted(k for k, kind in enc if k not in probed and kind in ('fn', 'let', 'const'))
    print(f'iteration {it}: dispatch edges {len(D)}, reach-sink {len(R)}, write-capable methods {len(W)}: {",".join(W)}; '
          f'enclosures of their calls {len(enc)}, not yet probed (fn/let/const) {len(new)}', file=log)
    for k in new: print('  new seed ' + k + '\t' + names.get(k, '?'), file=log)
    if not new: break
    seeds = OUT + f'/seeds-{it}.tsv'
    with open(seeds, 'w', encoding='utf-8') as f:
        for k in new:
            p, ln = k.rsplit(':', 1); f.write(f'{p}\t{ln}\t{names.get(k, "?")}\n')
    r = subprocess.run(['python3', '-B', CL, 'HEAD', seeds, 'all', 'src/'], capture_output=True, text=True)
    print('  closure.py exit', r.returncode, r.stderr.strip().replace('\n', ' | '), file=log)
    got = [l.split('\t') for l in r.stdout.split('\n') if l.strip()]
    open(OUT + f'/edges-{it}.tsv', 'w', encoding='utf-8').write(r.stdout)
    have = {tuple(e) for e in edges}
    for e in got:
        if tuple(e) not in have: edges.append(e); names[e[0]] = e[1]; names[e[2]] = e[3]
        probed.add(e[2])
    probed.update(new)
# final tables: static edges (archive + extensions) and the dispatch edges whose target reaches a sink
os.makedirs(OUT + '/tables', exist_ok=True)
with open(OUT + '/tables/all-edges2.tsv', 'w', encoding='utf-8') as f:
    for e in edges: f.write('\t'.join(e) + '\n')
    for s in sites:
        for k in impls.get(s[0], []):
            if k in R:
                f.write(f'{k}\t{iname[k].replace("pub impl ", "impl ")}\t{s[2]}\t{s[3]}\t-\t{s[4]}\tdispatch:{s[1]}:{s[0]}\n')
import shutil
shutil.copy(T + '/sink-encl.tsv', OUT + '/tables/sink-encl.tsv')
with open(OUT + '/dispatch-edges.tsv', 'w', encoding='utf-8') as f:
    for s in sites:
        for k in impls.get(s[0], []):
            f.write(f'{s[0]}\t{s[1]}\t{s[2]}\t{s[3]}\t{k}\t{"reaches-sink" if k in R else "no-sink"}\n')
print('done', file=log)
