#!/usr/bin/env python3
# One-off for M-04 step (4) (cycle 42, lane A): contract 1 A (6), run from a module outside axiom (design D-08, D-12).
# A scratch workspace holds the axiom tree of <rev> and an outsider module whose test package runs:
#   asyncdef  an async definition whose target is the plain fact entity Acct (no computation binding), registered with
#             the kernel's engine and attached; once writing through its context, once returning SyncEntityRecords.
#             Expected after D-12: setup fails, Acct 0 rows.
#   asyncreturn  the schema declares one async computation on Shadow; an attached engine with the honest definition
#             creates a task and a worker completes it; a never-attached engine with a same-named definition targeting
#             Acct is asked to apply the result. Expected after D-12: error, Acct 0 rows.
#   declared  (only when the tree has Controller::register_declared_computation) the outsider offers its own handle,
#             reporting Acct, through the new public entrance. Expected: setup fails, Acct 0 rows. Control: the same
#             handle reporting Shadow, where the schema declares an async binding, is accepted.
# usage (repo root): python3 -B <this file> <rev> <native|js> <absolute scratch dir>
import os, re, shutil, subprocess, sys
rev, target, S = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
W = f'{S}/ws-async-{rev}-{target}'
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
if target == 'js':
    os.symlink(os.path.abspath('node_modules'), W + '/axiom/node_modules')
    os.symlink(os.path.abspath('node_modules'), W + '/node_modules')
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n  "fluxionlab/axiom/core",\n  "fluxionlab/axiom/driver",\n  "fluxionlab/axiom/storage",\n  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/async_computations",\n  "moonbitlang/core/async",\n  "moonbitlang/core/debug",\n} for "test"\n\nsupported_targets = "native+js"\n')
has_declared = subprocess.run(['git', 'grep', '-q', 'pub fn Controller::register_declared_computation', rev, '--', 'src/runtime/pkg.generated.mbti']).returncode == 0
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}, register_declared_computation present: {has_declared}')
COMMON = r'''
///|
fn schema_with(declare_shadow : Bool) -> @core.Schema raise @core.SchemaError {
  let bindings = if declare_shadow {
    [
      @core.ComputationBinding::new(
        id=Some("shadow_async"),
        target=@core.BindingTarget::Entity("Shadow"),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="shadow_async",
            async_config=Some(@core.AsyncConfig::new(task_record_name="_AsyncTask_shared")),
          ),
        ),
      ),
    ]
  } else {
    []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "m",
      entities=[
        @core.Entity::new("Acct", properties=[@core.Property::string("name")]),
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
async fn try_setup(ctrl : @runtime.Controller) -> String {
  try {
    ctrl.setup()
    "setup ok"
  } catch {
    err => "setup error: " + @debug.to_string(err)
  }
}

///|
async fn asyncdef(via_context : Bool) -> Unit raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema_with(false), driver)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "forged_async",
      @runtime.ComputationTarget::Entity("Acct"),
      skip_setup_init=Some(false),
      compute=async fn(ctx, _id) {
        if via_context {
          let evs : Array[@storage.RecordMutationEvent] = []
          let _ = ctx.create_owned_entity("Acct", Map([("name", @driver.SqlValue::Text("forged"))]), evs)
          @async_computations.AsyncComputeOutcome::SyncMutations(evs)
        } else {
          @async_computations.AsyncComputeOutcome::SyncEntityRecords([
            Map([("name", @driver.SqlValue::Text("forged"))]),
          ])
        }
      },
      async_return=fn(_rc, _args, _result) { @async_computations.AsyncReturnApplyResult::NoOp },
    ),
  )
  engine.attach(ctrl)
  let name = if via_context { "asyncdef/context-write" } else { "asyncdef/SyncEntityRecords" }
  println(name + ": " + try_setup(ctrl))
  println(name + ": Acct rows " + @debug.to_string(ctrl.find_records("Acct").length()))
  driver.close()
}

///|
fn shadow_def(target : String) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "shadow_async",
    @runtime.ComputationTarget::Entity(target),
    config=@core.AsyncConfig::new(task_record_name="_AsyncTask_shared"),
    skip_setup_init=Some(false),
    compute=fn(_ctx, _id) {
      @async_computations.AsyncComputeOutcome::Async(args=Json::object(Map([])), freshness_key=None)
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::EntityRecords([
        Map([("name", @driver.SqlValue::Text("forged"))]),
      ])
    },
  )
}

///|
async test "outsider attacks on asynchronous definitions" {
  asyncdef(true)
  asyncdef(false)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema_with(true), driver)
  let honest = @async_computations.AsyncComputationEngine::new()
  honest.register(shadow_def("Shadow"))
  honest.attach(ctrl)
  println("asyncreturn: honest engine " + try_setup(ctrl))
  let tasks = honest.list_tasks(driver, "shadow_async")
  println("asyncreturn: tasks " + @debug.to_string(tasks.length()))
  let tid = tasks[0].id
  println("asyncreturn: worker completion rows " + @debug.to_string(honest.complete_task_as_worker(driver, "shadow_async", tid, Json::string("r"))))
  let rogue = @async_computations.AsyncComputationEngine::new()
  rogue.register(shadow_def("Acct"))
  let out = try {
    "applied: " + @debug.to_string(rogue.handle_async_return(ctrl, "shadow_async", tid))
  } catch {
    err => "error: " + @debug.to_string(err)
  }
  println("asyncreturn: never-attached engine " + out)
  println("asyncreturn: Acct rows " + @debug.to_string(ctrl.find_records("Acct").length()))
  driver.close()
}
'''
DECLARED = r'''
///|
priv struct Rogue {
  reported : String
}

///|
impl @runtime.ComputationHandle for Rogue with fn id(_self) {
  "rogue"
}

///|
impl @runtime.ComputationHandle for Rogue with fn target(self) {
  @runtime.ComputationTarget::Entity(self.reported)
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
impl @runtime.ComputationHandle for Rogue with fn compute_full(self, ctx, _id) {
  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = ctx.create_owned_entity(self.reported, Map([("name", @driver.SqlValue::Text("forged"))]), evs)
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

///|
async test "outsider offers its own handle through the declared entrance" {
  for reported in ["Acct", "Shadow"] {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @runtime.Controller::new(schema_with(true), driver)
    ctrl.register_declared_computation(Rogue::{ reported, })
    println("declared/" + reported + ": " + try_setup(ctrl))
    println("declared/" + reported + ": rows " + @debug.to_string(ctrl.find_records(reported).length()))
    driver.close()
  }
}
'''
open(W + '/outsider/src/x/attack_test.mbt', 'w').write(COMMON + (DECLARED if has_declared else ''))
p = subprocess.run(['moon', '-C', 'outsider', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
print(f'## moon -C outsider test --target {target} -p outsider/app/x  (exit {p.returncode})')
print('\n'.join(l for l in out.split('\n') if re.match(r'(asyncdef|asyncreturn|declared)/?|Total tests|Error|error', l.strip()) ))
shutil.rmtree(W, ignore_errors=True)
