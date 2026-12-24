#!/usr/bin/env python3
# Control of the check a3.sh makes with a3_p2.py: the bases as committed, then with one row changed. usage (repository root, documents committed): python3 -B control.py > control.txt
import os, re, subprocess, sys, tempfile
D = 'docs/write-surface-closure/'; H = D + 'evidence/cycle-55/lane-c-a3-prep/'
gen = open(D + 'evidence/cycle-6/derive/classified.d/c55-a3.py', encoding='utf-8').read()
row = next(l for l in open(D + 'population-additions.md', encoding='utf-8') if l.startswith('| HX-150 '))
add = 'HX-150\t由声明驱动的框架写\t' + row[row.rfind('裁定：第'):].rstrip()[:-2] + '\n'
P2 = re.compile(r'P2 覆盖本行这些写的请求（[^）]*），[^。]*。')
def one(i, f):      # f on the text of row i only
    a = gen.index(f"    '{i}': ("); b = gen.index('),\n', a); t = f(gen[a:b]); assert t != gen[a:b]; return gen[:a] + t + gen[b:]
CASES = [('as committed', gen, add), ('TR-044: the sentence taken out', one('TR-044', lambda t: P2.sub('', t)), add), ('HX-150, in the additions: the sentence taken out', gen, P2.sub('', add)),
         ('TR-044: another kind', one('TR-044', lambda t: t.replace('请求（`InternalState`）', '请求（`Timer`）')), add), ('TR-065: a kind left out', one('TR-065', lambda t: t.replace('请求（`EntityRows`、', '请求（')), add),
         ('TR-065: what the callback can write besides, taken out', one('TR-065', lambda t: re.sub(r'借给回调的上下文另能写的（[^）]*）[^。]*。', '', t)), add),
         ('TR-044: the sentence twice', one('TR-044', lambda t: P2.sub(lambda m: m[0] * 2, t)), add)]
ok = True
with tempfile.TemporaryDirectory() as d:
    for n, (what, g, a) in enumerate(CASES):
        open(d + '/g.py', 'w', encoding='utf-8').write(g); open(d + '/a.tsv', 'w', encoding='utf-8').write(a)
        r = subprocess.run([sys.executable, '-B', H + 'a3_p2.py', d + '/g.py', d + '/a.tsv'], capture_output=True, text=True)
        print(f'== {what}: exit {r.returncode}\n{(r.stdout + r.stderr).strip()}'); ok &= r.returncode == (n > 0)
print('result:', 'the check fails in every changed case and in no other' if ok else 'NOT AS IT SHOULD BE')
sys.exit(not ok)
