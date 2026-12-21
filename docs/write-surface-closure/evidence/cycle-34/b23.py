#!/usr/bin/env python3
# M-03 end: contract 1 B (2)(3) on the closed-class rows (disposition 删除 / 改为私有 / 加闸) that the carry comparison
# judged 重裁 (design contract 1 C 「里程碑末的重裁」: 判重裁的已锁定行中，关闭类按契约 1 B (2)(3) 核对), restricted to the
# rows whose disposition lands in M-03 (B (2)(3) 「在各里程碑只核对处置或前提在该里程碑落地的行」): the ERStorage write
# methods SW-001..SW-044, and D-03 / D-15 / D-16 / D-17 (i) rows. The rest are listed with the decision their appendix H
# entry names (they land at M-04).
# Also runs the same check on every other M-03-landed closed row of population.md and population-additions.md that
# the comparison judged 沿用 (superset, so the result does not depend on the verdict).
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-34/b23.py <rows.tsv of carry.py>
import glob, re, sys
P = 'docs/write-surface-closure/population.md'
A = 'docs/write-surface-closure/population-additions.md'
MBTI = sorted(glob.glob('src/*/pkg.generated.mbti') + glob.glob('src/internal/*/pkg.generated.mbti') + ['src/pkg.generated.mbti'])
text = {f: open(f, encoding='utf-8').read().split('\n') for f in MBTI}
print('# .mbti files:', len(MBTI), ' '.join(MBTI))
rows = {}
for f in (P, A):
    for l in open(f, encoding='utf-8'):
        m = re.match(r'^\| ([A-Z]{2}-\d{3}) \|', l)
        if m:
            c = l.split(' | ')
            rows[m.group(1)] = (c[2].strip('`'), c[5] if f == A else None)
H = {}
for l in open(P, encoding='utf-8'):
    m = re.match(r'^\| `([A-Z]{2}-\d{3})` \|', l)
    if m:
        c = l.strip().split(' | ')
        H[m.group(1)] = (c[2], c[3], c[5])
for rid, (sym, cls) in rows.items():
    if rid not in H and cls and '本项关闭（处置：' in cls:
        H[rid] = (re.search(r'处置：(\S+?)）', cls).group(1), '照抄归类栏（附加文件）', '不再裁定')
verdict = {}
for l in open(sys.argv[1], encoding='utf-8'):
    c = l.rstrip('\n').split('\t')
    if c[0] != 'id':
        verdict[c[0]] = c[1]
# The rows whose disposition lands in M-03: design section 7, M-03 row (the 51 of `ungated-storage-symbols`: the 44
# ERStorage write methods SW-001..SW-044, Controller.storage, driver(), read_replica_driver, with_transaction, the three
# D-16 accessors) plus the two set_blob_store deletions of D-17 (i) (checked by B (2) apart) and the D-03 accessor
# Controller::storage added at M-03 (HX-127, population-additions.md).
M03_IDS = {f'SW-{i:03d}' for i in range(1, 45)} | {'HX-053', 'HX-054', 'HX-055', 'HX-043', 'HX-116', 'HX-118', 'HX-119',
                                                  'HX-125', 'HX-126', 'HX-127'}
M03 = lambda rid, d: rid in M03_IDS
closed = sorted(r for r, d in H.items() if d[0] in ('删除', '改为私有', '加闸'))
bad = 0
def lines_with(pat):
    return [(f, i + 1, t) for f in MBTI for i, t in enumerate(text[f]) if re.search(pat, t)]
for rid in closed:
    d = H[rid]; sym = rows[rid][0]
    v = verdict.get(rid, '附加文件')
    if not M03(rid, d):
        print(f'{rid}\t{v}\t{d[0]}\t{sym}\tnot an M-03 row (decision: {d[1]}; 裁定步 {d[2]}): not checked here')
        continue
    if sym == 'Controller.storage':
        hits = lines_with(r'^\s+storage : @storage\.ERStorage$')
        hits = [h for h in hits if 'runtime/' in h[0]]
        own = [h for h in lines_with(r'^pub fn Controller::storage\(') ]
        ok = not hits and own and all('@kernel.Cap' in h[2] for h in own)
        print(f'{rid}\t{v}\t{d[0]}\t{sym}\tfield lines in runtime .mbti: {len(hits)}; accessor {own[0][0]}:{own[0][1]} has @kernel.Cap: {all("@kernel.Cap" in h[2] for h in own)}\t{"OK" if ok else "FAIL"}')
        bad += not ok; continue
    name = sym.split('::')[-1] if '::' in sym else sym
    typ = sym.split('::')[0] if '::' in sym else None
    if typ:
        pat = r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(typ) + '::' + re.escape(name) + r'\('
    else:
        pat = r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(name) + r'\('
    hits = lines_with(pat)
    # root re-exports of a free function
    reexp = lines_with(r'^pub using @\w+ \{[^}]*\b' + re.escape(name) + r'\b') if not typ else []
    if d[0] in ('删除', '改为私有'):
        ok = not hits and not reexp
        print(f'{rid}\t{v}\t{d[0]}\t{sym}\t.mbti lines: {len(hits) + len(reexp)}\t{"OK" if ok else "FAIL"}')
    else:
        ok = bool(hits) and all('@kernel.Cap' in h[2] for h in hits) and not reexp
        where = ', '.join(f'{f}:{n}' for f, n, _ in hits)
        print(f'{rid}\t{v}\t{d[0]}\t{sym}\t{where}; all with @kernel.Cap: {ok}; root re-exports {len(reexp)}\t{"OK" if ok else "FAIL"}')
    bad += not ok
print('M-03 rows checked', sum(1 for r in closed if r in M03_IDS), 'of', len(M03_IDS), '; failures', bad)
assert all(r in closed for r in M03_IDS)
