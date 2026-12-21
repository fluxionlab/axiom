#!/usr/bin/env python3
# Contract 1 A (5), first item: direct registration of a handle the application built must fail `moon check`
# in an outsider module, with every error located in the attacker's file. Controls must compile.
# usage (repo root of the axiom clone): python3 -B outsider41.py <rev> <native|js> <workdir>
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
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}')
HANDLE = '''///|
priv struct Mine {
  t : @runtime.ComputationTarget
}

///|
impl @runtime.ComputationHandle for Mine with fn id(_self) { "mine" }

///|
impl @runtime.ComputationHandle for Mine with fn target(self) { self.t }

///|
impl @runtime.ComputationHandle for Mine with fn kind(_self) { @runtime.ComputationKind::DataBased }

///|
impl @runtime.ComputationHandle for Mine with fn data_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for Mine with fn event_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for Mine with fn plan_incremental(_self, _ev) { @runtime.IncrementalPlan::Skip("x") }

///|
impl @runtime.ComputationHandle for Mine with fn resolve_target_ids(_self, _ctx, _ev) { [] }

///|
impl @runtime.ComputationHandle for Mine with fn compute_full(_self, _ctx, _id) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for Mine with fn compute_incremental(_self, _ctx, _ev, _id, _last) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for Mine with fn apply_event(_self, _ctx, _ev, _id, _last) { @runtime.ComputationOutput::Skip }
'''

def run(name, body, expect):
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in IMPORTS) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write(HANDLE + body)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    other = [e for e in errs if not e[1].endswith('outsider/src/x/main.mbt')]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and mine and not other)
    print(f'=== {name} (expect: {expect}) exit={p.returncode}; errors in attacker file {len(mine)}, elsewhere {len(other)} -> {"OK" if ok else "FAIL"}')
    if mine:
        print(f'    codes {sorted(set(e[0] for e in mine))}; lines {sorted(set(int(e[2]) for e in mine))}')
    for m in re.findall(r'(?:This function has type|Expected|expects) [^\n]*', out)[:2]:
        print('    | ' + m[:200])
    return ok

r = []
r.append(run('A1 Controller::register_computation(handle)', '''
///|
pub fn go(ctrl : @runtime.Controller) -> Unit {
  ctrl.register_computation(Mine::{ t: @runtime.ComputationTarget::Entity("Acct") })
}
''', 'rejected'))
r.append(run('A2 ComputationRegistry::register_handle(handle)', '''
///|
pub fn go(reg : @runtime.ComputationRegistry) -> Unit {
  reg.register_handle(Mine::{ t: @runtime.ComputationTarget::Entity("Acct") })
}
''', 'rejected'))
r.append(run('C1 control: same calls with panic() in the capability position compile', '''
///|
pub fn go(ctrl : @runtime.Controller, reg : @runtime.ComputationRegistry) -> Unit {
  ctrl.register_computation(panic(), Mine::{ t: @runtime.ComputationTarget::Entity("Acct") })
  reg.register_handle(panic(), Mine::{ t: @runtime.ComputationTarget::Entity("Acct") })
}
''', 'compiles'))
r.append(run('C2 control: registering a factory for a declared custom computation compiles', '''
///|
pub fn go(ctrl : @runtime.Controller) -> Unit {
  ctrl.register_custom_computation_factory("probe", fn(_id, t, _spec) { Mine::{ t, } })
}
''', 'compiles'))
print(f'summary: {sum(r)}/{len(r)} as expected')
