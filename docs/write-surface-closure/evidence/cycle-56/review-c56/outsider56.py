#!/usr/bin/env python3
# Contract 1 A (4) and the four factory ways of (5), from a module outside axiom (D-08); the final check had neither from outside.
#   g1: one call of every G1 method the baseline e225a67 has (D-06), each on a line of its own; every line must be an error at <rev>.
#       control: the same file compiles at e225a67.
#   pin: src/runtime/computation_owner_pinning_test.mbt and computation_handle_id_pinning_test.mbt, unchanged, as tests of the outside package.
# usage (root of an axiom checkout): python3 -I outsider56.py <rev> <native|js> <work dir> [g1|pin]...   No PostgreSQL.
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1:4]
what = sys.argv[4:] or ['g1', 'pin']
ENV = dict(os.environ, AXIOM_PG_URL='postgresql://nobody:nobody@127.0.0.1:1/none')  # nothing here may reach a database
if target == 'js':
    ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
def git(*a): return subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
shutil.rmtree(W, ignore_errors=True); os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "fluxionlab/axiom{p}",\n' for p in ('/storage', '/runtime', '/driver', '/core', '')) + '  "moonbitlang/core/async",\n}\n\nsupported_targets = "native+js"\n')
print('# rev', git('rev-parse', '--short', rev).strip(), 'target', target)
def moon(*a):
    p = subprocess.run(['moon', '-C', 'outsider', *a, '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    return p.returncode, re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
X = W + '/outsider/src/x/'
if 'g1' in what:
    NAMES = 'create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation|atomic_increment|atomic_compare_and_set|run_in_storage_transaction'
    calls = []
    for f, pkg in (('src/runtime/pkg.generated.mbti', '@runtime'), ('src/pkg.generated.mbti', '@axiom')):
        for l in git('show', 'e225a67:' + f).split('\n'):
            m = re.match(r'pub async fn(?:\[T\])? (Controller|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|ManagedRuntime)::(' + NAMES + r')\((.*)\) -> ', l)
            if m:
                s = re.sub(r'Map\[[^\]]*\]|Array\[(?:Map\[[^\]]*\]|[^\]]*)\]|async \([^)]*\) -> T', 'X', m[3])
                n = len([p for p in s.split(',') if '? :' not in p]) - 1
                calls.append((pkg, m[1], m[2], n))
    assert len(calls) == 25, len(calls)
    # a parameter of the receiver type for each call; the arguments are panic(), so an error can only come from the method or its type
    body = '///|\npub async fn go(\n' + ''.join(f'  r{i} : {p}.{t},\n' for i, (p, t, _, _) in enumerate(calls)) + ') -> Unit raise {\n'
    first = body.count('\n') + 1
    for i, (p, t, n, k) in enumerate(calls):
        a = ', '.join(['panic()'] * k)
        if n == 'run_in_storage_transaction': a = 'async fn(_s) { () }'
        body += f'  ignore(r{i}.{n}({a}))\n'
    open(X + 'main.mbt', 'w').write(body + '}\n')
    code, out = moon('check')
    errs = [(int(c), f, int(l)) for c, f, l in re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):\d+ ?\]', out)]
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    print(f'== g1: moon check exit {code}; errors in the attacker file {len(mine)}, elsewhere {len(errs) - len(mine)}')
    bad = 0
    for i, (p, t, n, k) in enumerate(calls):
        own, param = [c for c, _, l in mine if l == first + i], [c for c, _, l in mine if l == 3 + i]
        bad += not own and not param
        print(f'  {p}.{t}::{n}: ' + ('refused: ' + ('the method' if own else '') + (' the type' if param else '') + f' {sorted(set(own + param))}' if own or param else 'ACCEPTED'))
    print(f'  calls {len(calls)}, accepted {bad}')
    os.remove(X + 'main.mbt')
if 'pin' in what:
    for t in ('computation_owner_pinning_test', 'computation_handle_id_pinning_test'):
        shutil.copy(f'{W}/axiom/src/runtime/{t}.mbt', X + t + '.mbt')
    open(X + 'lib.mbt', 'w').write('///|\npub fn placeholder() -> Unit {\n  ()\n}\n')
    code, out = moon('test', '-p', 'outsider/app/x')  # -p: without it moon tests every member of the workspace, axiom's own packages too
    print(f'== pin: moon test exit {code}'); print('\n'.join('  ' + l for l in out.split('\n') if re.search(r'^Total|failed|Error|rror:', l))[:3000])
