# One-off (acceptor, cycle 38 lane B): for every site whose judgement the chain carried from 0a81e35 (storage sites of
# appendix A.2, S4, S5, rebinding), is the enclosing declaration on the step tree textually the same as on 0a81e35 after
# the chain's own normalisation (poslib.norm: capability parameters and mints removed, whitespace removed)? A site in
# an unchanged declaration keeps the facts its judgement read (the SQL text, the receiver); a changed one is listed.
# usage: python3 -I judged_decls.py <lane dir> <old tree root> <new tree root> <chain-step tables dir>
import os, sys
lane, old, new, tabs = sys.argv[1:5]
sys.path.insert(0, os.path.join(lane, 'chain')); sys.path.insert(0, os.path.join(lane, '..', '..', 'cycle-6', 'derive'))
os.environ.setdefault('ARCH_DERIVE', os.path.join(lane, '..', '..', 'cycle-6', 'derive'))
import poslib
To, Tn = poslib.Tree(old), poslib.Tree(new)
def body(T, p, ln):
    d, nxt = T.enclosing(p, ln)
    L = T.lines(p)
    end = (nxt - 1) if nxt else len(L)
    return d, ''.join(poslib.norm(x) for x in L[d[0] - 1:end])
pm = poslib.PosMap(old, new)
for tab in ('storage-sites', 'sites-s4', 'sites-s5', 'rebind-sites'):
    same = diff = 0
    for l in open(os.path.join(tabs, tab + '.tsv'), encoding='utf-8'):
        if not l.strip(): continue
        c = l.rstrip('\n').split('\t'); p, n = c[0].split(':')[:2]; n = int(n)
        dn, bn = body(Tn, p, n)
        cand = [d for d in To.decls(p) if (d[1], d[3]) == (dn[1], dn[3])]
        bo = body(To, p, cand[0][0])[1] if cand else None
        if bo == bn: same += 1
        else:
            diff += 1; print(f'CHANGED\t{tab}\t{p}:{n}\t{dn[1]}\t{c[-1][:40]}')
    print(f'{tab}: sites {same + diff}, enclosing declaration unchanged {same}, changed {diff}')
