#!/usr/bin/env python3
# Cycle 36 acceptor's own outsider check: contract 1 A (5) "ComputationContext::new with a self-chosen owner" and
# ComputationContext::set_internal_state, both gated by M-04 step (2).
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-36/acceptor/outsider-own.py <rev> <native|js> <workdir>
# MODE=attack (default): each attack calls a gated symbol from a module outside fluxionlab/axiom without the capability;
#   expect `moon check` to fail with every error in the attacker's file. Control: dispatch-only compiles.
# MODE=control: the same calls with `panic()` in the capability slot; expect them to compile (errors come from the
#   capability alone). On the parent commit run MODE=attack: the attacks are expected to compile there (printed FAIL is
#   then the expected baseline outcome; the summary line says how many compiled).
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
print(f'# rev {rev}, target {target}, mode {os.environ.get("MODE", "attack")}')

compiled = 0
def run(name, code, expect):
    global compiled
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    other = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    if p.returncode == 0 and not errs:
        compiled += 1
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and mine and not other)
    print(f'=== {name} (expect {expect}) exit={p.returncode} errors attacker={len(mine)} elsewhere={len(other)} -> {"OK" if ok else "FAIL"}')
    if mine:
        print(f'    codes {sorted(set(e[0] for e in mine))} lines {sorted(set(int(e[2]) for e in mine))}')
    return ok

# CAP is replaced by '' (attack) or 'panic(), ' (type-only control).
PRE = ('let st : @storage.ERStorage = panic()\n  let tx : &@driver.TransactionConn = panic()\n  ')
ATTACKS = {
 # self-chosen owner on a fact entity, then a declared-owner write through it
 'ctx-new-self-chosen-owner': PRE + 'let ctx = @runtime.ComputationContext::new(CAPstorage=st, tx~, now_ms=0L, '
     'active_owner=Some(@runtime.ComputationTarget::Entity("E")))\n  '
     'let _ = ctx.create_owned_entity("E", Map([]), [])',
 # constructor without an owner
 'ctx-new-no-owner': PRE + 'let _ = @runtime.ComputationContext::new(CAPstorage=st, tx~, now_ms=0L)',
 # an outsider holding a context (e.g. received in its own handle's callback) writes internal state
 'ctx-set_internal_state-held': 'let ctx : @runtime.ComputationContext = panic()\n  '
     'ctx.set_internal_state(CAP"__axiom_x", @driver.SqlValue::Null)',
 # same, written as a qualified call
 'ctx-set_internal_state-qualified': 'let ctx : @runtime.ComputationContext = panic()\n  '
     '@runtime.ComputationContext::set_internal_state(ctx, CAP"__axiom_x", @driver.SqlValue::Null)',
}
def wrap(body):
    return '///|\npub async fn go(ctrl : @runtime.Controller, schema : @core.Schema) -> Unit raise {\n  ignore(schema)\n  ignore(ctrl)\n  ' + body + '\n}\n'

mode = os.environ.get('MODE', 'attack')
res = []
for n, b in ATTACKS.items():
    if mode == 'attack':
        res.append(run(n, wrap(b.replace('CAP', '')), 'rejected in attacker code'))
    else:
        res.append(run(n + ' [panic-cap control]', wrap(b.replace('CAP', 'panic(), ')), 'compiles'))
if mode == 'attack':
    res.append(run('control-dispatch-only', wrap('let ic : @runtime.InteractionContext = panic()\n  let _ = ctrl.dispatch("I", ic)'), 'compiles'))
print(f'# summary: {sum(res)}/{len(res)} as expected; compiled {compiled}/{len(res)}')
