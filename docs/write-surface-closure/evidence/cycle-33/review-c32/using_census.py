#!/usr/bin/env python3
"""Review c32 census (N-48): names imported by `using` blocks / fnalias in non-test source, and every unqualified
call to them in the importing package's non-test files; the enclosing declaration; whether the edge table has the call;
whether the callee is a population row. Run from a tree whose src/ is 0a81e35 and docs/ is the commit under review."""
import re, subprocess, glob, os
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
POP = open('docs/write-surface-closure/population.md', encoding='utf-8').read()
EDGES = open(f'{D}/all-edges2.tsv', encoding='utf-8').read()
files = [f for f in glob.glob('src/**/*.mbt', recursive=True) if not re.search(r'_(wb)?test\.mbt$', f)]
imports = {}   # package dir -> {name: (file, line)}
blocks = {}    # file -> list of (start, end)
for f in files:
    L = open(f, encoding='utf-8').read().split('\n')
    i = 0
    while i < len(L):
        m = re.match(r'^\s*(pub\s+)?using\s+@(\w+)\s*\{', L[i])
        if m:
            j = i
            while not L[j].strip().startswith('}'): j += 1
            blocks.setdefault(f, []).append((i + 1, j + 1))
            body = ' '.join(L[i + 1:j])
            body = re.sub(r'//.*', '', body)
            for item in body.split(','):
                item = item.strip()
                if not item or re.match(r'^(type|trait)\b', item): continue
                nm = re.split(r'\s+as\s+', item)[-1].strip()
                if re.match(r'^[a-z_][A-Za-z0-9_]*$', nm):
                    imports.setdefault(os.path.dirname(f), {})[nm] = (f, i + 1)
            i = j
        m2 = re.match(r'^\s*(pub\s+)?fnalias\s+(.*)', L[i])
        if m2:
            print('fnalias:', f, i + 1, L[i])
        i += 1
total = 0
for pkg, names in sorted(imports.items()):
    pfiles = [f for f in files if os.path.dirname(f) == pkg]
    print(f'# package {pkg}: {len(names)} function names imported by using; non-test files: {", ".join(sorted(pfiles))}')
    for f in sorted(pfiles):
        L = open(f, encoding='utf-8').read().split('\n')
        inblk = set()
        for s, e in blocks.get(f, []): inblk |= set(range(s, e + 1))
        for n, line in enumerate(L, 1):
            if n in inblk or line.lstrip().startswith('//') or line.lstrip().startswith('///'): continue
            for nm in names:
                for mm in re.finditer(r'(?<![A-Za-z0-9_.@:])' + nm + r'\(', line):
                    if re.search(r'\bfn\s+(\w+::)?' + nm + r'\(', line): continue
                    total += 1
                    enc = ''
                    for k in range(n, 0, -1):
                        if re.match(r'^(pub\s+)?(async\s+)?fn\s', L[k - 1]): enc = f'{k}: {L[k-1].strip()[:80]}'; break
                    edge = EDGES.count(f'{f}:{n}:')
                    rows = len(re.findall(r'^\| [A-Z]{2}-\d+ \| [^|]+ \| `' + nm + r'` \|', POP, re.M))
                    print(f'{f}:{n} calls {nm} | enclosing {enc} | edges at this call site: {edge} | population rows whose symbol is `{nm}`: {rows}')
print('unqualified calls found:', total)
