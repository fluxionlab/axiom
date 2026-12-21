import sys, os, re, importlib.util
spec = importlib.util.spec_from_file_location('carry', 'docs/write-surface-closure/evidence/cycle-28/lane-b/carry.py')
c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
rows, steps, paras = c.read_pop('.', 'd8989bb:docs/write-surface-closure/population.md')
braw = c.Tree(sys.argv[1])
carry = open('docs/write-surface-closure/evidence/cycle-28/lane-b/01-carry/summary.txt',encoding='utf-8').read().split('\n沿用: ')[1].split('\n')[0].split()
n=0
for rid in carry:
    r = rows[rid]; pf = r['pos'].rsplit(':',1)[0]
    secs = sorted(set(c.SEC_RE.findall(r['basis'])))
    cells = [('cite', r['basis'], pf)] + [('sec '+s, paras[s], None) for s in secs if s in paras]
    for role, cell, ownf in cells:
        locs, other = c.cited_locations(cell, ownf, 'all')
        for cands, lo, hi in locs:
            if len(cands) < 2: continue
            res = [(cc,)+c.resolve(braw, cc, lo, hi, lenient=True) for cc in cands]
            bad = [(cc, e) for cc, x, e in res if e]
            # also check: what the 'preceding' reading would choose
            if bad:
                n+=1
                print(rid, role, f':{lo}-{hi}', 'failed candidates:', bad[:3], '| ok:', [cc for cc,x,e in res if not e])
print('total bare locs with a failed candidate among carried rows:', n)
