# From allocate_reserved_range_in_tx on: every function of src/computations that is given the context, and each line that uses it. One-off, read by a person.
# usage (repository root): python3 -B ctx-uses.py
import glob, re
fn = {}
for f in sorted(glob.glob('src/computations/*.mbt')):
    if 'test.mbt' in f: continue
    cur = None
    for i, l in enumerate(open(f, encoding='utf-8').read().split('\n'), 1):
        if l.startswith('///|'): cur = None
        m = re.match(r'^(?:pub )?(?:async )?fn(?:\[[^\]]*\])? ([\w:]+)', l)
        if m: cur = m[1]; fn[cur] = (f, i, [])
        if cur: fn[cur][2].append((i, l))
seen, todo = [], ['allocate_reserved_range_in_tx']
while todo:
    n = todo.pop(0)
    if n in seen: continue
    seen.append(n); f, i, body = fn[n]
    print(n, f'{f}:{i}')
    for k, l in body:
        if re.search(r'\bctx\b', l): print('   ', k, l.strip())
    for m in re.finditer(r'\b([a-z_]\w*)\(([^()]*)', '\n'.join(l for _, l in body)):
        if m[1] in fn and re.search(r'\bctx\b', m[2]): todo.append(m[1])
