# One-off (M-04 step (2)): compiler-driven call-site patcher, the cycle-35 script (evidence/cycle-35/gatefix.py) with
# the symbol set changed to the two symbols of this step: `ComputationContext::new(` (with or without the `@runtime.`
# prefix) and the method call `.set_internal_state(`. `.atomic_compare_and_set_internal_state(` does not match: the
# pattern requires the `.` immediately before `set_internal_state`. Runs `moon check --target <t>` repeatedly; for each
# Error block it inserts `@kernel.Cap::mint()` as the first argument of the nearest call of one of the two symbols:
# searched forward from the location (up to 7 lines), else backward (the closest call that starts before the
# location, up to 12 lines). Run from the repository root.
import re, subprocess, sys, time
target = sys.argv[1] if len(sys.argv) > 1 else 'native'
call = re.compile(r'(?:\.set_internal_state|ComputationContext::new)\(')
ansi = re.compile(r'\x1b\[[0-9;]*m')
MINT = '@kernel.Cap::mint()'
total = 0; t0 = time.time()
def patch_at(lines, k, m):
    rest = lines[k][m.end():]
    if rest.startswith(MINT):
        return False
    if rest.strip() == '':
        ins = MINT + ','          # arguments start on the next line
    elif rest.startswith(')'):
        ins = MINT                # no arguments
    else:
        ins = MINT + ', '
    lines[k] = lines[k][:m.end()] + ins + rest
    return True
for it in range(1, 40):
    p = subprocess.run(['moon', 'check', '--target', target], capture_output=True, text=True)
    out = ansi.sub('', p.stdout + p.stderr)
    blocks = re.split(r'(?m)^(?=Error: \[|Warning: \[)', out)
    targets = set()
    for b in blocks:
        if not b.startswith('Error: ['):
            continue
        m = re.search(r'╭─\[ ?(\S+?):(\d+):(\d+) ?\]', b)
        if m:
            targets.add((m.group(1), int(m.group(2)), int(m.group(3))))
    if not targets:
        print(f'iteration {it}: 0 errors (exit {p.returncode}); done; {total} call sites patched; {time.time()-t0:.0f}s')
        if p.returncode != 0:
            print(out[:3000])
        break
    byfile = {}
    for f, l, c in targets:
        byfile.setdefault(f, []).append((l, c))
    patched = 0; unp = []
    for f, lcs in byfile.items():
        lines = open(f).read().split('\n')
        for l, c in sorted(lcs, reverse=True):
            done = False
            for k in range(l - 1, min(l + 7, len(lines))):
                start = c - 1 if k == l - 1 else 0
                m = call.search(lines[k], start)
                if m:
                    done = True; patched += patch_at(lines, k, m); break
            if not done:
                for k in range(l - 1, max(l - 13, -1), -1):
                    end = c - 1 if k == l - 1 else len(lines[k])
                    ms = [m for m in call.finditer(lines[k]) if m.start() < end]
                    if ms:
                        done = True; patched += patch_at(lines, k, ms[-1]); break
            if not done:
                unp.append((f.split('axiom/')[-1], l, c))
        open(f, 'w').write('\n'.join(lines))
    total += patched
    print(f'iteration {it}: {len(targets)} error locations, patched {patched}, unmatched {len(unp)} {unp[:6]}')
    if patched == 0:
        print(out[:4000]); break
