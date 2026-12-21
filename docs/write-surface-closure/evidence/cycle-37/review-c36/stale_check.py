# Staleness check for line-addressed derivation tables (review c36).
# Usage: python3 stale_check.py <table.tsv> <rev> [<rev> ...]
# The table's first three columns are file, line, declaration name (as in
# evidence/cycle-6/derive/sink-encl.tsv). A row resolves on <rev> when the
# recorded line of that file on <rev> contains the last `::` segment of the
# name. Prints per-rev counts and exits 1 when any row fails on any rev.
import subprocess, sys

table, revs = sys.argv[1], sys.argv[2:]
rows = [l.rstrip('\n').split('\t') for l in open(table, encoding='utf-8') if l.strip()]
cache = {}

def lines(rev, path):
    k = (rev, path)
    if k not in cache:
        out = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True)
        cache[k] = out.stdout.split('\n') if out.returncode == 0 else []
    return cache[k]

bad = 0
for rev in revs:
    fails = []
    for r in rows:
        f, ln, name = r[0], int(r[1]), r[2]
        src = lines(rev, f)
        if not (ln <= len(src) and name.split('::')[-1] in src[ln - 1]):
            fails.append(f'{f}:{ln} {name}')
    print(f'{rev}\trows={len(rows)}\tresolve={len(rows) - len(fails)}\tstale={len(fails)}')
    for x in fails:
        print(f'  stale\t{x}')
    bad += len(fails)
sys.exit(1 if bad else 0)
