#!/usr/bin/env bash
# population.md and population-additions.md of the worktree, or of the commit NEW, against BASE: exactly the rows named after them differ, only in
# the basis; prints for each what is taken out and what is put in. Then the positions of those rows on src/ of 3292a25a (positions.py): no error.
# usage (repository root): check.sh BASE NEW|WORKTREE ROW...
set -uo pipefail
python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py > "${TMPDIR:-/tmp}/check-positions.$$"
python3 -B - "${TMPDIR:-/tmp}/check-positions.$$" "$@" <<'P'
import difflib, re, subprocess, sys
pos, base, new, want = sys.argv[1], sys.argv[2], sys.argv[3], set(sys.argv[4:])
bad, changed = 0, set()
def err(*a):
    global bad
    bad += 1; print('ERROR', *a)
def text(ref, f):
    f = 'docs/write-surface-closure/' + f
    return open(f, encoding='utf-8').read() if ref == 'WORKTREE' else subprocess.run(['git', 'show', f'{ref}:{f}'], capture_output=True, text=True, check=True).stdout
for f in ('population.md', 'population-additions.md'):
    a, b = text(base, f).split('\n'), text(new, f).split('\n')
    if len(a) != len(b): err(f, 'number of lines'); continue
    for x, y in zip(a, b):
        if x == y: continue
        m = re.match(r'\| ([A-Z]+-\d+) \|', y)
        if not m: err(f, 'a line that is no row:', y[:80]); continue
        r = m[1]; changed.add(r)
        p, q = x.split(' | '), y.split(' | ')
        if p[:6] != q[:6]: err(r, 'changed outside the basis')
        cut = lambda s: re.split(r'(?<=[。；])', s)
        p, q = cut(x), cut(y)
        print('##', r)
        for o, i, j, k, l in difflib.SequenceMatcher(None, p, q, autojunk=False).get_opcodes():
            if o != 'equal': print('  -', ''.join(p[i:j])); print('  +', ''.join(q[k:l]))
if changed != want: err('rows changed:', sorted(changed ^ want))
blocks = [x for x in open(pos, encoding='utf-8').read().split('## ') if x.split(' ')[0] in want]
n = sum(l.startswith('src/') for x in blocks for l in x.split('\n'))
if len(blocks) != len(want): err('rows with positions', len(blocks))
for x in blocks:
    if '\tERROR' in x: err(x.split('\n')[0], 'names no code')
print(f'rows {len(changed)}; positions {n}; errors {bad}')
sys.exit(bad > 0)
P
rc=$?; rm -f "${TMPDIR:-/tmp}/check-positions.$$"; exit $rc
