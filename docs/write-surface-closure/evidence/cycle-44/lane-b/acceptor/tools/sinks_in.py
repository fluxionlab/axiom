import sys, os
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive'); import wsc_pop
T = sys.argv[1]
sites = []
for f in ['sites-s12.tsv', 'sites-s3.tsv', 'sites-s4.tsv', 'sites-s5.tsv']:
    for l in open(T + '/' + f, encoding='utf-8'):
        a = l.rstrip('\n').split('\t'); p, ln = a[0].rsplit(':', 1); sites.append((p, int(ln), a[1]))
for k in sys.argv[2:]:
    p, ln = k.rsplit(':', 1); ln = int(ln)
    ds = wsc_pop.decls(p); end = None
    for i, d in enumerate(ds):
        if d[0] == ln: end = ds[i + 1][0] - 1 if i + 1 < len(ds) else 10**9; name = d[1]
    print(f'== {k} {name} (to {end})')
    L = open(p, encoding='utf-8').read().split('\n')
    for sp, sl, lab in sorted(sites):
        if sp == p and ln <= sl <= end: print(f'   {sl}\t{lab}\t{L[sl-1].strip()[:110]}')
