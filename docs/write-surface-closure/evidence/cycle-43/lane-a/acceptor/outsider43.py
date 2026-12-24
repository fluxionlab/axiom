#!/usr/bin/env python3
# Contract 1 A (7) (F-16) from a module outside axiom, cycle 43 lane A acceptor.
#   A7:  a custom computation declared on Acct.note returns a record patch whose only key is _isDeleted_; the host row
#        is seeded through an interaction (Controller::dispatch with a registered action that calls create_fact on the
#        interaction's write context); the second setup recomputes the host.
#   C7:  control: the binding's target properties list note and _isDeleted_ (the entity declares _isDeleted_); the
#        patch hard-deletes the host row.
# Prints, does not assert; run on the pre-fix and the fixed commit.
# usage (repo root of the axiom clone): python3 -I outsider43.py <rev> <native|js> <workdir>
import os, shutil, subprocess, sys
rev, target, W = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
if target == 'js':
    ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True)
os.makedirs(W + '/outsider/src/z'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
open(W + '/outsider/src/z/moon.pkg', 'w').write(
    'import {\n  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/driver",\n  "fluxionlab/axiom/core",\n'
    '  "moonbitlang/core/async",\n  "moonbitlang/core/debug",\n}\n\nsupported_targets = "native+js"\n')
open(W + '/outsider/src/z/lib.mbt', 'w').write('///|\npub fn placeholder() -> Unit {\n  ()\n}\n')
T = r'''
///|
priv struct Deleter {
  reported : @runtime.ComputationTarget
  armed : Ref[Bool]
}

///|
impl @runtime.ComputationHandle for Deleter with fn id(_self) { "deleter" }

///|
impl @runtime.ComputationHandle for Deleter with fn target(self) { self.reported }

///|
impl @runtime.ComputationHandle for Deleter with fn kind(_self) { @runtime.ComputationKind::DataBased }

///|
impl @runtime.ComputationHandle for Deleter with fn data_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for Deleter with fn event_dep_sources(_self) { [] }

///|
impl @runtime.ComputationHandle for Deleter with fn plan_incremental(_self, _e) { @runtime.IncrementalPlan::Skip("none") }

///|
impl @runtime.ComputationHandle for Deleter with fn resolve_target_ids(_self, _ctx, _e) { [] }

///|
impl @runtime.ComputationHandle for Deleter with fn compute_full(self, _ctx, _id) {
  if !self.armed.val {
    return @runtime.ComputationOutput::Skip
  }
  @runtime.ComputationOutput::RecordPatch(Map([("_isDeleted_", @driver.SqlValue::Bool(true))]))
}

///|
impl @runtime.ComputationHandle for Deleter with fn compute_incremental(_self, _ctx, _e, _id, _v) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for Deleter with fn apply_event(_self, _ctx, _e, _id, _v) { @runtime.ComputationOutput::Skip }

///|
async fn run_case(label : String, declare_existence : Bool) -> Unit raise Error {
  let props = [@core.Property::string("name"), @core.Property::string("note", nullable=true)]
  if declare_existence {
    props.push(@core.Property::boolean("_isDeleted_", nullable=true))
  }
  let target_props = if declare_existence { ["note", "_isDeleted_"] } else { ["note"] }
  let binding_target = if declare_existence {
    @core.BindingTarget::Properties(record="Acct", properties=target_props)
  } else {
    @core.BindingTarget::Property(record="Acct", property="note")
  }
  let reported = if declare_existence {
    @runtime.ComputationTarget::Properties(record="Acct", properties=target_props)
  } else {
    @runtime.ComputationTarget::Property(entity="Acct", property="note")
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "z",
      entities=[@core.Entity::new("Acct", properties=props)],
      interactions=[
        @core.Interaction::public(
          name="CreateAcct",
          action=@core.Action::new("CreateAcct", kind=@core.ActionKind::Create),
          data=Some(@core.Data::new("Acct")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared"),
          target=binding_target,
          spec=@core.ComputationSpec::Custom(@core.CustomComputationSpec::new(name="deleter")),
        ),
      ],
    ),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  let armed = Ref::new(false)
  ctrl.register_custom_computation_factory("deleter", fn(_id, _t, _s) { Deleter::{ reported, armed } })
  ctrl.register_action("CreateAcct", async fn(wctx, ictx) { let _ = wctx.create_fact("Acct", ictx.payload) })
  ctrl.setup()
  let _ = ctrl.dispatch(
    "CreateAcct",
    @runtime.InteractionContext::new(payload=Map([("name", @driver.SqlValue::Text("alice"))])),
  )
  println(label + " Acct rows before: " + ctrl.find_records("Acct").length().to_string())
  armed.val = true
  let res = try {
    ctrl.setup()
    "second setup ok"
  } catch {
    err => {
      let s = @debug.to_string(err)
      "second setup raised: " + (if s.length() > 140 { s.view(end_offset=140).to_string() } else { s })
    }
  }
  println(label + " " + res)
  println(label + " Acct rows after: " + ctrl.find_records("Acct").length().to_string())
  driver.close()
}

///|
async test "outsider43 A7 and C7" {
  run_case("A7 (declared on note only)", false)
  run_case("C7 (declares _isDeleted_)", true)
}
'''
open(W + '/outsider/src/z/z_test.mbt', 'w').write(T)
r = subprocess.run(['moon', 'test', '--target', target, '-p', 'outsider/app/z'], cwd=W, env=ENV, capture_output=True, text=True)
out = '\n'.join(l for l in (r.stdout + r.stderr).splitlines() if not l.startswith('Warning'))
print(f'# outsider43 on {rev} ({target}); exit {r.returncode}')
print(out)
