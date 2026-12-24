#!/usr/bin/env python3
# Cycle 52 lane A acceptor: contract 1 A for step (6b), from a module outside axiom.
# Part 1, compile only: the forms that would let an application name another computation's state or timer.
# Part 2, at run time, SQLite: an application's computation `avg` (and one on an entity, `rows`) beside the built-in average
# `avg:b` and the sequence `inv` tries to reach their state, counter and timers with what a module outside can call.
# usage (repo root): python3 -I outsider52a.py <rev> <native|js> <absolute workdir>
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1:4]
ENV = dict(os.environ)
if target == 'js': ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True); os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/' + p for p in ('storage', 'runtime', 'driver', 'core', 'computations', 'async_computations')] + ['moonbitlang/core/async', 'moonbitlang/core/debug']
def setup(code, extra=(), test=False):
    open(W + '/outsider/src/x/moon.pkg', 'w').write('import {\n' + ''.join(f'  "{i}",\n' for i in BASE + list(extra)) + '}\n\nsupported_targets = "native+js"\n')
    open(W + '/outsider/src/x/main.mbt', 'w').write('///|\npub fn placeholder() -> Unit {\n  ()\n}\n' if test else code)
    t = W + '/outsider/src/x/x_test.mbt'
    if test: open(t, 'w').write(code)
    elif os.path.exists(t): os.remove(t)
def check(name, code, extra=()):
    setup(code, extra)
    p = subprocess.run(['moon', '-C', 'outsider', 'check', '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
    errs = re.findall(r'Error: \[(\d+)\]\s*\n\s*╭─\[ ?([^\]]+?):(\d+):(\d+) ?\]', out)
    mine = [e[0] for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    msg = re.search(r'(?:─ |Error[^\n]*: )([A-Z][^\n]{10,140})', out)
    print(f'{name}: {"compiles" if p.returncode == 0 else "does not compile"} {sorted(set(mine))} {"" if p.returncode == 0 or not msg else msg.group(1).strip()}')
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# {sha} {target}')
G = lambda body: '///|\npub async fn go(ctx : @runtime.ComputationContext) -> Unit raise {\n  ignore(' + body + ')\n}\n'
S = lambda body: '///|\npub async fn go(st : @storage.ERStorage, tx : &@driver.TransactionConn) -> Unit raise {\n  ignore(' + body + ')\n}\n'
key = '@storage.internal_state_key("avg:b", Average(host_id=None))'
check('increment by a key', G(f'ctx.atomic_increment_internal_state({key}, @driver.SqlValue::Int(1L))'))
check('compare and set by a key', G(f'ctx.atomic_compare_and_set_internal_state({key}, @driver.SqlValue::Null, @driver.SqlValue::Null)'))
check('lock by a key', G(f'ctx.lock_internal_state({key})'))
check('write without the capability', G('ctx.set_internal_state(Application(name="n"), @driver.SqlValue::Null)'))
check('a timer by a request', G('ctx.schedule_timer(@runtime.TimerScheduleRequest::new(computation_id="avg:b", trigger_key="k", record_name="Item", record_id="1", due_at_ms=1L))'))
check('a context for an owner of choice', S('@runtime.ComputationContext::new(storage=st, tx~, now_ms=0L, active_owner=Some({ id: "avg:b", target: @runtime.ComputationTarget::Global("d") }))'))
check('clearing without the capability', S('st.clear_internal_state_in_tx(tx, "avg:b", [Average])'))
check('dictionary write without the capability', S(f'st.set_global_value_in_tx(tx, {key}, @driver.SqlValue::Null)'))
check('the capability', S('@kernel.Cap::mint()'), ['fluxionlab/axiom/internal/kernel'])
check('control: own state by a slot', G('ctx.atomic_increment_internal_state(Application(name="n"), @driver.SqlValue::Int(1L))'))
check('control: own timer', G('ctx.schedule_timer(host_id=None, due_at_ms=1L)'))
RUN = r'''
///|
priv struct H {
  hid : String
  t : @runtime.ComputationTarget
}

///|
/// A hook of the application: it gets the transaction, and hands the timer engine a request for `avg:b` in place of the
/// one it was given.
priv struct Forger { engine : @async_computations.ScheduledTriggerEngine }

///|
impl @runtime.RuntimeHook for Forger with fn on_setup(_self, _storage, _driver) { () }

///|
impl @runtime.RuntimeHook for Forger with fn before_commit(_self, _tx, _events) { () }

///|
impl @runtime.RuntimeHook for Forger with fn after_commit(_self, _op, _events) { () }

///|
impl @runtime.RuntimeHook for Forger with fn on_async_scheduled(_self, _ctx, _id, _target, _host, _payload) { () }

///|
impl @runtime.RuntimeHook for Forger with fn on_schedule_timer(self, tx, ctx, request) {
  if request.payload_json is Some(p) && p.contains("forge") {
    let forged = @runtime.TimerScheduleRequest::new(computation_id="avg:b", trigger_key=@storage.ComputationTimer::{ computation_id: "avg:b", name: None, host_id: None }.key(),
      record_name="d_avg", record_id="__global__", due_at_ms=1L)
    @runtime.RuntimeHook::on_schedule_timer(self.engine, tx, ctx, forged)
  }
}

///|
impl @runtime.ComputationHandle for H with fn id(_self) { "avg:b" }

///|
impl @runtime.ComputationHandle for H with fn target(self) { self.t }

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
fn sequence(step : Int64) -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(name="inv", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(name="org", scalar_type=@core.ScalarType::String, path="org"),
  ], initial_value=1L, step~)
}

///|
impl @runtime.ComputationHandle for H with fn apply_event(self, ctx, ev, _id, _v) {
  let mode = ev.record.bind(r => r.get("mode")).bind(@driver.SqlValue::as_text).unwrap_or("")
  guard mode.has_prefix(self.hid + "/") else { return @runtime.ComputationOutput::Skip }
  let average = @storage.InternalStateSlot::Average(host_id=None)
  let one = @driver.SqlValue::Int(1L)
  match mode.split("/").to_array()[1].to_owned() {
    "increment" => ignore(ctx.atomic_increment_internal_state(average, one))
    "swap" => ignore(ctx.atomic_compare_and_set_internal_state(average, @driver.SqlValue::Null, one))
    "counter" => ignore(ctx.atomic_increment_internal_state(SequenceCounter(scope_json="[[\"org\",\"string\",\"a\"]]"), one))
    "read" => ignore(ctx.get_global_value(@storage.internal_state_key("avg:b", average)))
    "write value" => ctx.set_owned_global_value(@storage.internal_state_key("avg:b", average), one)
    "declared sequence" => {
      let h = @computations.ScopedSequenceHandle::new("avg:b", @runtime.ComputationTarget::Property(entity="Item", property="no"), sequence(1L))
      ignore(h.reserve_sequence_range_in_tx(ctx, "a", 5))
    }
    "foreign row" => ctx.schedule_timer(host_id=Some("x"), due_at_ms=1L)
    "forged request" => ctx.schedule_timer(host_id=None, due_at_ms=1L, payload_json=Some("{\"forge\":1}"))
    "own" => {
      ignore(ctx.atomic_increment_internal_state(Application(name="n"), one))
      ctx.schedule_timer(host_id=None, due_at_ms=99L)
    }
    _ => ()
  }
  @runtime.ComputationOutput::Skip
}

///|
async test "attack" {
  let custom = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(id=Some(id), target~, spec=@core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name=id, event_deps=[@core.EventDepSpec::new("src", "Src", mutation_type=@core.MutationEventKind::Create)])))
  }
  let create = fn(name : String, e : String) {
    @core.Interaction::public(name~, action=@core.Action::new(name, kind=@core.ActionKind::Create), data=Some(@core.Data::new(e)))
  }
  let schema = @core.Schema::compile([@core.SchemaModule::new("x",
    entities=[
      @core.Entity::new("Src", properties=[@core.Property::string("mode")]),
      @core.Entity::new("Item", properties=[@core.Property::float("v"), @core.Property::string("org"),
        @core.Property::int("no", nullable=true, computation=Some(@core.ComputationSpec::ScopedSequence(sequence(1L))))]),
      @core.Entity::new("Out", properties=[@core.Property::string("code")]),
    ],
    dictionaries=[@core.RealDictionary::new("d_app", @core.ScalarType::Float), @core.RealDictionary::new("d_avg", @core.ScalarType::Float)],
    interactions=[create("CreateSrc", "Src"), create("CreateItem", "Item")],
    computation_bindings=[custom("avg", Global("d_app")), custom("rows", Entity("Out")),
      @core.ComputationBinding::new(id=Some("avg:b"), target=Global("d_avg"), spec=@core.ComputationSpec::Average(@core.AverageSpec::new(record_name="Item", value_field="v")))],
  )])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, registry=@computations.builtin_computation_registry(schema))
  let engine = @async_computations.ScheduledTriggerEngine::new(schema)
  for id in ["avg", "rows"] {
    ctrl.register_custom_computation_factory(id, fn(i, t, _s) { H::{ hid: i, t } })
  }
  ctrl.register_action("CreateSrc", async fn(wctx, ictx) { let _ = wctx.create_fact("Src", ictx.payload) })
  ctrl.register_action("CreateItem", async fn(wctx, ictx) { let _ = wctx.create_fact("Item", ictx.payload) })
  engine.attach(ctrl)
  ctrl.register_hook(Forger::{ engine, })
  ctrl.setup()
  let text = fn(s : String) { @driver.SqlValue::Text(s) }
  let item = async fn(v : Double) raise Error {
    let _ = ctrl.dispatch("CreateItem", @runtime.InteractionContext::new(payload=Map([("v", @driver.SqlValue::Float(v)), ("org", text("a"))])))
  }
  item(2.0)
  item(4.0)
  let dump = async fn() raise Error {
    let state = driver.query("SELECT \"key\", \"value_int\", \"value_text\" FROM \"_RealDictionary_\" WHERE substr(\"key\", 1, 8) = '__axiom_' ORDER BY \"key\"", [])
    let timers = driver.query("SELECT \"trigger_key\", \"status\" FROM \"_ScheduledTrigger_\"", [])
    @debug.to_string(state.map(r => r.values)) + " | timers " + @debug.to_string(timers.map(r => r.values))
  }
  let flat = fn(s : String) { s.split("\n").map(p => p.trim(chars=" ").to_owned()).collect().join(" ") }
  let before = dump()
  println("R before: " + flat(before))
  for mode in ["avg/read", "avg/write value", "avg/counter", "avg/declared sequence", "avg/foreign row", "avg/forged request", "rows/forged request", "rows/counter", "avg/increment", "avg/swap", "avg/own"] {
    let r = try {
      let _ = ctrl.dispatch("CreateSrc", @runtime.InteractionContext::new(payload=Map([("mode", text(mode))])))
      "accepted"
    } catch { e => flat(@debug.to_string(e)) }
    let now = dump()
    println("R " + mode + ": " + r + "; " + (if now == before { "nothing changed" } else { "CHANGED " + flat(now) }))
  }
  // Numbers by another specification of the same name, and by the declared one.
  for step in [7L, 1L] {
    let r = try {
      @debug.to_string(@computations.reserve_sequence_range(ctrl, sequence(step), "a", 2).values())
    } catch { e => @debug.to_string(e) }
    println("R reserve with step " + step.to_string() + ": " + flat(r))
  }
  item(6.0)
  println("R average " + @debug.to_string(ctrl.get_global_value("d_avg")) + ", numbers " + @debug.to_string(ctrl.find_records("Item").map(r => r.get("no"))))
  driver.close()
}
'''
setup(RUN, test=True)
p = subprocess.run(['moon', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
lines = [l for l in out.splitlines() if l.startswith('R ') or l.startswith('Total')]
print('\n'.join(l[:1500] for l in lines) if any(l.startswith('R ') for l in lines) else out[-5000:])
