# Experiment (scratch copy only): close Controller.storage as a private field plus a same-named accessor that takes
# @kernel.Cap, rewrite every compiler-reported site to `.storage(@kernel.Cap::mint())`, moon fmt; then run a
# candidate reverse substitution on the changed test / .mbt.md files and compare with the base tree.
# Usage: python3 -I accform.py <base> <work>
import re, subprocess, sys, os, shutil, filecmp
base, wd = sys.argv[1], sys.argv[2]
os.chdir(wd)
ansi = re.compile(r'\x1b\[[0-9;]*m')
p = 'src/runtime/controller.mbt'; s = open(p).read()
s = s.replace('  schema : @core.Schema\n  storage : @storage.ERStorage\n  derived_guard',
              '  schema : @core.Schema\n  priv storage : @storage.ERStorage\n  derived_guard', 1)
s = s.replace('///|\n/// Returns the underlying database driver bound to this controller',
              '///|\npub fn Controller::storage(\n  self : Controller,\n  _cap : @kernel.Cap,\n) -> @storage.ERStorage {\n  self.storage\n}\n\n///|\n/// Returns the underlying database driver bound to this controller', 1)
open(p, 'w').write(s)
pat = re.compile(r'\.storage\b(?!\()')
pkg_edits = []
total = 0
for it in range(1, 30):
    rr = subprocess.run(['moon', 'check', '--target', 'native'], capture_output=True, text=True)
    o = ansi.sub('', rr.stdout + rr.stderr)
    blocks = [b for b in re.split(r'(?m)^(?=Error: \[|Warning: \[)', o) if b.startswith('Error: [')]
    if not blocks:
        print(f'iter {it}: 0 errors; {total} sites rewritten'); break
    byfile = {}
    for b in blocks:
        m = re.search(r'╭─\[ (\S+?):(\d+):(\d+) \]', b)
        if not m: continue
        if 'kernel' in b and ('not found' in b.lower() or 'unbound' in b.lower() or 'package' in b.lower()) and '4091' not in b[:20]:
            pkg_edits.append((m.group(1), b.strip().splitlines()[-2][:120]))
        byfile.setdefault(m.group(1), []).append((int(m.group(2)), int(m.group(3))))
    n = 0
    for f, lcs in byfile.items():
        L = open(f).read().split('\n')
        for l, c in sorted(set(lcs), reverse=True):
            for k in range(l - 1, min(l + 3, len(L))):
                st = c - 1 if k == l - 1 else 0
                m = pat.search(L[k], st)
                if m:
                    L[k] = L[k][:m.start()] + '.storage(@kernel.Cap::mint())' + L[k][m.end():]; n += 1; break
        open(f, 'w').write('\n'.join(L))
    total += n
    print(f'iter {it}: {len(blocks)} errors, rewrote {n}')
    if n == 0:
        print(o[:3000])
        # computations non-test needs the kernel import in its main block
        if 'computations' in o and 'kernel' in o:
            mp = 'src/computations/moon.pkg'; t = open(mp).read()
            t2 = t.replace('  "fluxionlab/axiom/runtime",\n  "moonbitlang/core/json",\n}', '  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/internal/kernel",\n  "moonbitlang/core/json",\n}', 1)
            t2 = t2.replace('  "moonbitlang/core/async",\n  "fluxionlab/axiom/internal/kernel",\n} for "test"', '  "moonbitlang/core/async",\n} for "test"', 1)
            if t2 != t:
                open(mp, 'w').write(t2); pkg_edits.append(('src/computations/moon.pkg', 'kernel moved to main import')); continue
        break
print('moon.pkg edits:', pkg_edits)
subprocess.run(['moon', 'fmt'], capture_output=True)
r = subprocess.run(['moon', 'check', '--target', 'native', '--deny-warn'], capture_output=True, text=True)
print('check --deny-warn after fmt:', 'OK' if r.returncode == 0 else ansi.sub('', r.stdout + r.stderr)[-1500:])
