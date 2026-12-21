# acceptor's independent expectation of the carry verdicts on d8989bb (not using carry.py)
import re, sys
P = open('docs/write-surface-closure/population.md', encoding='utf-8').read()
L = P.split('\n')
CH0 = {'src/runtime/controller.mbt': [(1045, 1084)], 'src/runtime/pkg.generated.mbti': [(356, 362)],
      'src/pkg.generated.mbti': [(218, 218)], 'src/facade.mbt': [(159, 159)]}
import json, os
CH = {k: list(v) for k, v in CH0.items()}
for k, v in json.loads(os.environ.get('EXTRA','{}')).items(): CH.setdefault(k, []).extend(tuple(x) for x in v)
def hit(f, a, b):
    return any(a <= y and b >= x for x, y in CH.get(f, []))
rows, steps = {}, {}
for l in L:
    m = re.match(r'^\| ([A-Z]{2}-\d{3}) \|', l)
    if m:
        c = [x.strip() for x in l.split('|')]; rows[c[1]] = c; continue
    m = re.match(r'^\| `([A-Z]{2}-\d{3})` \|', l)
    if m:
        c = [x.strip() for x in l.split('|')]; steps[m.group(1)] = c[6]
sec = P[P.index('### (viii)'):]; sec = sec[:sec.index('\n### ', 1)]
paras = dict(re.findall(r'\*\*(\(viii\)-\d+)(.*?)(?=\n\*\*\(viii\)-\d+|\Z)', sec, re.S))
def locs(text, own):
    out = []; last = None
    toks = re.findall(r'`([^`]*)`', text)
    for t in toks:
        m = re.match(r'^(src/[^ :]+):(\d+)$', t)
        if m: last = m.group(1); out.append((m.group(1), int(m.group(2)))); continue
        m = re.match(r'^:(\d+)$', t)
        if m:
            for f in {last, own} - {None}: out.append((f, int(m.group(1))))
    # ranges: treat `a`–`:b` by also adding every line between, cheaply via pairs
    for m in re.finditer(r'`(src/[^ :`]+):(\d+)`–`(?:src/[^ :`]+)?:(\d+)`', text):
        out.append((m.group(1), (int(m.group(2)), int(m.group(3)))))
    return out
def ids(text):
    o = []
    for m in re.finditer(r'(?<![A-Za-z])([A-Z]{2})-(\d{3})(?:\s*[–-]\s*(?:([A-Z]{2})-)?(\d{3}))?', text):
        p, a = m.group(1), int(m.group(2))
        if m.group(4) and (m.group(3) in (None, p)): o += [f'{p}-{n:03d}' for n in range(a, int(m.group(4)) + 1)]
        else: o.append(f'{p}-{a:03d}')
    return o
exp = {}; why = {}
for rid, c in rows.items():
    basis = '|'.join(c[7:-1]); own = c[4].strip('`'); of, ol = own.rsplit(':', 1)
    r = []
    if c[6] == '未归类': r.append('noadj')
    elif steps[rid] != '不再裁定': r.append('premise')
    if hit(of, int(ol), int(ol)): r.append('own')
    texts = [basis] + [paras[s] for s in set(re.findall(r'\(viii\)-\d+', basis)) if s in paras]
    for t in texts:
        for f, x in locs(t, of if t is basis else None):
            a, b = (x, x) if isinstance(x, int) else x
            if hit(f, a, b): r.append(f'cite {f}:{a}')
    for i in ids(basis):
        if i in rows and i != rid:
            f, n = rows[i][4].strip('`').rsplit(':', 1)
            if hit(f, int(n), int(n)): r.append('row ' + i)
    exp[rid] = '沿用' if not r else '重裁'; why[rid] = sorted(set(r))
tool = {}
for l in open(sys.argv[1], encoding='utf-8').read().split('\n')[1:]:
    if l: c = l.split('\t'); tool[c[0]] = (c[1], c[2])
import collections
print('rows', len(rows), 'expected', collections.Counter(exp.values()), 'tool', collections.Counter(v[0] for v in tool.values()))
for rid in rows:
    if exp[rid] != tool[rid][0]:
        print('MISMATCH', rid, 'expected', exp[rid], why[rid], '| tool', tool[rid][0], tool[rid][1][:300])
