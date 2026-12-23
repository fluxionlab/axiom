#!/usr/bin/env python3
# After evidence/cycle-54/lane-c-a2/cited_decls.py; the rows are those of a generator input, so a batch already adjudicated can be listed.
# Lists the declarations that the bases of a batch cite, and says for each whether its text is the same on another commit.
# A position is read as positions.py reads it. In a .mbt file it stands for the `///|` block that holds it, in a .mbti file for its line;
# the other commit is searched for a block (line) with the same text, wherever it is.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-55/lane-a/cited_decls.py docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-a1.py OTHER_COMMIT
import re, subprocess, sys
ROOT = 'docs/write-surface-closure/'
source, other = sys.argv[1:3]
ids = set(re.findall(r"^    '((?:TR|HX|SC|OV|AD|SW|SN)-[0-9]+)': \(", open(source, encoding='utf-8').read(), re.M))
batch = source.rsplit('/', 1)[-1]
MARK = re.compile('裁定：第 [0-9]+ 圈，位置取自 ([0-9a-f]{7})')
cache = {}
def text(rev, path):
    if (rev, path) not in cache:
        r = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True)
        cache[rev, path] = r.stdout if r.returncode == 0 else ''
    return cache[rev, path]
def blocks(rev, path):
    ls = text(rev, path).split('\n')
    if path.endswith('.mbti'):
        return [(i + 1, i + 1, l) for i, l in enumerate(ls)]
    starts = [i for i, l in enumerate(ls) if l.startswith('///|')] + [len(ls)]
    return [(a + 1, b, '\n'.join(ls[a:b]).rstrip()) for a, b in zip(starts, starts[1:])]
cited = {}
seen = set()
for l in open(ROOT + 'population.md', encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d+) \|', l)
    mark = (list(MARK.finditer(l)) or [None])[-1] if m and m.group(1) in ids else None
    if not mark:
        continue
    seen.add(m.group(1))
    rev = mark.group(1)
    last = None
    for q in re.finditer(r'`((?:src)/[^`:]+)(?::(\d+))?`|`:(\d+)`', l[mark.start():]):
        last = q.group(1) or last
        k = q.group(2) or q.group(3)
        if k:
            b = next(b for b in blocks(rev, last) if b[0] <= int(k) <= b[1])
            cited.setdefault((last, b[0], b[1], b[2], rev), set()).add(m.group(1))
changed = 0
for (path, a, b, t, rev), rows in sorted(cited.items()):
    same = any(x[2] == t for x in blocks(other, path))
    changed += not same
    head = next((s for s in t.split('\n') if s and not s.startswith('///')), '')
    print(f"{'same' if same else 'CHANGED'}\t{path}:{a}-{b}\t{head.strip()[:110]}\t{','.join(sorted(rows))}")
print(f'# batch {batch}: rows {len(ids)}, adjudicated {len(seen)}, declarations cited {len(cited)}, text not found on {other}: {changed}')
