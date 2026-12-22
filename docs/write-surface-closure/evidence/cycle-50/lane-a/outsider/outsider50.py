#!/usr/bin/env python3
# Contract 1 A (9) (design D-13 (iii)) from a module outside axiom, on both sides of the step.
#   E1..E5  one call each that hands an event back through one of the five removed positions. After the step each must fail
#           `moon check` with every error in the attacker's own file; before the step each compiles (the attack is real).
#           E1c..E5c: the same code without the payload compiles after the step, so the payload alone is what fails.
#   E6..E8  reaching the kernel's record instead: taking it (needs the capability), importing the package that mints the
#           capability, writing the private field.
#   P1, P2  the two controls that must keep compiling: writing only through Controller::dispatch; reading through the
#           handle in a hook.
#   R       run, not only compiled: an outside handle really creates one row through its context and answers something
#           other than `Mutations` (Skip, FullRecomputeFallback, AsyncScheduled, and Skip after changing the event and the
#           record it was handed); the count downstream follows on the step and does not before it. Control: `Mutations`.
# usage (repo root): python3 -I outsider50.py <rev> <native|js> <before|after> <workdir>
import os, re, shutil, subprocess, sys
rev, target, side, W = sys.argv[1:5]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
if target == 'js':
    ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/' + p for p in ('storage', 'runtime', 'driver', 'core', 'computations', 'async_computations')]
BASE += ['moonbitlang/core/async', 'moonbitlang/core/debug']
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha} ({side} the step), target {target}')

def setup(code, extra=(), test=False):
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in BASE + list(extra)) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write('///|\npub fn placeholder() -> Unit {\n  ()\n}\n' if test else code)
    t = W + '/outsider/src/x/x_test.mbt'
    if test: open(t, 'w').write(code)
    elif os.path.exists(t): os.remove(t)

results = []
def run(name, code, expect, extra=()):
    setup(code, extra)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    pkg = [l for l in out.split('\n') if re.search(r'internal', l)]
    ok = (p.returncode == 0 and not errs) if expect == 'compiles' else (p.returncode != 0 and (mine or pkg) and len(mine) == len(errs))
    print(f'=== {name} (expect: {expect}) moon check exit={p.returncode}; errors in attacker file {len(mine)}, elsewhere {len(errs) - len(mine)} -> {"OK" if ok else "FAIL"}')
    if mine: print(f'    error codes {sorted(set(e[0] for e in mine))}; attacker lines {sorted(set(int(e[2]) for e in mine))}')
    for l in pkg[:1]: print('    | ' + l.strip()[:200])
    if not ok: print(out[-1500:])
    results.append(ok)

FORGED = '''///|
fn forged() -> @storage.RecordMutationEvent {
  @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="Ord",
    record_id="forged",
    record=Some(@storage.Record::new(fields=Map([("id", @driver.SqlValue::Text("forged"))]))),
    changed_keys=["id"],
  )
}

'''
HANDLE = '''///|
priv struct H {}

///|
impl @runtime.ComputationHandle for H with fn id(_self) { "h" }

///|
impl @runtime.ComputationHandle for H with fn target(_self) { @runtime.ComputationTarget::Entity("Log") }

///|
impl @runtime.ComputationHandle for H with fn kind(_self) { @runtime.ComputationKind::EventBased }

///|
impl @runtime.ComputationHandle for H with fn data_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for H with fn event_dep_sources(_self) { ["Src"] }

///|
impl @runtime.ComputationHandle for H with fn plan_incremental(_self, _e) { @runtime.IncrementalPlan::Skip("none") }

///|
impl @runtime.ComputationHandle for H with fn resolve_target_ids(_self, _ctx, _e) { [] }

///|
impl @runtime.ComputationHandle for H with fn compute_full(_self, _ctx, _id) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for H with fn compute_incremental(_self, _ctx, _e, _id, _v) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for H with fn apply_event(_self, _ctx, _e, _id, _v) { @OUT@ }
@EXTRA@
///|
pub fn install(c : @runtime.Controller) -> Unit {
  c.register_custom_computation_factory("h", fn(_id, _t, _s) { H::{  } })
}
'''
BATCH = '''
///|
impl @runtime.ComputationHandle for H with fn compute_batch_incremental(_self, _ctx, _events, _skip) { @RET@ }
'''
ASYNC = '''///|
pub fn def() -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "d",
    @runtime.ComputationTarget::Property(entity="Src", property="score"),
    data_dep_sources=["Src"],
    compute=async fn(_ctx, _host) { @C@ },
    async_return=async fn(_rctx, _result, _args) { @R@ },
  )
}
'''
STATE = '''///|
pub fn install(cbs : @computations.ComputationCallbacks) -> Unit {
  cbs.register_state_mutation("m", fn(_ctx, _host, _next, _ev) { @RET@ })
}
'''
O, A, R = '@runtime.ComputationOutput::', '@async_computations.AsyncComputeOutcome::', '@async_computations.AsyncReturnApplyResult::'
h = lambda out, extra='': HANDLE.replace('@OUT@', out).replace('@EXTRA@', extra)
a = lambda c, r: ASYNC.replace('@C@', c).replace('@R@', r)
SKIP, NOOP = A + 'Skip', R + 'NoOp'
cases = [
    ('handle returns Mutations with an event', h(O + 'Mutations([forged()])'), h(O + 'Mutations')),
    ('async compute returns SyncMutations with an event', a(A + 'SyncMutations([forged()])', NOOP), a(A + 'SyncMutations', NOOP)),
    ('async_return returns Mutations with an event', a(SKIP, R + 'Mutations([forged()])'), a(SKIP, R + 'Mutations')),
    ('batch method returns an array of events', h(O + 'Skip', BATCH.replace('@RET@', 'Some([forged()])')), h(O + 'Skip', BATCH.replace('@RET@', 'true'))),
    ('state callback returns an array of events', STATE.replace('@RET@', '[forged()]'), STATE.replace('@RET@', '()')),
]
for i, (nm, attack, bare) in enumerate(cases, 1):
    run(f'E{i} {nm}', FORGED + attack, 'compiles' if side == 'before' else 'rejected in attacker code')
    if side == 'after': run(f'E{i}c the same without the event', bare, 'compiles')
if side == 'after':
    run('E6 take the record without the capability', '///|\npub fn go(ctx : @runtime.ComputationContext) -> Unit {\n  ignore(ctx.take_recorded_events())\n}\n', 'rejected in attacker code')
    run('E7 mint the capability to take the record', '///|\npub fn go(ctx : @runtime.ComputationContext) -> Unit {\n  ignore(ctx.take_recorded_events(@kernel.Cap::mint()))\n}\n', 'rejected (internal package)', ['fluxionlab/axiom/internal/kernel'])
    run('E8 push into the record through the field', FORGED + '///|\npub fn go(ctx : @runtime.ComputationContext) -> Unit {\n  match ctx.recorded_events {\n    Some(r) => r.push(forged())\n    None => ()\n  }\n}\n', 'rejected in attacker code')
run('P1 write only through dispatch', '''///|
pub async fn go(c : @runtime.Controller) -> Unit raise {
  let _ = c.dispatch("CreateThing", @runtime.InteractionContext::new(user_id=Some("u")))
}
''', 'compiles')
run('P2 read through the handle in a hook', '''///|
priv struct K {}

///|
impl @runtime.SetupAcceptanceHook for K with fn before_setup(_self, _schema, _storage, _driver, _mode) {
  @runtime.SetupAction::Proceed
}

///|
impl @runtime.SetupAcceptanceHook for K with fn after_setup(_self, _schema, storage, driver, _mode) {
  let _ = try Some(storage.find(driver, "E")) catch { _ => None }
}
''', 'compiles')

M = '@runtime.ComputationOutput::Mutations' + ('(emitted)' if side == 'before' else '')
RUN = r'''
///|
priv struct Writer {}

///|
impl @runtime.ComputationHandle for Writer with fn id(_self) { "writer" }

///|
impl @runtime.ComputationHandle for Writer with fn target(_self) { @runtime.ComputationTarget::Entity("Log") }

///|
impl @runtime.ComputationHandle for Writer with fn kind(_self) { @runtime.ComputationKind::EventBased }

///|
impl @runtime.ComputationHandle for Writer with fn data_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for Writer with fn event_dep_sources(_self) { ["Src"] }

///|
impl @runtime.ComputationHandle for Writer with fn plan_incremental(_self, _e) { @runtime.IncrementalPlan::Skip("none") }

///|
impl @runtime.ComputationHandle for Writer with fn resolve_target_ids(_self, _ctx, _e) { [] }

///|
impl @runtime.ComputationHandle for Writer with fn compute_full(_self, _ctx, _id) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for Writer with fn compute_incremental(_self, _ctx, _e, _id, _v) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for Writer with fn apply_event(_self, ctx, ev, _id, _v) {
  let mode = match ev.record {
    Some(r) => r.get("mode").bind(@driver.SqlValue::as_text).unwrap_or("")
    None => ""
  }
  if mode == "" {
    return @runtime.ComputationOutput::Skip
  }
  let emitted : Array[@storage.RecordMutationEvent] = []
  let row = ctx.create_owned_entity("Log", Map([("mode", @driver.SqlValue::Text(mode))]), emitted)
  match mode {
    "fallback" => @runtime.ComputationOutput::FullRecomputeFallback("after writing")
    "async" => @runtime.ComputationOutput::AsyncScheduled(Json::null())
    "changed-then-skip" => {
      row.fields.clear()
      for e in emitted {
        match e.record {
          Some(r) => r.fields.clear()
          None => ()
        }
      }
      emitted.clear()
      @runtime.ComputationOutput::Skip
    }
    "mutations" => @MUT@
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
async test "an outside handle's row is counted whatever the handle answers" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "x",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Log", properties=[@core.Property::string("mode", nullable=true)]),
      ],
      dictionaries=[@core.RealDictionary::new("log_count", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::public(
          name="CreateSrc",
          action=@core.Action::new("CreateSrc", kind=@core.ActionKind::Create),
          data=Some(@core.Data::new("Src")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("writer"),
          target=@core.BindingTarget::Entity("Log"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="writer", event_deps=[
              @core.EventDepSpec::new("src", "Src", mutation_type=@core.MutationEventKind::Create),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("log_count"),
          target=@core.BindingTarget::Global("log_count"),
          spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="Log")),
        ),
      ],
    ),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, registry=@computations.builtin_computation_registry(schema))
  ctrl.register_custom_computation_factory("writer", fn(_id, _t, _s) { Writer::{  } })
  ctrl.register_action("CreateSrc", async fn(wctx, ictx) { let _ = wctx.create_fact("Src", ictx.payload) })
  ctrl.setup()
  for mode in ["mutations", "skip", "fallback", "async", "changed-then-skip"] {
    let _ = ctrl.dispatch("CreateSrc", @runtime.InteractionContext::new(payload=Map([("mode", @driver.SqlValue::Text(mode))])))
    println("R " + mode + ": Log rows " + ctrl.find_records("Log").length().to_string() + ", counted downstream " + @debug.to_string(ctrl.get_global_value("log_count")))
  }
  driver.close()
}
'''.replace('@MUT@', M)
setup(RUN, test=True)
p = subprocess.run(['moon', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
print(f'=== R rows written by an outside handle, run; exit {p.returncode}')
out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
lines = [l for l in out.splitlines() if l.startswith('R ') or l.startswith('Total')]
print('\n'.join('    ' + l for l in lines) if lines else out[-3000:])
print('compile cases', len(results), 'failures', sum(1 for r in results if not r))
