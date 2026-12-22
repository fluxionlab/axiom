#!/usr/bin/env python3
"""Contract 1 A (8) (F-17) from a module outside axiom: a temporary workspace of a clean archive of <rev> and the module below.
  direct  package `direct` calls ComputationContext::ensure_group_host_by_key (E1) and advance_external_process_fence (N7)
          itself; package `direct` alone is checked with `moon check`, and run where it compiles.
  E3      an Entity(Own) computation creates rows of Own with the foreign key of OwnW (no computation) and of OwnW2 (another
          computation's); control: a row without a foreign key.
  E4      the binding on PHost.tag is a Custom computation without auto_create_host; its factory builds a Count from a binding
          the application made up, with auto_create_host. Control C4: the same Count, declared by the schema.
Seeds go through Controller::dispatch. Prints, does not assert; run on the pre-fix and the fixed commit.
usage (repository root): python3 -I outsider51.py <rev> <native|js> <workdir>"""
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1], sys.argv[2], sys.argv[3]
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])
if target == 'js': ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
def put(p, s):
    os.makedirs(os.path.dirname(f'{W}/{p}'), exist_ok=True); open(f'{W}/{p}', 'w').write(s)
PKG = 'import {\n  "fluxionlab/axiom",\n  "moonbitlang/core/async",\n  "moonbitlang/core/debug",\n}\n\nsupported_targets = "native+js"\n'
put('moon.work', 'members = [\n  "./axiom",\n  "./outsider",\n]\n')
put('outsider/moon.mod', 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
for p in ('direct', 'rules'):
    put(f'outsider/src/{p}/moon.pkg', PKG); put(f'outsider/src/{p}/lib.mbt', '///|\npub fn placeholder() -> Unit {\n  ()\n}\n')
COMMON = r'''
///|
fn text(s : String) -> @axiom.SqlValue { @axiom.SqlValue::Text(s) }

///|
fn create(name : String) -> @axiom.Interaction {
  @axiom.Interaction::public(
    name="Create" + name,
    action=@axiom.Action::new("Create" + name, kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new(name)),
  )
}

///|
fn custom(id : String, target : @axiom.BindingTarget, on : String) -> @axiom.ComputationBinding {
  @axiom.ComputationBinding::new(
    id=Some(id),
    target~,
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name=id, event_deps=[
        @axiom.EventDepSpec::new(id + "_on", on, mutation_type=@axiom.MutationEventKind::Create),
      ]),
    ),
  )
}

///|
fn handlers(
  f : async (@axiom.ComputationContext, @axiom.RecordMutationEvent) -> @axiom.ComputationOutput raise @axiom.RuntimeError,
) -> @axiom.CustomComputationHandlers {
  @axiom.CustomComputationHandlers::new(
    compute_full=Some(fn(_ctx, _hid, _deps) { @axiom.ComputationOutput::Skip }),
    apply_event=Some(async fn(ctx, ev, _h, _c) -> @axiom.ComputationOutput raise @axiom.RuntimeError { f(ctx, ev) }),
  )
}

///|
fn field(ev : @axiom.RecordMutationEvent, name : String) -> String {
  match ev.record {
    Some(r) => r.get(name).bind(@axiom.SqlValue::as_text).unwrap_or("")
    None => ""
  }
}

///|
async fn send(
  ctrl : @axiom.Controller,
  label : String,
  entity : String,
  payload : Map[String, @axiom.SqlValue],
) -> Unit {
  let res = try {
    let r = ctrl.dispatch("Create" + entity, @axiom.InteractionContext::new(payload~))
    match r.error {
      Some(e) => "refused: " + @debug.to_string(e)
      None => "accepted"
    }
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println(label + ": " + res)
}

///|
fn open(
  schema : @axiom.Schema,
  callbacks : @axiom.ComputationCallbacks,
  entities : Array[String],
) -> @axiom.Controller raise Error {
  let ctrl = @axiom.Controller::new(
    schema,
    @axiom.SqliteDriver::open_memory(),
    registry=@axiom.builtin_computation_registry(schema, callbacks=Some(callbacks)),
  )
  for e in entities {
    ctrl.register_action("Create" + e, async fn(w, i) { let _ = w.create_fact(e, i.payload) })
  }
  ctrl
}
'''
DIRECT = COMMON + r'''
///|
priv struct Fencer {
  unused : Unit
}

///|
impl @axiom.RuntimeHook for Fencer with fn after_propagation_before_finalize(_self, ctx, events) {
  for ev in events {
    if ev.record_name == "PHost" {
      let _ = ctx.advance_external_process_fence("ph_ep", ev.record_id, 999L, [])
    }
  }
  []
}

///|
impl @axiom.RuntimeHook for Fencer with fn on_setup(_self, _storage, _driver) { () }

///|
impl @axiom.RuntimeHook for Fencer with fn before_commit(_self, _tx, _events) { () }

///|
impl @axiom.RuntimeHook for Fencer with fn after_commit(_self, _tx_id, _events) { () }

///|
impl @axiom.RuntimeHook for Fencer with fn on_async_scheduled(_self, _ctx, _id, _target, _host, _args) { () }

///|
async test "direct" {
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "direct",
      entities=[
        @axiom.Entity::new(
          "PHost",
          properties=[
            @axiom.Property::string("k"),
            @axiom.Property::string("note", nullable=true),
            @axiom.Property::string("tag", nullable=true),
            @axiom.Property::int("fence", nullable=true),
          ],
          constraints=[@axiom.UniqueConstraint::new("uq_phost_k", ["k"])],
        ),
      ],
      interactions=[create("PHost")],
      computation_bindings=[
        custom("tag_calc", @axiom.BindingTarget::Property(record="PHost", property="tag"), "PHost"),
      ],
      external_processes=[
        @axiom.ExternalProcessSpec::new(
          name="ph_ep",
          host_entity="PHost",
          attempt_fence_property="fence",
          outbox_topic="ph.ep",
        ),
      ],
    ),
  ])
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers("tag_calc", handlers(async fn(ctx, _ev) raise @axiom.RuntimeError {
    let _ = ctx.ensure_group_host_by_key("PHost", ["k"], Map([("k", text("rogue")), ("note", text("rogue"))]))
    @axiom.ComputationOutput::Skip
  }))
  let ctrl = open(schema, cbs, ["PHost"])
  ctrl.register_hook(Fencer::{ unused: () })
  ctrl.setup()
  send(ctrl, "E1 N7 create one PHost", "PHost", Map([("k", text("own"))]))
  println(
    "E1 N7 PHost rows (k, fence): " +
    ctrl.find_records("PHost").map(fn(r) { @debug.to_string((r.get("k"), r.get("fence"))) }).join(" "),
  )
}
'''
RULES = COMMON + r'''
///|
async test "E3" {
  let link = fn(name : String, property : String) {
    @axiom.Relation::new(
      name=Some(name),
      source="Own",
      source_property=property,
      target="W",
      target_property=property + "_of",
      cardinality=@axiom.Cardinality::ManyToOne,
    )
  }
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "e3",
      entities=[
        @axiom.Entity::new("Trig", properties=[
          @axiom.Property::string("mode"),
          @axiom.Property::string("wid", nullable=true),
        ]),
        @axiom.Entity::new("Own", properties=[@axiom.Property::string("code")]),
        @axiom.Entity::new("W", properties=[@axiom.Property::string("label")]),
      ],
      relations=[link("OwnW", "w"), link("OwnW2", "w2")],
      interactions=[create("Trig"), create("W")],
      computation_bindings=[
        custom("own_calc", @axiom.BindingTarget::Entity("Own"), "Trig"),
        custom("link_calc", @axiom.BindingTarget::Relation("OwnW2"), "Trig"),
      ],
    ),
  ])
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers("link_calc", handlers(async fn(_ctx, _ev) raise @axiom.RuntimeError { @axiom.ComputationOutput::Skip }))
  cbs.register_custom_handlers("own_calc", handlers(async fn(ctx, ev) raise @axiom.RuntimeError {
    let mode = field(ev, "mode")
    let row = Map([("code", text(mode))])
    if mode != "none" {
      row.set(mode, text(field(ev, "wid")))
    }
    let _ = ctx.create_owned_entity("Own", row, [])
    @axiom.ComputationOutput::Skip
  }))
  let ctrl = open(schema, cbs, ["Trig", "W"])
  ctrl.setup()
  send(ctrl, "E3 seed W", "W", Map([("label", text("w"))]))
  let wid = ctrl.find_records("W")[0].id().unwrap()
  for mode in ["none", "w", "w2"] {
    send(ctrl, "E3 " + mode, "Trig", Map([("mode", text(mode)), ("wid", text(wid))]))
    println(
      "E3 after " + mode + ": Own=" + ctrl.find_records("Own").length().to_string() +
      " OwnW=" + ctrl.find_relations("OwnW").length().to_string() +
      " OwnW2=" + ctrl.find_relations("OwnW2").length().to_string(),
    )
  }
}

///|
async fn grouped(label : String, declared_host : Bool) -> Unit raise Error {
  let count = @axiom.ComputationBinding::new(
    id=Some("tag_calc"),
    target=@axiom.BindingTarget::Property(record="PHost", property="tag"),
    spec=@axiom.ComputationSpec::Count(@axiom.CountSpec::new(record_name="Src")),
    join_key=Some(
      @axiom.JoinKeySpec::equi_join([
        @axiom.KeyEquiJoinPair::new(host_property="k", source_property="hk"),
      ]),
    ),
    auto_create_host=true,
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "e4",
      entities=[
        @axiom.Entity::new(
          "PHost",
          properties=[@axiom.Property::string("k"), @axiom.Property::int("tag", nullable=true)],
          constraints=[@axiom.UniqueConstraint::new("uq_phost_k", ["k"])],
        ),
        @axiom.Entity::new("Src", properties=[@axiom.Property::string("hk")]),
      ],
      interactions=[create("Src")],
      computation_bindings=[
        if declared_host {
          count
        } else {
          custom("tag_calc", @axiom.BindingTarget::Property(record="PHost", property="tag"), "Src")
        },
      ],
    ),
  ])
  let ctrl = open(schema, @axiom.ComputationCallbacks::new(), ["Src"])
  if !declared_host {
    ctrl.register_custom_computation_binding_factory("tag_calc", fn(id, target, _binding) {
      @axiom.build_computation_handle_from_binding(id, target, count, schema=Some(schema))
    })
  }
  ctrl.setup()
  send(ctrl, label + " create Src", "Src", Map([("hk", text("zzz"))]))
  println(
    label + " Src rows=" + ctrl.find_records("Src").length().to_string() + " PHost rows=" +
    ctrl.find_records("PHost").map(fn(r) { @debug.to_string((r.get("k"), r.get("tag"))) }).join(" "),
  )
}

///|
async test "E4 and C4" {
  grouped("E4", false)
  grouped("C4 (declared by the schema)", true)
}
'''
put('outsider/src/direct/direct_test.mbt', DIRECT); put('outsider/src/rules/rules_test.mbt', RULES)
def moon(*a):
    r = subprocess.run(['moon', *a, '--target', target], cwd=W, env=ENV, capture_output=True, text=True)
    out = [l.rstrip() for l in (r.stdout + r.stderr).replace(W + '/', '').splitlines()]
    return r.returncode, out
def errors(out):  # each error with the source lines the compiler shows, warnings left out
    keep, on = [], False
    for l in out:
        if re.match(r'(Warning|Error)', l): on = l.startswith('Error')
        elif re.match(r'\S', l) and not re.match(r'[─╭╰│]', l): on = False
        if on and not re.fullmatch(r'[ │─╯╰]*', l): keep.append(l)
    return keep
print(f'# outsider51 on {rev} ({target})')
code, out = moon('check', 'outsider/src/direct')
print(f'== moon check of the package that makes the calls itself: exit {code}')
print('\n'.join(errors(out)) or '(no error)')
for p in ('direct', 'rules'):
    if p == 'direct' and code: continue
    c, out = moon('test', '-p', f'outsider/app/{p}')
    print(f'== moon test of package {p}: exit {c}')
    print('\n'.join(errors(out) + [l for l in out if re.match(r'(E1|E3|E4|C4|N7|Total)|\[.*failed', l)]))
