# Experiment (scratch copy only): gate @driver.with_transaction with a leading @kernel.Cap parameter, drop it from the
# root facade, rewrite the 4 @axiom.with_transaction sites to @driver.with_transaction, insert
# `@kernel.Cap::mint(), ` at every compiler-reported call, and report moon.pkg edits needed.
# Usage: python3 -I gate_wtx.py <work>
import re, subprocess, sys, os
wd = sys.argv[1]; os.chdir(wd)
ansi = re.compile(r'\x1b\[[0-9;]*m')
def edit(p, a, b):
    s = open(p).read(); assert a in s, (p, a); open(p, 'w').write(s.replace(a, b, 1))
edit('src/driver/moon.pkg', '  "moonbitlang/core/encoding/utf8",\n}', '  "moonbitlang/core/encoding/utf8",\n  "fluxionlab/axiom/internal/kernel",\n}')
edit('src/driver/traits.mbt', 'pub async fn[T] with_transaction(\n', 'pub async fn[T] with_transaction(\n  _cap : @kernel.Cap,\n')
edit('src/facade.mbt', '  with_transaction,\n', '')
pkg_edits = ['src/driver/moon.pkg: kernel added to main import']
for f in ['src/facade_test.mbt', 'src/mesh_reference_archetype_test.mbt', 'src/v2_routing_realtime_hierarchy_e2e_test.mbt']:
    s = open(f).read(); open(f, 'w').write(s.replace('@axiom.with_transaction(', '@driver.with_transaction('))
call = re.compile(r'\bwith_transaction\(')
total = 0
for it in range(1, 30):
    r = subprocess.run(['moon', 'check', '--target', 'native'], capture_output=True, text=True)
    o = ansi.sub('', r.stdout + r.stderr)
    blocks = [b for b in re.split(r'(?m)^(?=Error: \[|Warning: \[)', o) if b.startswith('Error: [')]
    if not blocks:
        print(f'iter {it}: 0 errors; {total} call sites patched'); break
    byfile = {}
    need_kernel = set()
    for b in blocks:
        m = re.search(r'╭─\[ (\S+?):(\d+):(\d+) \]', b)
        if not m: continue
        if 'package kernel is not imported' in b: need_kernel.add(m.group(1))
        byfile.setdefault(m.group(1), []).append((int(m.group(2)), int(m.group(3))))
    if need_kernel:
        for f in need_kernel:
            d = os.path.dirname(f); mp = os.path.join(d, 'moon.pkg'); s = open(mp).read()
            if 'internal/kernel' in s: continue
            # add a test-only import block (driver tests)
            s += '\nimport {\n  "fluxionlab/axiom/internal/kernel",\n} for "test"\n'
            open(mp, 'w').write(s); pkg_edits.append(mp.split(wd.rstrip('/') + '/')[-1] + ': kernel added for "test"')
        print(f'iter {it}: kernel import added for {sorted(set(os.path.dirname(f).split("/src/")[-1] for f in need_kernel))}')
        continue
    n = 0; unm = 0
    for f, lcs in byfile.items():
        L = open(f).read().split('\n')
        for l, c in sorted(set(lcs), reverse=True):
            done = False
            for k in range(l - 1, min(l + 3, len(L))):
                st = max(0, c - 2) if k == l - 1 else 0
                m = call.search(L[k], st)
                if m:
                    rest = L[k][m.end():]
                    if rest.startswith('@kernel.Cap::mint()'): done = True; break
                    L[k] = L[k][:m.end()] + '@kernel.Cap::mint()' + (', ' if rest.strip() else ',') + rest
                    n += 1; done = True; break
            if not done: unm += 1
        open(f, 'w').write('\n'.join(L))
    total += n
    print(f'iter {it}: {len(blocks)} errors, patched {n}, unmatched {unm}')
    if n == 0:
        print(o[:3000]); break
print('moon.pkg edits:', pkg_edits)
subprocess.run(['moon', 'fmt'], capture_output=True)
for t in ['native', 'js']:
    r = subprocess.run(['moon', 'check', '--target', t, '--deny-warn'], capture_output=True, text=True)
    print(f'check --deny-warn --target {t}:', 'OK' if r.returncode == 0 else ansi.sub('', r.stdout + r.stderr)[-1500:])
