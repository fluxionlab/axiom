#!/usr/bin/env python3
# The rows of population.md that differ between two versions of it: id, former class, class now, whether the former basis is kept in front.
# With a list of ids, exit 1 when a row outside the list changed, or one of the list did not: a row locked before cannot change through AGAIN
# (classified.d/) unseen, and what AGAIN says of a row defined in a file that sorts later, which the loader drops, does not go missing unseen.
# usage (repository root): python3 -I changed_rows.py <commit> <commit | WORKTREE> [ID,ID,...]
import re, subprocess, sys
P = 'docs/write-surface-closure/population.md'


def rows(rev):
    t = open(P, encoding='utf-8').read() if rev == 'WORKTREE' else subprocess.run(['git', 'show', f'{rev}:{P}'], capture_output=True, text=True, check=True).stdout
    r = {}
    for l in t.split('\n'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ \|', l):
            c = [x.strip() for x in re.split(r'(?<!\\)\|', l)[1:-1]]
            r.setdefault(c[0], []).append(c)
    return r


a, b = rows(sys.argv[1]), rows(sys.argv[2])
allowed = set(sys.argv[3].split(',')) if len(sys.argv) > 3 else None
bad = 0
for k in sorted(set(a) | set(b)):
    if a.get(k) == b.get(k):
        continue
    out = allowed is not None and k not in allowed
    bad += out
    if k not in a or k not in b:
        print(k, 'added' if k in b else 'gone', sep='\t'); continue
    x, y = a[k][0], b[k][0]
    print(k, x[5][:30] or '-', y[5][:30], 'basis kept' if y[6].startswith(x[6]) else 'BASIS REPLACED', 'NOT DISPATCHED' if out else '', sep='\t')
same = sorted(k for k in allowed or () if a.get(k) == b.get(k))
print(f'# rows compared {len(set(a) | set(b))}, not dispatched {bad}, dispatched but not changed {len(same)}: {" ".join(same)}')
sys.exit(bad > 0 or len(same) > 0)
