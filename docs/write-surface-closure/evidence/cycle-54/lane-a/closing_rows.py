#!/usr/bin/env python3
# Contract 1 B (2)(3) on every row of population.md and population-additions.md whose disposition is 删除, 改为私有 or 加闸, read from the
# .mbti files of the checked-out tree, and the state of the premise rows of contract 1 B (3a) for the rows with disposition 保留.
# Every row is printed; the verdict is counted for the rows that land in M-04 or earlier. A 删除 row of decision D-06 lands in
# M-05 step (11) or in M-06: its state is printed (gone / present) and not counted.
# A 加闸 row whose symbol is no longer public is closed when population-additions.md has a row for the removal (「…（删去）」) and the function is still
# there without `pub`: nobody outside the package can call it. It is printed as `ok (private)`.
# A method with disposition 改为私有 is asked in the source too: no declaration of it that is left is public.
# One-off evidence tool. usage (repository root): python3 -B closing_rows.py
import collections, glob, re, sys
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
sys.path.insert(0, D)
import disposition as dp
W, A = 'docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md'
design = open('docs/write-surface-closure/write-surface-closure.md', encoding='utf-8').read()
rows = dp.parse_population(W)
H = dp.parse_appendix(W)
dec = {}
for label, d, disp, text, hits in dp.named_sets(design, rows):
    for t, ids in hits:
        for i in ids:
            dec.setdefault(i, set()).add(d)
todo = [(r['id'], r['sym'], H[r['id']][2], H[r['id']][5], r) for r in rows]
for l in open(A, encoding='utf-8'):
    if re.match(r'^\| HX-\d+ \|', l):
        x = dp.split_row(l.rstrip('\n'))
        m = re.search(r'处置：(删除|改为私有|加闸)', x[5])
        if m:
            todo.append((x[0], x[2].strip('`'), m.group(1), '附加文件', dict(cls=x[5])))
GONE = set(re.findall(r'^\| HX-\d+ \|[^|]*\| `([^`]+)`（删去） \|', open(A, encoding='utf-8').read(), re.M))
MBTI = ['src/pkg.generated.mbti'] + sorted(glob.glob('src/*/pkg.generated.mbti'))
text = {f: open(f, encoding='utf-8').read().split('\n') for f in MBTI}


def lines_of(sym):
    sym = re.sub(r'^定属主位置（(.*)）$', r'\1', sym)
    if '.' in sym and '::' not in sym:
        ty, fd = sym.split('.')
        out, inside = [], False
        for f in MBTI:
            for i, t in enumerate(text[f]):
                if re.match(r'^pub(\([a-z]+\))? struct ' + ty + r'\b', t):
                    inside = True
                elif t.startswith('}'):
                    inside = False
                elif inside and re.match(r'^\s+(mut )?' + fd + ' : ', t):
                    out.append((f, i + 1, t))
        return out
    if sym.startswith('trait '):
        ty, m = sym[6:].split('::')
        out, inside = [], False
        for f in MBTI:
            for i, t in enumerate(text[f]):
                if re.match(r'^pub(\([a-z]+\))? trait ' + ty + r'\b', t):
                    inside = True
                elif t.startswith('}'):
                    inside = False
                elif inside and re.match(r'^\s+(async )?fn ' + m + r'\(', t):
                    out.append((f, i + 1, t))
        return out
    return [(f, i + 1, t) for f in MBTI for i, t in enumerate(text[f]) if re.search(r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(sym) + r'\(', t)]


def private(sym):
    src = [l for f in glob.glob('src/**/*.mbt', recursive=True) if not re.search(r'_w?b?test\.mbt$', f) for l in open(f, encoding='utf-8')]
    hits = [l for l in src if re.match(r'^(pub(\([a-z]+\))? )?(async )?fn(\[[^\]]*\])? ' + re.escape(sym) + r'\(', l)]
    # a method: only the package of its type can define it
    return '::' in sym and bool(hits), any(l.startswith('pub') for l in hits)


n, state = collections.Counter(), {}
for i, sym, disp, step, r in todo:
    if disp not in ('删除', '改为私有', '加闸'):
        continue
    hits = lines_of(sym)
    ok = (bool(hits) and all('@kernel.Cap' in t for _, _, t in hits)) if disp == '加闸' else not hits
    there, public = private(sym)
    made_private = not hits and there and not public and (disp == '改为私有' or disp == '加闸' and sym in GONE)
    ok = made_private or ok and not (disp == '改为私有' and there and public)
    later = disp == '删除' and ('D-06' in dec.get(i, ()) or '设计 D-06 删除' in r.get('basis', ''))   # HX-061: its type goes, D-06 does not name it
    state[i] = ok
    v = ('gone' if ok else 'present') + ' (D-06, not counted)' if later else 'ok (private)' if made_private else 'ok' if ok else 'FAIL'
    n[(disp, v)] += 1
    print('\t'.join([i, sym, disp, step, v, ' '.join(f'{f}:{k}' for f, k, _ in hits) or '-']))
for k, v in sorted(n.items()):
    print('#', *k, v)
print('## contract 1 B (3a): rows with disposition 保留 and the closing rows among their premises')
for i, sym, disp, step, r in todo:
    if disp != '保留':
        continue
    prem = []
    for a, b, e in re.findall(r'([A-Z]{2})-(\d{3})(?:–\1-(\d{3}))?', r['cls']):
        prem += [f'{a}-{k:03d}' for k in range(int(b), int(e or b) + 1)]
    closing = [p for p in prem if p in state]
    here = lines_of(sym)
    gated = any('@kernel.Cap' in t for _, _, t in here)
    print(f"{i}\t{sym}\t{step}\tsymbol {'present' if here else 'absent'}{', gated' if gated else ''}\tpremise rows {len(prem)}, closing {len(closing)}, not closed yet: {' '.join(p for p in closing if not state[p]) or 'none'}; other: {' '.join(p for p in prem if p not in state) or 'none'}")
sys.exit(any(k[1] == 'FAIL' for k in n))
