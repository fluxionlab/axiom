#!/usr/bin/env python3
# Cycle 35 acceptor's own outsider check (contract 1 A (5) scheduler item + the 12 symbols gated by M-04 step (1)).
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-35/acceptor/outsider-own.py <rev> <native|js> <workdir>
# Each attack calls one of the 12 symbols from a module outside fluxionlab/axiom without the capability argument.
# Expect: `moon check` fails, every error in the attacker's file. Controls: dispatch-only compiles; the same calls with
# `panic()` in the capability slot compile on the step commit (so the errors come from the capability alone).
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
IMPORTS = ['fluxionlab/axiom/storage', 'fluxionlab/axiom/runtime', 'fluxionlab/axiom/driver', 'fluxionlab/axiom/core']
open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in IMPORTS) + '}\n\nsupported_targets = "native+js"\n')
print(f'# rev {rev}, target {target}')

def run(name, code, expect):
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    other = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and mine and not other)
    print(f'=== {name} (expect {expect}) exit={p.returncode} errors attacker={len(mine)} elsewhere={len(other)} -> {"OK" if ok else "FAIL"}')
    if mine:
        print(f'    codes {sorted(set(e[0] for e in mine))} lines {sorted(set(int(e[2]) for e in mine))}')
    for m in re.findall(r'This function has type [^\n]*|Expected [^\n]*arguments[^\n]*', out)[:2]:
        print('    | ' + m[:200])
    return ok

# Attack bodies; CAP is replaced by '' (attack) or 'panic(), ' (type-only control).
ATTACKS = {
 'sched-new-own-handle': 'let h : &@runtime.ComputationHandle = panic()\n  let _ = @runtime.Scheduler::new(CAP[h])',
 'sched-new_with_schema': 'let h : &@runtime.ComputationHandle = panic()\n  let _ = @runtime.Scheduler::new_with_schema(CAP[h], schema)',
 'sched-propagate-from-initialize_scheduler_only': 'let s = ctrl.initialize_scheduler_only()\n  let st : @storage.ERStorage = panic()\n  let tx : &@driver.TransactionConn = panic()\n  s.propagate(CAPst, tx, 0L, [], [])',
 'sched-propagate_with_async_hooks': 'let s = ctrl.initialize_scheduler_only()\n  let st : @storage.ERStorage = panic()\n  let tx : &@driver.TransactionConn = panic()\n  s.propagate_with_async_hooks(CAPst, tx, 0L, [], [], [])',
 'sched-initialize_all': 'let s = ctrl.initialize_scheduler_only()\n  let st : @storage.ERStorage = panic()\n  let tx : &@driver.TransactionConn = panic()\n  s.initialize_all(CAPst, tx, 0L, [])',
 'sched-initialize_all_with_async_hooks': 'let s = ctrl.initialize_scheduler_only()\n  let st : @storage.ERStorage = panic()\n  let tx : &@driver.TransactionConn = panic()\n  s.initialize_all_with_async_hooks(CAPst, tx, 0L, [], [])',
 'ctrl-run_in_retryable_framework_transaction': 'let _ = ctrl.run_in_retryable_framework_transaction(CAP"x", async fn(tx, _i, _a) { ignore(tx) })',
 'ctrl-propagate_mutations_in_tx': 'let tx : &@driver.TransactionConn = panic()\n  ctrl.propagate_mutations_in_tx(CAPtx, [])',
 'ctrl-propagate_mutations_with_phase1_in_tx': 'let tx : &@driver.TransactionConn = panic()\n  ctrl.propagate_mutations_with_phase1_in_tx(CAPtx, [])',
 'ctrl-notify_before_commit_in_tx': 'let tx : &@driver.TransactionConn = panic()\n  ctrl.notify_before_commit_in_tx(CAPtx, [])',
 'ctrl-claim_idempotency_in_tx': 'let tx : &@driver.TransactionConn = panic()\n  ctrl.claim_idempotency_in_tx(CAPtx, "ns", "k")',
 'ctrl-finish_idempotency_in_tx': 'let tx : &@driver.TransactionConn = panic()\n  ctrl.finish_idempotency_in_tx(CAPtx, "ns", "k")',
}
def wrap(body):
    return '///|\npub async fn go(ctrl : @runtime.Controller, schema : @core.Schema) -> Unit raise {\n  ignore(schema)\n  ' + body + '\n}\n'

mode = os.environ.get('MODE', 'attack')
res = []
for n, b in ATTACKS.items():
    if mode == 'attack':
        res.append(run(n, wrap(b.replace('CAP', '')), 'rejected in attacker code'))
    else:
        res.append(run(n + ' [panic-cap control]', wrap(b.replace('CAP', 'panic(), ')), 'compiles'))
if mode == 'attack':
    res.append(run('control-dispatch-only', wrap('let ic : @runtime.InteractionContext = panic()\n  let _ = ctrl.dispatch("I", ic)'), 'compiles'))
print(f'# summary: {sum(res)}/{len(res)} as expected')
