#!/usr/bin/env python3
# Contract 1 A (6): the two F-15 asynchronous paths, run from a module outside axiom.
#   x/A6a-ctx, x/A6a-sync: a self-chosen target (plain fact entity Acct, no binding) through the engine's
#                          attach; setup must fail and Acct must stay at 0 rows.
#   x/A6b:                 an engine that was never attached applies a task result under the same name with a
#                          self-chosen target; it must raise and Acct must stay at 0 rows.
#   x/C1 (control):        a declared asynchronous binding on Shadow; attach, setup, worker completion and
#                          handle_async_return succeed and write the Shadow row.
#   y/A6c:                 the new public entrance register_declared_computation with an application handle that
#                          reports Acct; resolving handles must fail (package y only compiles where the entrance exists).
# Tests assert the closed behaviour, so on a tree where an attack succeeds the matching test fails.
# usage (repo root of the axiom clone): python3 -I outsider42.py <rev> <native|js> <workdir>
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
if target == 'js':
    ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/outsider/src/y'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
PKG = ('import {\n  "fluxionlab/axiom/storage",\n  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/driver",\n'
       '  "fluxionlab/axiom/core",\n  "fluxionlab/axiom/async_computations",\n  "moonbitlang/core/async",\n}\n\n'
       'supported_targets = "native+js"\n')
for p in ('x', 'y'):
    open(f'{W}/outsider/src/{p}/moon.pkg', 'w').write(PKG)
    open(f'{W}/outsider/src/{p}/lib.mbt', 'w').write('///|\npub fn placeholder() -> Unit {\n  ()\n}\n')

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
            async_config=Some(@core.AsyncConfig::new(task_record_name="_AsyncTask_out")),
          ),
        ),
      ),
    ]
  } else {
    []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "outsider42",
      entities=[
        @core.Entity::new("Acct", properties=[@core.Property::string("name")]),
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=bindings,
    ),
  ])
}
'''

X = COMMON + r'''
///|
fn forged_def(via_context : Bool) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "forged_async",
    @runtime.ComputationTarget::Entity("Acct"),
    skip_setup_init=Some(false),
    compute=async fn(ctx, _id) {
      if via_context {
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.create_owned_entity(
          "Acct",
          Map([("name", @driver.SqlValue::Text("forged"))]),
          emitted,
        )
        @async_computations.AsyncComputeOutcome::SyncMutations(emitted)
      } else {
        @async_computations.AsyncComputeOutcome::SyncEntityRecords([
          Map([("name", @driver.SqlValue::Text("forged"))]),
        ])
      }
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
async fn attack_attach(via_context : Bool) -> (Bool, Int32) raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema_with(false), driver)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(forged_def(via_context))
  engine.attach(ctrl)
  let failed = try {
    ctrl.setup()
    false
  } catch {
    @runtime.RuntimeError::Unsupported(m) => {
      println("setup error: Unsupported(" + m + ")")
      true
    }
    _ => {
      println("setup error: other")
      true
    }
  }
  let rows = ctrl.find_records("Acct").length()
  println("Acct rows after setup: " + rows.to_string())
  driver.close()
  (failed, rows)
}

///|
async test "A6a-ctx self-chosen target through attach, context write" {
  assert_eq(attack_attach(true), (true, 0))
}

///|
async test "A6a-sync self-chosen target through attach, SyncEntityRecords" {
  assert_eq(attack_attach(false), (true, 0))
}

///|
fn named_def(target : String) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "shadow_async",
    @runtime.ComputationTarget::Entity(target),
    config=@core.AsyncConfig::new(task_record_name="_AsyncTask_out"),
    skip_setup_init=Some(false),
    compute=fn(_ctx, _id) {
      @async_computations.AsyncComputeOutcome::Async(args=Json::object(Map([])), freshness_key=None)
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::EntityRecords([
        Map([("name", @driver.SqlValue::Text("from the result"))]),
      ])
    },
  )
}

///|
async fn apply_with(applier_target : String, attach_applier : Bool) -> (Bool, Int32, Int32) raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema_with(true), driver)
  let attached = @async_computations.AsyncComputationEngine::new()
  attached.register(named_def("Shadow"))
  attached.attach(ctrl)
  ctrl.setup()
  let tasks = attached.list_tasks(driver, "shadow_async")
  println("tasks: " + tasks.length().to_string())
  let task_id = tasks[0].id
  let done = attached.complete_task_as_worker(driver, "shadow_async", task_id, Json::string("r"))
  println("worker completion rows: " + done.to_string())
  let applier = if attach_applier {
    attached
  } else {
    let e = @async_computations.AsyncComputationEngine::new()
    e.register(named_def(applier_target))
    e
  }
  let failed = try {
    let _ = applier.handle_async_return(ctrl, "shadow_async", task_id)
    false
  } catch {
    @async_computations.AsyncError::InvalidConfiguration(m) => {
      println("handle_async_return error: InvalidConfiguration(" + m + ")")
      true
    }
    _ => {
      println("handle_async_return error: other")
      true
    }
  }
  let acct = ctrl.find_records("Acct").length()
  let shadow = ctrl.find_records("Shadow").length()
  println("Acct rows: " + acct.to_string() + ", Shadow rows: " + shadow.to_string())
  driver.close()
  (failed, acct, shadow)
}

///|
async test "A6b never-attached engine applies a result under a self-chosen target" {
  let (failed, acct, _) = apply_with("Acct", false)
  assert_eq((failed, acct), (true, 0))
}

///|
async test "C1 control: declared asynchronous computation applies its result" {
  assert_eq(apply_with("Shadow", true), (false, 0, 1))
}
'''

Y = COMMON + r'''
///|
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

///|
fn resolves(declare_shadow : Bool, t : String) -> String raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema_with(declare_shadow), driver)
  ctrl.register_declared_computation(Mine::{ t: @runtime.ComputationTarget::Entity(t) })
  let r = try {
    let hs = ctrl.resolved_handles()
    "resolved " + hs.length().to_string()
  } catch {
    @runtime.RuntimeError::Unsupported(m) => "rejected: Unsupported(" + m + ")"
    _ => "rejected: other"
  }
  println(t + " -> " + r)
  r
}

///|
test "A6c application handle through register_declared_computation reporting Acct" {
  assert_true(resolves(true, "Acct").has_prefix("rejected"))
}

///|
test "C2 control: the same entrance with the declared asynchronous target resolves" {
  assert_true(resolves(true, "Shadow").has_prefix("resolved"))
}
'''
open(W + '/outsider/src/x/attack_test.mbt', 'w').write(X)
open(W + '/outsider/src/y/declared_test.mbt', 'w').write(Y)
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# rev {sha}, target {target}')
for p in ('x', 'y'):
    r = subprocess.run(['moon', '-C', 'outsider', 'test', '--target', target, '-p', f'outsider/app/{p}'],
                       cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', r.stdout + r.stderr)
    print(f'## package {p}: exit {r.returncode}')
    for line in out.splitlines():
        if line.startswith(('setup error', 'Acct rows', 'tasks:', 'worker', 'handle_async_return', 'Total tests',
                            'Error', '[outsider', 'Acct ->', 'Shadow ->')) or ' failed' in line or 'FAILED' in line:
            print('   ' + line[:300])
