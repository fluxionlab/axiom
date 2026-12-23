#!/usr/bin/env python3
# Rows that are classed 由声明驱动的框架写 and speak of the rule of D-19 or cite appendix F, but do not name P2 (contract 1 C, D-19 rows).
# lane-d-u2-acceptor/scan.py skips every row that cites appendix F, so it cannot see these. The rows of the three lanes are merged as there.
# Read only. usage: python3 -B scan_p2.py <lane-b rev> <lane-c rev> <lane-d rev>
import re, subprocess, sys
g = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
def rows(r, f): return {m[1]: l for l in g('show', f'{r}:docs/write-surface-closure/{f}').split('\n') if (m := re.match(r'\| ([A-Z]{2}-\d+) \|', l))}
b, c, d = sys.argv[1:]
res = {}
for f in ('population.md', 'population-additions.md'):
    m = rows(d, f)
    for br in (b, c):
        base = rows(g('merge-base', d, br).strip(), f)
        m.update({k: l for k, l in rows(br, f).items() if l != base.get(k)})
    res.update(m)
out = {'names the rule, cites appendix F, no P2': [], 'names the rule, neither': [], 'cites appendix F only, no P2': []}
for k, l in res.items():
    t = l[l.rfind('裁定：第'):] if '裁定：第' in l else l
    if '| 由声明驱动的框架写 |' not in l or re.search(r'\bP2\b|p2-probes', t): continue
    rule, f = 'authorize_computation_write' in t, '附录 F' in t
    if rule or f:
        out['names the rule, cites appendix F, no P2' if rule and f else 'names the rule, neither' if rule else 'cites appendix F only, no P2'].append(k + ('*' if '步 A3；' in t else ''))
print('# rows', len(res), '; * = batch A3')
for k, v in out.items():
    print(f'# {k}: {len(v)}, of A3 {sum(x[-1] == "*" for x in v)}'); print(' '.join(x for x in v if x[-1] != '*'))
