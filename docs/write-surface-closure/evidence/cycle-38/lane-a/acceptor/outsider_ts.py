#!/usr/bin/env python3
# Cycle 38 lane A acceptor's own outsider check for the test-support boundary (contract 1 B (5), R-01, D-07).
# usage: python3 -B outsider_ts.py <repo> <rev> <native|js> <workdir>
# A1: outsider imports fluxionlab/axiom/internal/test_support, mints TestCap, obtains the writer and writes.
#     expect: moon check fails, and no error is located in the axiom sources.
# A2: same code with the internal import removed (only runtime/driver/core imported): writing @test_support.TestCap
#     is not resolvable -> fails in attacker code.
# C1: control, dispatch-only compiles.
# C2: control, the panic() slot: `ctrl.test_writer(panic())` type-checks (the value cannot be produced at run time);
#     printed so that A1/A2's failure is attributable to the capability alone.
import os, re, shutil, subprocess, sys
repo, rev, target, W = sys.argv[1:5]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git -C {repo} archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/storage', 'fluxionlab/axiom/runtime', 'fluxionlab/axiom/driver', 'fluxionlab/axiom/core']
print(f'# rev {rev}, target {target}')
res = []
def run(name, imports, body, expect):
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in imports) + '}\n\nsupported_targets = "native+js"\n')
    code = '///|\npub async fn go(ctrl : @runtime.Controller) -> Unit raise {\n  ignore(ctrl)\n  ' + body + '\n}\n'
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    in_axiom = [e for e in errs if '/axiom/' in e[1]]
    in_att = [e for e in errs if '/outsider/' in e[1]]
    if expect == 'compiles':
        ok = p.returncode == 0 and not errs
    else:
        ok = p.returncode != 0 and not in_axiom
    first = [l for l in out.splitlines() if l.strip()][:6]
    print(f'=== {name} (expect {expect}) exit={p.returncode} errors outsider={len(in_att)} axiom={len(in_axiom)} -> {"OK" if ok else "FAIL"}')
    for l in first:
        print('    | ' + l[:200])
    res.append(ok)
WRITE = 'let w = ctrl.test_writer(@test_support.TestCap::mint())\n  let _ = w.create_fact("E", Map([]))'
run('A1 import internal/test_support, mint, write', BASE + ['fluxionlab/axiom/internal/test_support'], WRITE, 'rejected')
run('A2 no internal import, name the capability', BASE, WRITE, 'rejected')
run('C1 dispatch only', BASE, 'let ic : @runtime.InteractionContext = panic()\n  let _ = ctrl.dispatch("I", ic)', 'compiles')
run('C2 panic() in the capability slot (type-only)', BASE, 'let w = ctrl.test_writer(panic())\n  let _ = w.create_fact("E", Map([]))', 'compiles')
print(f'# summary: {sum(res)}/{len(res)} as expected')
