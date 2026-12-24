# Scratch experiment: add `_cap : @kernel.Cap` to Controller::driver and Controller::read_replica_driver,
# then insert `@kernel.Cap::mint()` at every compiler-reported call; add the kernel import where the
# compiler asks for it (main block for non-test files, a for "test" block otherwise). Usage: python3 -I gate_driver.py <tree>
import re, subprocess, sys, os
wd = sys.argv[1]; os.chdir(wd)
ansi = re.compile(r'\x1b\[[0-9;]*m')
p = 'src/runtime/controller.mbt'; s = open(p).read()
a = 'pub fn Controller::read_replica_driver(\n  self : Controller,\n)'
assert a in s; s = s.replace(a, 'pub fn Controller::read_replica_driver(\n  self : Controller,\n  _cap : @kernel.Cap,\n)', 1)
a = 'pub fn Controller::driver(self : Controller) -> &@driver.DatabaseDriver {'
assert a in s; s = s.replace(a, 'pub fn Controller::driver(\n  self : Controller,\n  _cap : @kernel.Cap,\n) -> &@driver.DatabaseDriver {', 1)
open(p, 'w').write(s)
call = re.compile(r'\.(driver|read_replica_driver)\(')
edits = []; total = 0
for it in range(1, 30):
    r = subprocess.run(['moon', 'check', '--target', 'native'], capture_output=True, text=True)
    o = ansi.sub('', r.stdout + r.stderr)
    blocks = [b for b in re.split(r'(?m)^(?=Error: \[|Warning: \[)', o) if b.startswith('Error: [')]
    if not blocks: print(f'iter {it}: 0 errors; {total} sites'); break
    byfile = {}; need = set()
    for b in blocks:
        m = re.search(r'╭─\[ (\S+?):(\d+):(\d+) \]', b)
        if not m: continue
        if 'package kernel is not imported' in b or 'kernel' in b and 'not imported' in b: need.add(m.group(1))
        byfile.setdefault(m.group(1), []).append((int(m.group(2)), int(m.group(3))))
    if need:
        for f in need:
            mp = os.path.join(os.path.dirname(f), 'moon.pkg'); t = open(mp).read()
            test = f.endswith('_test.mbt') or f.endswith('_wbtest.mbt') or f.endswith('.mbt.md')
            if test and 'internal/kernel' in t: continue
            if not test:
                # move/add kernel to main import block
                t = t.replace('  "fluxionlab/axiom/internal/kernel",\n', '')
                i = t.index('import {') + len('import {\n'); t = t[:i] + '  "fluxionlab/axiom/internal/kernel",\n' + t[i:]
                edits.append(mp + ': kernel in main import')
            else:
                t += '\nimport {\n  "fluxionlab/axiom/internal/kernel",\n} for "test"\n'; edits.append(mp + ': kernel for test')
            open(mp, 'w').write(t)
        continue
    n = 0
    for f, lcs in byfile.items():
        L = open(f).read().split('\n')
        for l, c in sorted(set(lcs), reverse=True):
            for k in range(l - 1, min(l + 3, len(L))):
                st = max(0, c - 2) if k == l - 1 else 0
                m = call.search(L[k], st)
                if m:
                    rest = L[k][m.end():]
                    if rest.startswith('@kernel.Cap::mint()'): break
                    L[k] = L[k][:m.end()] + '@kernel.Cap::mint()' + ('' if rest.startswith(')') else ', ') + rest; n += 1; break
        open(f, 'w').write('\n'.join(L))
    total += n; print(f'iter {it}: {len(blocks)} errors, patched {n}')
    if n == 0: print(o[:2500]); break
print('moon.pkg edits:', edits)
