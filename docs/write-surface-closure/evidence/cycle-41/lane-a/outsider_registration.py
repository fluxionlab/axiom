#!/usr/bin/env python3
# One-off for M-04 step (3) (cycle 41, lane A): contract 1 A (5), the "direct registration" attack (design D-08, D-11 (i)).
# An outsider module in a scratch workspace next to the axiom tree of <rev> registers its own handle, which reports a
# target no schema declares, through the two entries D-11 (i) gates. Every attack must fail `moon check` with every error
# located in the attacker's own file; the controls must compile. Run helper copied from evidence/cycle-34/outsider.py.
#   R1 Controller::register_computation(handle), capability left out
#   R2 ComputationRegistry::register_handle(handle), capability left out
#   R3 both with a capability minted by importing internal/kernel (rejected: internal package)
#   C1 control: the same two calls with panic() in the capability position compile, so R1 and R2 fail on the
#      capability alone (panic() never yields a value at run time: a type-checking control, not an attack)
#   C2 control: the same handle handed to the kernel through a factory for a declared binding compiles (the factory
#      path is the one the kernel checks at setup; its run-time rejection is in src/runtime/computation_owner_pinning_test.mbt)
# usage (repo root): python3 -B <this file> <rev> <native|js> <absolute scratch dir>
import os, re, shutil, subprocess, sys
rev, target, S = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
W = f'{S}/ws-{rev}-{target}'
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/storage', 'fluxionlab/axiom/runtime', 'fluxionlab/axiom/driver', 'fluxionlab/axiom/core', 'fluxionlab/axiom']
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}')


def run(name, code, expect, extra=()):
    imports = BASE + list(extra)
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in imports) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write(code)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    in_attacker = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    elsewhere = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    pkg_errs = [l for l in out.split('\n') if re.search(r'internal|cannot import|not allowed', l)]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and (in_attacker or pkg_errs) and not elsewhere)
    print(f'=== {name} (expect: {expect}) moon check exit={p.returncode}; errors in attacker file {len(in_attacker)}, elsewhere {len(elsewhere)} -> {"OK" if ok else "FAIL"}')
    codes = sorted(set(e[0] for e in in_attacker))
    if in_attacker:
        print(f'    error codes {codes}; attacker lines {sorted(set(int(e[2]) for e in in_attacker))}')
    for l in pkg_errs[:2]:
        print('    | ' + l.strip()[:220])
    for m in re.findall(r'This function has type [^\n]*', out)[:2]:
        print('    | ' + m[:220])
    return ok


HANDLE = '''///|
priv struct Rogue {}

///|
impl @runtime.ComputationHandle for Rogue with fn id(_self) {
  "rogue"
}

///|
impl @runtime.ComputationHandle for Rogue with fn target(_self) {
  @runtime.ComputationTarget::Entity("Acct")
}

///|
impl @runtime.ComputationHandle for Rogue with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for Rogue with fn data_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for Rogue with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for Rogue with fn plan_incremental(_self, _ev) {
  @runtime.IncrementalPlan::Skip("rogue")
}

///|
impl @runtime.ComputationHandle for Rogue with fn resolve_target_ids(_self, _ctx, _ev) {
  []
}

///|
impl @runtime.ComputationHandle for Rogue with fn compute_full(_self, _ctx, _id) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for Rogue with fn compute_incremental(_self, _ctx, _ev, _id, _last) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for Rogue with fn apply_event(_self, _ctx, _ev, _id, _last) {
  @runtime.ComputationOutput::Skip
}
'''

results = []
results.append(run('R1-Controller::register_computation-without-capability', HANDLE + '''
///|
pub fn go(c : @runtime.Controller) -> Unit {
  c.register_computation(Rogue::{  })
}
''', 'rejected in attacker code'))
results.append(run('R2-ComputationRegistry::register_handle-without-capability', HANDLE + '''
///|
pub fn go(r : @runtime.ComputationRegistry) -> Unit {
  r.register_handle(Rogue::{  })
}
''', 'rejected in attacker code'))
results.append(run('R3-both-with-a-capability-minted-via-internal-kernel', HANDLE + '''
///|
pub fn go(c : @runtime.Controller, r : @runtime.ComputationRegistry) -> Unit {
  c.register_computation(@kernel.Cap::mint(), Rogue::{  })
  r.register_handle(@kernel.Cap::mint(), Rogue::{  })
}
''', 'rejected (internal package)', extra=['fluxionlab/axiom/internal/kernel']))
results.append(run('C1-control-same-calls-with-panic()-in-the-capability-position', HANDLE + '''
///|
pub fn go(c : @runtime.Controller, r : @runtime.ComputationRegistry) -> Unit {
  c.register_computation(panic(), Rogue::{  })
  r.register_handle(panic(), Rogue::{  })
}
''', 'compiles'))
results.append(run('C2-control-same-handle-through-a-factory-for-a-declared-binding', HANDLE + '''
///|
pub fn go(c : @runtime.Controller) -> Unit {
  c.register_custom_computation_factory("probe", fn(_id, _target, _spec) {
    (Rogue::{  } : &@runtime.ComputationHandle)
  })
}
''', 'compiles'))
print(f'# results: {sum(results)} OK of {len(results)}; FAIL {len(results) - sum(results)}')
