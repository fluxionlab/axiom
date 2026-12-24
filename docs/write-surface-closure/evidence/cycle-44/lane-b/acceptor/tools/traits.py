# Acceptor (cycle 44 lane B), one-off: trait methods, their non-test implementations (incl. trait default impls),
# and the non-test call sites of each method name. Run from the root of a checkout.
# usage: python3 -I traits.py <derive-dir with all-edges2.tsv, sink-encl.tsv> <mode: impls|sites>
import sys, re, subprocess, os, collections
sys.path.insert(0, os.path.join(os.getcwd(), 'docs/write-surface-closure/evidence/cycle-6/derive'))
import wsc_pop
def git_grep(pat):
    out = subprocess.run(['git', 'grep', '-nE', pat, '--', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt'],
                         capture_output=True, text=True).stdout
    for l in filter(None, out.split('\n')):
        p, n, t = l.split(':', 2); yield p, int(n), t
traits = {}   # trait -> (path, line, end, [methods])
for p, n, t in git_grep(r'^pub(\([a-z]+\))? trait [A-Z]\w*|^trait [A-Z]\w*|^priv trait [A-Z]\w*'):
    name = re.search(r'trait (\w+)', t).group(1)
    L = open(p, encoding='utf-8').read().split('\n')
    ms = []; i = n
    while not L[i].startswith('}'):
        m = re.match(r'^\s+(async )?fn (\w+)\(', L[i])
        if m: ms.append(m.group(2))
        i += 1
    traits[name] = (p, n, i + 1, ms)
meth_traits = collections.defaultdict(set)
for tr, (_, _, _, ms) in traits.items():
    for m in ms: meth_traits[m].add(tr)
impls = collections.defaultdict(list)   # method -> [(trait, key, header)]
IMPL = re.compile(r'^(pub )?impl(\[[^\]]*\])? (@\w+\.)?(\w+)(\[[^\]]*\])?( for [^ ]+(\[[^\]]*\])?)? with (async )?(fn )?(\w+)')
for p, n, t in git_grep(r'^(pub )?impl'):
    m = IMPL.match(t)
    if not m: continue
    tr, meth = m.group(4), m.group(10)
    if tr in traits and meth in traits[tr][3]:
        impls[meth].append((tr, f'{p}:{n}', t.strip()[:110]))
mode = sys.argv[2]
if mode == 'traits':
    for tr, (p, n, e, ms) in traits.items(): print(f'{tr}\t{p}:{n}-{e}\t{",".join(ms)}')
elif mode == 'impls':
    for meth in sorted(impls):
        for tr, k, h in impls[meth]: print(f'{meth}\t{tr}\t{k}\t{h}')
elif mode == 'sites':
    # every non-test line calling .m( or ::m( for a trait method name m; definition lines and trait bodies dropped
    names = sorted(meth_traits)
    pat = r'(\.|::)(' + '|'.join(names) + r')\('
    for p, n, t in git_grep(pat):
        if any(p == tp and tn <= n <= te for tp, tn, te, _ in traits.values()): continue
        for mm in re.finditer(pat, t):
            m = mm.group(2)
            pre = t[:mm.start()]
            if re.search(r'\bfn\s+(\w+::)?$', pre) or re.match(r'^(pub )?impl', t): continue
            d = None
            for dd in wsc_pop.decls(p):
                if dd[0] <= n: d = dd
                else: break
            print(f'{m}\t{p}:{n}\t{p}:{d[0]}\t{d[1]}\t{d[3]}\t{t.strip()[:100]}')
