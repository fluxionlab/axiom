#!/usr/bin/env python3
# For the five rows of 8efac751 whose class HX-114 and HX-115 rest on: did a declaration their basis names by position change up to
# b6663a91 (comments aside)? The last line is a control that did change. usage (repository root): cited_since.py
import re, subprocess
A, B = '8efac751', 'b6663a91'
def show(rev, f): return subprocess.run(['git', 'show', f'{rev}:{f}'], capture_output=True, text=True, check=True).stdout.split('\n')
def block(ls, n):
    i, j = n - 1, n
    while i > 0 and not ls[i].startswith('///|'): i -= 1
    while j < len(ls) and not ls[j].startswith('///|'): j += 1
    return '\n'.join(l for l in ls[i:j] if not l.strip().startswith('//')).strip()
def blocks(ls): return {block(ls, i + 2) for i, l in enumerate(ls) if l.startswith('///|') and i + 2 <= len(ls)}
def changed(f, n):
    a, b = show(A, f), show(B, f)
    return a[n - 1] not in b if f.endswith('.mbti') else block(a, n) not in blocks(b)
pop = open('docs/write-surface-closure/population.md', encoding='utf-8').read().split('\n')
for r in ('TR-086', 'TR-087', 'TR-095', 'TR-096', 'TR-097'):
    basis, f, n, ch = next(l for l in pop if l.startswith(f'| {r} ')).split(' | ')[-1], None, 0, []
    for m in re.finditer(r'`(src/[\w/.]+)?:(\d+)', basis):
        f, n = m[1] or f, n + 1
        if changed(f, int(m[2])): ch.append(f'{f}:{m[2]}')
    print(r, 'positions', n, 'in a changed declaration', ch or 0)
f = 'src/migration/computation_writes.mbt'
print('control rebuilt_computation_owner', 'changed' if changed(f, next(i for i, l in enumerate(show(A, f), 1) if 'fn rebuilt_computation_owner' in l)) else 'same')
