# Staleness check for line-addressed derivation tables (review c36).
# Usage: python3 stale_check.py [--at K] <table.tsv> <rev> [<rev> ...]
# Starting at column K (default 0) the table gives a declaration either as
# three columns `file, line, name` (evidence/cycle-6/derive/sink-encl.tsv,
# K=0) or as two columns `file:line, name` (all-edges2.tsv: callee at K=0,
# caller at K=2). A row resolves on <rev> when the recorded line of that file
# on <rev> contains the last `::` segment of the name. Distinct declarations
# are counted once. Prints per-rev counts; exits 1 when any fails on any rev.
import re, subprocess, sys

args = sys.argv[1:]
at = 0
if args[:1] == ['--at']:
    at, args = int(args[1]), args[2:]
table, revs = args[0], args[1:]

def decl(cols):
    m = re.fullmatch(r'(.+):(\d+)', cols[at])
    if m:
        f, ln, name = m.group(1), m.group(2), cols[at + 1]
    else:
        f, ln, name = cols[at], cols[at + 1], cols[at + 2]
    return (f, ln, name.split('::')[-1].strip())

rows = [list(t) for t in sorted({decl(l.rstrip('\n').split('\t'))
                                  for l in open(table, encoding='utf-8') if l.strip()})]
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
