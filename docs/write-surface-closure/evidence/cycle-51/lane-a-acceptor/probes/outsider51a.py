#!/usr/bin/env python3
# Cycle 51 lane A acceptor: contract 1 A (8), from a module outside axiom. A handle of an application, admitted for its declared
# target, tries to (E1/E4) create a row of the entity its column is on, (E3) create, update or upsert its own rows with the
# foreign key of a relation, once of a relation without a computation (Plain) and once of one another computation owns (Linked).
# Written before the worker's outsider51.py was opened. usage (repo root): python3 -I outsider51a.py <rev> <native|js> <workdir>
import os, re, shutil, subprocess, sys
rev, target, W = sys.argv[1:4]
ENV = dict(os.environ)
if target == 'js': ENV['NODE_PATH'] = os.path.join(os.getcwd(), 'node_modules')
shutil.rmtree(W, ignore_errors=True); os.makedirs(W + '/outsider/src/x'); os.makedirs(W + '/axiom')
subprocess.run(f'git archive {rev} | tar -x -C {W}/axiom', shell=True, check=True)
open(W + '/moon.work', 'w').write('members = [\n  "./axiom",\n  "./outsider",\n]\n')
open(W + '/outsider/moon.mod', 'w').write('name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n')
BASE = ['fluxionlab/axiom/' + p for p in ('storage', 'runtime', 'driver', 'core', 'computations')] + ['moonbitlang/core/async', 'moonbitlang/core/debug']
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
    mine = [e for e in errs if e[1].endswith('outsider/src/x/main.mbt')]
    internal = [l.strip()[:160] for l in out.split('\n') if 'internal' in l and 'rror' in l or 'cannot import' in l.lower()]
    print(f'{name}: exit {p.returncode}, errors in attacker code {[(e[0], int(e[2])) for e in mine]}, elsewhere {len(errs) - len(mine)} {internal[:1]}')
sha = subprocess.run(['git', 'rev-parse', '--short', rev], capture_output=True, text=True).stdout.strip()
print(f'# {sha} {target}')
G = lambda args: '///|\npub async fn go(ctx : @runtime.ComputationContext) -> Unit raise {\n  ignore(ctx.' + args + ')\n}\n'
K = ['fluxionlab/axiom/internal/kernel']
check('host row, no capability', G('ensure_group_host_by_key("Out", ["code"], Map([]))'))
check('host row, minted capability', G('ensure_group_host_by_key(@kernel.Cap::mint(), "Out", ["code"], Map([]))'), K)
check('fence, no capability', G('advance_external_process_fence("p", "o1", 5L, [])'))
check('fence, minted capability', G('advance_external_process_fence(@kernel.Cap::mint(), "p", "o1", 5L, [])'), K)
check('control: owned create compiles', G('create_owned_entity("Out", Map([]), [])'))
RUN = r'''
///|
priv struct H {
  hid : String
  t : @runtime.ComputationTarget
}

///|
impl @runtime.ComputationHandle for H with fn id(self) { self.hid }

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
impl @runtime.ComputationHandle for H with fn resolve_target_ids(self, _ctx, _e) { if self.hid == "col" { ["x"] } else { [] } }

///|
impl @runtime.ComputationHandle for H with fn compute_full(_self, _ctx, _id) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for H with fn compute_incremental(_self, _ctx, _e, _id, _v) { @runtime.ComputationOutput::Skip }

///|
impl @runtime.ComputationHandle for H with fn apply_event(self, ctx, ev, _id, _v) {
  let get = fn(k : String) { ev.record.bind(r => r.get(k)).bind(@driver.SqlValue::as_text).unwrap_or("") }
  let (mode, peer) = (get("mode"), get("peer"))
  let text = fn(s : String) { @driver.SqlValue::Text(s) }
  let sink : Array[@storage.RecordMutationEvent] = []
  match (self.hid, mode) {
    ("rows", "own") => ignore(ctx.create_owned_entity("Out", Map([("code", text("a"))]), sink))
    ("rows", "create-plain") => ignore(ctx.create_owned_entity("Out", Map([("code", text("b")), ("plain", text(peer))]), sink))
    ("rows", "create-linked") => ignore(ctx.create_owned_entity("Out", Map([("code", text("b")), ("linked", text(peer))]), sink))
    ("rows", "update-plain") => ignore(ctx.update_owned_entity("Out", @storage.MatchExp::All, Map([("plain", text(peer))]), sink))
    ("rows", "upsert-linked") => ignore(ctx.upsert_owned_entity_by_key("Out", ["code"], Map([("code", text("a")), ("linked", text(peer))]), sink))
    ("rows", "own-column-of-other") => ignore(ctx.create_owned_entity("Out", Map([("code", text("b")), ("tag", text("t"))]), sink))
    ("col", "column-owner-creates") => ignore(ctx.create_owned_entity("Out", Map([("code", text("c"))]), sink))
    _ => ()
  }
  @runtime.ComputationOutput::Skip
}

///|
async test "attack" {
  let bind = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(id=Some(id), target~, spec=@core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name=id, event_deps=[@core.EventDepSpec::new("src", "Src", mutation_type=@core.MutationEventKind::Create)])))
  }
  let rel = fn(name : String, p : String) {
    @core.Relation::new(name=Some(name), source="Out", source_property=p, target="Peer", target_property=p + "_of", cardinality=@core.Cardinality::ManyToOne)
  }
  let create = fn(name : String, e : String) {
    @core.Interaction::public(name~, action=@core.Action::new(name, kind=@core.ActionKind::Create), data=Some(@core.Data::new(e)))
  }
  let schema = @core.Schema::compile([@core.SchemaModule::new("x",
    entities=[
      @core.Entity::new("Src", properties=[@core.Property::string("mode"), @core.Property::string("peer", nullable=true)]),
      @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
      @core.Entity::new("Out", properties=[@core.Property::string("code"), @core.Property::string("tag", nullable=true)],
        constraints=[@core.UniqueConstraint::new("out_code", ["code"])]),
    ],
    relations=[rel("Plain", "plain"), rel("Linked", "linked")],
    interactions=[create("CreateSrc", "Src"), create("CreatePeer", "Peer")],
    computation_bindings=[bind("rows", Entity("Out")), bind("col", Property(record="Out", property="tag")), bind("links", Relation("Linked"))],
  )])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, registry=@computations.builtin_computation_registry(schema))
  for id in ["rows", "col", "links"] {
    ctrl.register_custom_computation_factory(id, fn(i, t, _s) { H::{ hid: i, t } })
  }
  ctrl.register_action("CreateSrc", async fn(wctx, ictx) { let _ = wctx.create_fact("Src", ictx.payload) })
  ctrl.register_action("CreatePeer", async fn(wctx, ictx) { let _ = wctx.create_fact("Peer", ictx.payload) })
  ctrl.setup()
  let text = fn(s : String) { @driver.SqlValue::Text(s) }
  let _ = ctrl.dispatch("CreatePeer", @runtime.InteractionContext::new(payload=Map([("label", text("p"))])))
  let peer = ctrl.find_records("Peer")[0].id().unwrap_or("")
  for mode in ["own", "create-plain", "create-linked", "update-plain", "upsert-linked", "own-column-of-other", "column-owner-creates"] {
    let r = try {
      let _ = ctrl.dispatch("CreateSrc", @runtime.InteractionContext::new(payload=Map([("mode", text(mode)), ("peer", text(peer))])))
      "accepted"
    } catch { e => @debug.to_string(e) }
    println("R " + mode + ": " + r.split("\n").map(s => s.trim(chars=" ").to_owned()).collect().join(" ") + "; Out " + ctrl.find_records("Out").length().to_string() +
      " Plain " + ctrl.find_relations("Plain").length().to_string() + " Linked " + ctrl.find_relations("Linked").length().to_string())
  }
  driver.close()
}
'''
setup(RUN, test=True)
p = subprocess.run(['moon', 'test', '--target', target, '-p', 'outsider/app/x'], cwd=W, env=ENV, capture_output=True, text=True)
out = re.sub(r'\x1b\[[0-9;]*m', '', p.stdout + p.stderr)
lines = [l for l in out.splitlines() if l.startswith('R ') or l.startswith('Total')]
print('\n'.join(l[:300] for l in lines) if any(l.startswith('R ') for l in lines) else out[-3000:])
