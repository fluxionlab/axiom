#!/usr/bin/env python3
"""Every public position from which a value of the mapping of the kernel, or of its graph, could be had, from the interface files.
usage (repository root): python3 -I roads.py <type>...   e.g. EntityToTableMap ComputationSourceMap
A type reaches another by its public fields and the payloads of its variants. Listed: public fields of a type that reaches
one, and functions whose result, or the argument of a callback, does. A function that takes `@kernel.Cap` is marked."""
import glob, re, sys
roots = set(sys.argv[1:])
types, funcs, traits = {}, [], []
for f in sorted(glob.glob('src/**/pkg.generated.mbti', recursive=True)):
    if '/internal/' in f: continue
    cur = None
    for n, l in enumerate(open(f, encoding='utf-8'), 1):
        m = re.match(r'pub(?:\(\w+\))? (?:extern )?(struct|enum|suberror|trait) (\w+)', l)
        if m and l.rstrip().endswith('{'):
            cur = m[2]; types.setdefault(cur, []); kind = m[1]; continue
        if l.startswith('}'): cur = None; continue
        if cur and l.strip() and not l.strip().startswith('//'):
            (traits if kind == 'trait' else types[cur]).append((f, n, cur, l.strip()))
        elif re.match(r'pub (async )?fn', l): funcs.append((f, n, l.strip()))
names = lambda s: set(re.findall(r'(?<![\w.])(?:@\w+\.)?([A-Z]\w*)', s))
# The parts of the mapping are the mapping, too.
parts, todo = set(roots), list(roots)
while todo:
    for _, _, _, l in types.get(todo.pop(), []):
        for t in names(l.split(':', 1)[-1]):
            if t in types and t not in parts and re.search(r'Mapping|Endpoint|ManagedIndexSpec|ManagedConstraintSpec|ViewDepPath|ComputationNode$', t): parts.add(t); todo.append(t)
reach, grew = set(parts), True
while grew:
    grew = False
    for t, fields in types.items():
        if t not in reach and any(names(l.split(':', 1)[-1] if ' : ' in l else l) & reach for *_, l in fields): reach.add(t); grew = True
print('the mapping or the graph, and its parts:', ' '.join(sorted(parts)))
print('types that reach one by a public field:', ' '.join(sorted(reach - parts)) or 'none')
for t in sorted(reach - parts):
    for f, n, _, l in types[t]:
        if names(l) & reach: print(f'field\t{f}:{n}\t{t}.{l}')
def result_and_callbacks(sig):
    depth, i, out = 0, 0, []
    a = sig.index('(')
    for i in range(a, len(sig)):
        depth += {'(': 1, ')': -1}.get(sig[i], 0)
        if depth == 0: break
    args, res = sig[a + 1:i], sig[i + 1:]
    return res, re.findall(r'\(([^()]*(?:\([^()]*\)[^()]*)*)\) (?:async )?->', args)
for f, n, l in funcs + [(f, n, 'fn ' + c + '::' + l.removeprefix('async ').removeprefix('fn ')) for f, n, c, l in traits]:
    if '(' not in l: continue
    res, cbs = result_and_callbacks(l)
    who = re.search(r'fn(?:\[[^\]]*\])? (\w+)::', l)
    if 'Self' in names(res) and who: res += ' ' + who[1]
    given = [c for c in cbs if names(c) & reach]
    if names(res) & reach or given or (l.startswith('fn ') and names(l[l.index('('):]) & reach):
        own = who and who[1] in parts and re.search(r'\(Self[,)]', l)
        print(('with Cap' if '@kernel.Cap' in l else 'of a value one has' if own else 'WITHOUT') + f'\t{f}:{n}\t{l[:170]}')
