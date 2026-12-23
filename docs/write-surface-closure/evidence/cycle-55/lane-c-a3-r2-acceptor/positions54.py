#!/usr/bin/env python3
# HX-232 to HX-285: the line of the interface file names the symbol or its impl, the first line of the definition is the function, the last its closing brace.
# usage (repository root, src/ of M4): python3 -B positions54.py
import re
a = open('docs/write-surface-closure/population-additions.md', encoding='utf-8').read(); bad = n = 0
L = lambda f: open(f, encoding='utf-8').read().split('\n')
for i in range(232, 286):
    c = re.search(rf'^\| HX-{i} \|.*$', a, re.M)[0].split('|')
    sym = re.search(r'`([^`]+)`', c[3])[1]; name = re.split(r'::\s*', sym)[-1].strip(); owner = re.findall(r'(\w+)\s*::', sym)[-1]
    pos = re.findall(r'`(src/[^`:]+):(\d+)`(?:–`:(\d+)`)?', c[4]); ok = bool(pos)
    for f, x, y in pos:
        t = L(f)[int(x) - 1]
        if f.endswith('.mbti'): ok &= owner in t and (name in t or sym.startswith('impl'))
        else: ok &= name + '(' in t and owner in t and y != '' and L(f)[int(y) - 1].startswith('}') and not any(z.startswith('}') for z in L(f)[int(x) - 1:int(y) - 1])
    n += 1; bad += not ok
    if not ok: print(i, sym, pos)
print('rows', n, 'errors', bad)
