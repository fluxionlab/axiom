// Default precedence between a concrete input's own declaration and the
// `common_properties` declaration of a `MergedEntity` or `MergedRelation`.
//
// The runtime insert entry resolves `DefaultValueSpec::NowMs` itself, while the
// storage layer applies `DefaultValueSpec::Literal`. Both must pick the same
// declaration: the input's own declaration first, then the merged record's
// common declaration of the same name; the first declaration that carries a
// default decides. When one side is `NowMs` and the other `Literal`, a row
// inserted through the runtime without that column therefore receives the
// input's own default, and an input without its own declaration receives the
// common one.
//
// Helpers (`nmd_*`) come from `now_ms_default_insert_paths_test.mbt`.

///|
/// The clock value and the literal default; kept distinct so that a row shows
/// which declaration decided.
let mdp_clock_ms : Int64 = 17_000L

///|
let mdp_literal : Int64 = 5L

///|
fn mdp_stamp(spec : @core.DefaultValueSpec) -> @core.Property {
  @core.Property::int("stamped_at", nullable=true, default_value=Some(spec))
}

///|
fn mdp_now() -> @core.DefaultValueSpec {
  @core.DefaultValueSpec::NowMs
}

///|
fn mdp_lit() -> @core.DefaultValueSpec {
  @core.DefaultValueSpec::literal(Json::number(mdp_literal.to_double()))
}

///|
/// Merged entity `<tag>Merged` over `<tag>Own` (declares `stamped_at` itself
/// with `own`) and `<tag>Plain` (no own declaration); the merged record
/// declares `stamped_at` with `common`. Inserts one row into each input through
/// `Controller::create_fact` without `stamped_at` and returns
/// `<own rows>|<plain rows>`.
async fn mdp_entity_case(
  drv : &@driver.DatabaseDriver,
  tag : String,
  own : @core.DefaultValueSpec,
  common : @core.DefaultValueSpec,
) -> String {
  let own_name = tag + "Own"
  let plain_name = tag + "Plain"
  let with_own = @core.Entity::new(own_name, properties=[
    @core.Property::string("label"),
    mdp_stamp(own),
  ])
  let plain = @core.Entity::new(plain_name, properties=[
    @core.Property::string("label"),
  ])
  let merged = @core.Entity::merged(
    tag + "Merged",
    input_entities=[own_name, plain_name],
    common_properties=[mdp_stamp(common)],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("mdp_entity_" + tag, entities=[
      with_own, plain, merged,
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=mdp_clock_ms)
  let ctrl = @computations.new_controller(schema, drv, clock~)
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(own_name, nmd_fields("own", "default"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(plain_name, nmd_fields("plain", "default"))
  nmd_rows(ctrl, own_name) + "|" + nmd_rows(ctrl, plain_name)
}

///|
/// Merged relation `<tag>Merged` over `<tag>Own` (declares `stamped_at` itself
/// with `own`) and `<tag>Plain` (no own declaration); the merged relation
/// declares `stamped_at` with `common`. Inserts one link into each input
/// through `Controller::create_relation` without `stamped_at` and returns
/// `<own links>|<plain links>`.
async fn mdp_relation_case(
  drv : &@driver.DatabaseDriver,
  tag : String,
  own : @core.DefaultValueSpec,
  common : @core.DefaultValueSpec,
) -> String {
  let node_name = tag + "Node"
  let own_name = tag + "Own"
  let plain_name = tag + "Plain"
  let node = @core.Entity::new(node_name, properties=[
    @core.Property::string("label"),
  ])
  let with_own = @core.Relation::new(
    name=Some(own_name),
    source=node_name,
    source_property="ownOut",
    target=node_name,
    target_property="ownIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label"), mdp_stamp(own)],
  )
  let plain = @core.Relation::new(
    name=Some(plain_name),
    source=node_name,
    source_property="plainOut",
    target=node_name,
    target_property="plainIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label")],
  )
  let merged = @core.Relation::merged(
    name=tag + "Merged",
    source=node_name,
    source_property="allOut",
    target=node_name,
    target_property="allIn",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=[own_name, plain_name],
    common_properties=[mdp_stamp(common)],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("mdp_relation_" + tag, entities=[node], relations=[
      with_own, plain, merged,
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=mdp_clock_ms)
  let ctrl = @computations.new_controller(schema, drv, clock~)
  ctrl.setup()
  let ids : Array[String] = []
  for i in 0..<3 {
    ids.push(
      ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(node_name, Map([("label", nmd_text("n-" + i.to_string()))]))
      .id()
      .unwrap(),
    )
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      own_name,
      ids[0],
      ids[1],
      properties=nmd_fields("own", "default"),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      plain_name,
      ids[0],
      ids[2],
      properties=nmd_fields("plain", "default"),
    )
  nmd_rows(ctrl, own_name, relation=true) +
  "|" +
  nmd_rows(ctrl, plain_name, relation=true)
}

///|
/// The two combinations, each on its own database: own `NowMs` over common
/// `Literal`, and own `Literal` over common `NowMs`. In both, the input's own
/// declaration decides and the input without one takes the common declaration.
fn mdp_combinations() -> Array[
  (String, @core.DefaultValueSpec, @core.DefaultValueSpec, String),
] {
  let clock = mdp_clock_ms.to_string()
  let literal = mdp_literal.to_string()
  [
    ("NowOverLit", mdp_now(), mdp_lit(), "own=" + clock + "|plain=" + literal),
    ("LitOverNow", mdp_lit(), mdp_now(), "own=" + literal + "|plain=" + clock),
  ]
}

///|
async test "merged default precedence: input's own declaration over merged entity common property (sqlite)" {
  for c in mdp_combinations() {
    let (tag, own, common, expected) = c
    nmd_on_sqlite(async fn(drv) {
      assert_eq(mdp_entity_case(drv, "MdpEnt" + tag, own, common), expected)
    })
  }
}

///|
async test "merged default precedence: input's own declaration over merged entity common property (pg)" {
  for c in mdp_combinations() {
    let (tag, own, common, expected) = c
    nmd_on_pg("mdp_ent_" + tag.to_lower(), async fn(drv) {
      assert_eq(mdp_entity_case(drv, "MdpEnt" + tag, own, common), expected)
    })
  }
}

///|
async test "merged default precedence: input's own declaration over merged relation common property (sqlite)" {
  for c in mdp_combinations() {
    let (tag, own, common, expected) = c
    nmd_on_sqlite(async fn(drv) {
      assert_eq(mdp_relation_case(drv, "MdpRel" + tag, own, common), expected)
    })
  }
}

///|
async test "merged default precedence: input's own declaration over merged relation common property (pg)" {
  for c in mdp_combinations() {
    let (tag, own, common, expected) = c
    nmd_on_pg("mdp_rel_" + tag.to_lower(), async fn(drv) {
      assert_eq(mdp_relation_case(drv, "MdpRel" + tag, own, common), expected)
    })
  }
}
