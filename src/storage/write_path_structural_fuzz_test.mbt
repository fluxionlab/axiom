///|
#derive(Eq)
priv enum WpFault {
  NoFault
  DropEvent
  PhantomDeleteEvent
  StripRelationDeleteEndpoint
  CorruptPairingRead
  CorruptFilteredViewTruth
  DegradeBlindUpdateToPreSelect
  SkipCheckViolationClassification
  CorruptDecimalCheckInvariant
}

///|
priv struct WpRelSpec {
  name : String
  source : String
  source_prop : String
  target : String
  target_prop : String
  cardinality : @core.Cardinality
  is_symmetric : Bool
  has_props : Bool
  is_join_table : Bool
  is_merged_input : Bool
  is_merged_union : Bool
}

///|
priv struct WpSchemaConfig {
  schema : @core.Schema
  plain_entities : Array[String]
  merged_inputs : Array[String]
  filtered_entities : Array[String]
  has_linked_high_e0 : Bool
  r0_filter_by_weight : Bool
  r0_spec : WpRelSpec
  r1_spec : WpRelSpec
  r2_spec : WpRelSpec
  r3_spec : WpRelSpec
  mr_a_spec : WpRelSpec
  mr_b_spec : WpRelSpec
  all_base_rels : Array[WpRelSpec]
  filtered_rels : Array[String]
}

///|
fn pick_cardinality(rng : FuzzRng) -> @core.Cardinality {
  match rng.next_int(4) {
    0 => @core.Cardinality::OneToOne
    1 => @core.Cardinality::OneToMany
    2 => @core.Cardinality::ManyToOne
    _ => @core.Cardinality::ManyToMany
  }
}

///|
fn build_wp_fuzz_schema(
  rng : FuzzRng,
) -> WpSchemaConfig raise @core.SchemaError {
  let avail_check = @core.CheckConstraint::new(
    "avail_ge_zero",
    @core.ScalarExpr::Compare(
      op=@core.ScalarCompareOp::Gte,
      lhs=@core.ScalarExpr::Column("balance"),
      rhs=@core.ScalarExpr::Column("reserved"),
    ),
  )
  let e0 = @core.Entity::new(
    "WpE0",
    properties=[
      @core.Property::string(
        "label",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("init")),
        ),
      ),
      @core.Property::int("score", nullable=true),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
      @core.Property::decimal("reserved", precision=18, scale=6, nullable=true),
    ],
    check_constraints=[avail_check],
  )
  let e1 = @core.Entity::new("WpE1", properties=[
    @core.Property::string(
      "label",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("init"))),
    ),
    @core.Property::int("score", nullable=true),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
  ])
  let e2 = @core.Entity::new(
    "WpE2",
    properties=[
      @core.Property::string(
        "label",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("init")),
        ),
      ),
      @core.Property::int("score", nullable=true),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
      @core.Property::decimal("reserved", precision=18, scale=6, nullable=true),
    ],
    check_constraints=[avail_check],
  )

  let input_a = @core.Entity::new("WpInputA", properties=[
    @core.Property::string(
      "label",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("a_def"))),
    ),
    @core.Property::int("score", nullable=true),
    @core.Property::string(
      "tagA",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("ta0"))),
    ),
  ])
  let input_b = @core.Entity::new("WpInputB", properties=[
    @core.Property::string(
      "label",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("b_def"))),
    ),
    @core.Property::int("score", nullable=true),
    @core.Property::string(
      "tagB",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("tb0"))),
    ),
  ])
  let union_ent = @core.Entity::merged(
    "WpUnion",
    input_entities=["WpInputA", "WpInputB"],
    common_properties=[
      @core.Property::string("label"),
      @core.Property::int("score", nullable=true),
    ],
  )

  let high_e0 = @core.Entity::filtered(
    "WpHighE0",
    base_entity="WpE0",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )
  let nested_high_e0 = @core.Entity::filtered(
    "WpNestedHighE0",
    base_entity="WpHighE0",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let high_union = @core.Entity::filtered(
    "WpHighUnion",
    base_entity="WpUnion",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )
  let high_input_a = @core.Entity::filtered(
    "WpHighInputA",
    base_entity="WpInputA",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )

  // R0: WpE0 -> WpE1
  let r0_card = pick_cardinality(rng)
  let r0_has_props = rng.chance(1, 2)
  let r0_reliance = (
      r0_card == @core.Cardinality::OneToOne ||
      r0_card == @core.Cardinality::OneToMany
    ) &&
    rng.chance(1, 2)
  let r0_props : Array[@core.Property] = if r0_has_props {
    [
      @core.Property::int("weight", nullable=true),
      @core.Property::string("note", nullable=true),
    ]
  } else {
    []
  }
  let r0 = @core.Relation::new(
    name=Some("WpR0"),
    source="WpE0",
    source_property="r0_src",
    target="WpE1",
    target_property="r0_tgt",
    cardinality=r0_card,
    is_target_reliance=r0_reliance,
    properties=r0_props,
  )
  let r0_is_jt = r0_card == @core.Cardinality::ManyToMany || r0_has_props
  let r0_spec : WpRelSpec = {
    name: "WpR0",
    source: "WpE0",
    source_prop: "r0_src",
    target: "WpE1",
    target_prop: "r0_tgt",
    cardinality: r0_card,
    is_symmetric: false,
    has_props: r0_has_props,
    is_join_table: r0_is_jt,
    is_merged_input: false,
    is_merged_union: false,
  }

  // R1: WpE1 -> WpE2
  let r1_card = pick_cardinality(rng)
  let r1_has_props = rng.chance(1, 2)
  let r1_reliance = (
      r1_card == @core.Cardinality::OneToOne ||
      r1_card == @core.Cardinality::OneToMany
    ) &&
    rng.chance(1, 2)
  let r1_props : Array[@core.Property] = if r1_has_props {
    [@core.Property::int("weight", nullable=true)]
  } else {
    []
  }
  let r1 = @core.Relation::new(
    name=Some("WpR1"),
    source="WpE1",
    source_property="r1_src",
    target="WpE2",
    target_property="r1_tgt",
    cardinality=r1_card,
    is_target_reliance=r1_reliance,
    properties=r1_props,
  )
  let r1_is_jt = r1_card == @core.Cardinality::ManyToMany || r1_has_props
  let r1_spec : WpRelSpec = {
    name: "WpR1",
    source: "WpE1",
    source_prop: "r1_src",
    target: "WpE2",
    target_prop: "r1_tgt",
    cardinality: r1_card,
    is_symmetric: false,
    has_props: r1_has_props,
    is_join_table: r1_is_jt,
    is_merged_input: false,
    is_merged_union: false,
  }

  // R2: self-relation (50% symmetric n:n on WpE0, 25% n:1 tree on WpE2, 25% 1:1 on WpE2)
  let r2_mode = rng.next_int(4)
  let (r2, r2_spec) = if r2_mode < 2 {
    let sym_has_props = rng.chance(1, 2)
    let sym_props : Array[@core.Property] = if sym_has_props {
      [@core.Property::int("rank", nullable=true)]
    } else {
      []
    }
    let rel = @core.Relation::new(
      name=Some("WpR2"),
      source="WpE0",
      source_property="sym_peers",
      target="WpE0",
      target_property="sym_peers",
      cardinality=@core.Cardinality::ManyToMany,
      is_symmetric=true,
      properties=sym_props,
    )
    let spec : WpRelSpec = {
      name: "WpR2",
      source: "WpE0",
      source_prop: "sym_peers",
      target: "WpE0",
      target_prop: "sym_peers",
      cardinality: @core.Cardinality::ManyToMany,
      is_symmetric: true,
      has_props: sym_has_props,
      is_join_table: true,
      is_merged_input: false,
      is_merged_union: false,
    }
    (rel, spec)
  } else if r2_mode == 2 {
    let rel = @core.Relation::new(
      name=Some("WpR2"),
      source="WpE2",
      source_property="parent",
      target="WpE2",
      target_property="children",
      cardinality=@core.Cardinality::ManyToOne,
    )
    let spec : WpRelSpec = {
      name: "WpR2",
      source: "WpE2",
      source_prop: "parent",
      target: "WpE2",
      target_prop: "children",
      cardinality: @core.Cardinality::ManyToOne,
      is_symmetric: false,
      has_props: false,
      is_join_table: false,
      is_merged_input: false,
      is_merged_union: false,
    }
    (rel, spec)
  } else {
    let r2_rel = rng.chance(1, 2)
    let rel = @core.Relation::new(
      name=Some("WpR2"),
      source="WpE2",
      source_property="buddy",
      target="WpE2",
      target_property="buddy_of",
      cardinality=@core.Cardinality::OneToOne,
      is_target_reliance=r2_rel,
    )
    let spec : WpRelSpec = {
      name: "WpR2",
      source: "WpE2",
      source_prop: "buddy",
      target: "WpE2",
      target_prop: "buddy_of",
      cardinality: @core.Cardinality::OneToOne,
      is_symmetric: false,
      has_props: false,
      is_join_table: false,
      is_merged_input: false,
      is_merged_union: false,
    }
    (rel, spec)
  }

  // R3: WpE2 -> WpUnion (50% ManyToOne InlineFK, 50% ManyToMany JoinTable)
  let r3_card = if rng.chance(1, 2) {
    @core.Cardinality::ManyToOne
  } else {
    @core.Cardinality::ManyToMany
  }
  let r3 = @core.Relation::new(
    name=Some("WpR3"),
    source="WpE2",
    source_property="union_ref",
    target="WpUnion",
    target_property="e2_refs",
    cardinality=r3_card,
  )
  let r3_spec : WpRelSpec = {
    name: "WpR3",
    source: "WpE2",
    source_prop: "union_ref",
    target: "WpUnion",
    target_prop: "e2_refs",
    cardinality: r3_card,
    is_symmetric: false,
    has_props: false,
    is_join_table: r3_card == @core.Cardinality::ManyToMany,
    is_merged_input: false,
    is_merged_union: false,
  }

  // FilteredRelation over WpR0
  let r0_filter_by_weight = r0_has_props
  let fr0_match = if r0_filter_by_weight {
    @core.BoolExp::atom("weight", @core.MatchOp::gte(Json::number(5.0)))
  } else {
    @core.BoolExp::atom("source.score", @core.MatchOp::gte(Json::number(5.0)))
  }
  let fr0 = @core.Relation::filtered(
    name="WpFilteredR0",
    base_relation="WpR0",
    source="WpE0",
    source_property="fr_r0_src",
    target="WpE1",
    target_property="fr_r0_tgt",
    cardinality=r0_card,
    match_exp=fr0_match,
  )

  // MergedRelation WpMrA + WpMrB -> WpMrUnion + FilteredRelation WpHighMrUnion
  let mr_a = @core.Relation::new(
    name=Some("WpMrA"),
    source="WpE0",
    source_property="mra_src",
    target="WpE1",
    target_property="mra_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("weight", nullable=true),
      @core.Property::string(
        "kindA",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::literal(Json::string("ka0"))),
      ),
    ],
  )
  let mr_b = @core.Relation::new(
    name=Some("WpMrB"),
    source="WpE0",
    source_property="mrb_src",
    target="WpE1",
    target_property="mrb_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("weight", nullable=true),
      @core.Property::string(
        "kindB",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::literal(Json::string("kb0"))),
      ),
    ],
  )
  let mr_union = @core.Relation::merged(
    name="WpMrUnion",
    input_relations=["WpMrA", "WpMrB"],
    source="WpE0",
    source_property="mru_src",
    target="WpE1",
    target_property="mru_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    common_properties=[@core.Property::int("weight", nullable=true)],
  )
  let high_mr_union = @core.Relation::filtered(
    name="WpHighMrUnion",
    base_relation="WpMrUnion",
    source="WpE0",
    source_property="hmru_src",
    target="WpE1",
    target_property="hmru_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "weight",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )

  let mr_a_spec : WpRelSpec = {
    name: "WpMrA",
    source: "WpE0",
    source_prop: "mra_src",
    target: "WpE1",
    target_prop: "mra_tgt",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
    is_join_table: true,
    is_merged_input: true,
    is_merged_union: false,
  }
  let mr_b_spec : WpRelSpec = {
    name: "WpMrB",
    source: "WpE0",
    source_prop: "mrb_src",
    target: "WpE1",
    target_prop: "mrb_tgt",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
    is_join_table: true,
    is_merged_input: true,
    is_merged_union: false,
  }
  let mr_union_spec : WpRelSpec = {
    name: "WpMrUnion",
    source: "WpE0",
    source_prop: "mru_src",
    target: "WpE1",
    target_prop: "mru_tgt",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
    is_join_table: true,
    is_merged_input: false,
    is_merged_union: true,
  }

  let entities : Array[@core.Entity] = [
    e0, e1, e2, input_a, input_b, union_ent, high_e0, nested_high_e0, high_union,
    high_input_a,
  ]
  let filtered_entities : Array[String] = [
    "WpHighE0", "WpNestedHighE0", "WpHighUnion", "WpHighInputA",
  ]
  let has_linked_high_e0 = r0_card == @core.Cardinality::ManyToOne ||
    r0_card == @core.Cardinality::OneToOne
  if has_linked_high_e0 {
    let linked_high_e0 = @core.Entity::filtered(
      "WpLinkedHighE0",
      base_entity="WpE0",
      match_exp=@core.BoolExp::atom(
        "r0_src.score",
        @core.MatchOp::gte(Json::number(5.0)),
      ),
    )
    entities.push(linked_high_e0)
    filtered_entities.push("WpLinkedHighE0")
  }

  let schema = @core.Schema::new(entities~, relations=[
    r0, r1, r2, r3, fr0, mr_a, mr_b, mr_union, high_mr_union,
  ])
  {
    schema,
    plain_entities: ["WpE0", "WpE1", "WpE2"],
    merged_inputs: ["WpInputA", "WpInputB"],
    filtered_entities,
    has_linked_high_e0,
    r0_filter_by_weight,
    r0_spec,
    r1_spec,
    r2_spec,
    r3_spec,
    mr_a_spec,
    mr_b_spec,
    all_base_rels: [
      r0_spec, r1_spec, r2_spec, r3_spec, mr_a_spec, mr_b_spec, mr_union_spec,
    ],
    filtered_rels: ["WpFilteredR0", "WpHighMrUnion"],
  }
}

///|
priv struct WpSnapshot {
  rows : Map[String, Map[String, Map[String, @driver.SqlValue]]]
}

///|
fn WpSnapshot::all_entity_names(cfg : WpSchemaConfig) -> Array[String] {
  let out : Array[String] = []
  for n in cfg.plain_entities {
    out.push(n)
  }
  out.push("WpUnion")
  for n in cfg.merged_inputs {
    out.push(n)
  }
  for n in cfg.filtered_entities {
    out.push(n)
  }
  out
}

///|
fn WpSnapshot::all_relation_names(cfg : WpSchemaConfig) -> Array[String] {
  let out : Array[String] = []
  for r in cfg.all_base_rels {
    out.push(r.name)
  }
  for n in cfg.filtered_rels {
    out.push(n)
  }
  out
}

///|
fn wp_link_key(rec : @storage.Record) -> String {
  match rec.id() {
    Some(id) => id
    None => {
      let sid = rec.get("source_id").bind(fn(v) { v.as_text() }).unwrap_or("")
      let tid = rec.get("target_id").bind(fn(v) { v.as_text() }).unwrap_or("")
      sid + "->" + tid
    }
  }
}

///|
fn fuzz_dedup_sorted(xs : Array[String]) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  for x in xs {
    if !seen.contains(x) {
      seen.set(x, true)
      out.push(x)
    }
  }
  out.sort()
  out
}

///|
async fn take_wp_snapshot(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  cfg : WpSchemaConfig,
  label~ : String = "",
) -> WpSnapshot {
  let rows : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([])
  for ename in WpSnapshot::all_entity_names(cfg) {
    let recs = storage.find(driver, ename, query=@storage.AttributeQuery::All)
    let m : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for rec in recs {
      let id = rec.id().unwrap()
      if m.contains(id) {
        fail(
          label + " [unique-id] duplicate entity id '" + id + "' in " + ename,
        )
      }
      let cp : Map[String, @driver.SqlValue] = Map([])
      rec.fields.each(fn(k, v) { cp.set(k, v) })
      m.set(id, cp)
    }
    rows.set(ename, m)
  }
  for rname in WpSnapshot::all_relation_names(cfg) {
    let recs = storage.find_relations(driver, rname)
    let m : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for rec in recs {
      let id = wp_link_key(rec)
      if m.contains(id) {
        fail(
          label + " [unique-id] duplicate relation id '" + id + "' in " + rname,
        )
      }
      let cp : Map[String, @driver.SqlValue] = Map([])
      rec.fields.each(fn(k, v) { cp.set(k, v) })
      m.set(id, cp)
    }
    rows.set(rname, m)
  }
  { rows, }
}

///|
fn wp_record_field(
  rec_opt : @storage.Record?,
  key : String,
) -> @driver.SqlValue? {
  match rec_opt {
    Some(r) => r.fields.get(key)
    None => None
  }
}

///|
fn wp_event_endpoint(
  ev : @storage.RecordMutationEvent,
  key : String,
) -> String? {
  match wp_record_field(ev.record, key) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ =>
      match wp_record_field(ev.old_record, key) {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        _ => None
      }
  }
}

///|
fn assert_wp_events_explain_diff(
  before : WpSnapshot,
  after : WpSnapshot,
  raw_events : Array[@storage.RecordMutationEvent],
  cfg : WpSchemaConfig,
  label : String,
  fault : WpFault,
) -> Unit raise {
  let events : Array[@storage.RecordMutationEvent] = []
  for ev in raw_events {
    events.push(ev)
  }
  if fault == WpFault::DropEvent && events.length() > 0 {
    let _ = events.remove(0)
  } else if fault == WpFault::PhantomDeleteEvent {
    events.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Delete,
        record_name="WpE0",
        record_id="__phantom_id__",
        record=None,
        old_record=None,
        changed_keys=[],
      ),
    )
  } else if fault == WpFault::StripRelationDeleteEndpoint {
    for i = 0; i < events.length(); i = i + 1 {
      let ev = events[i]
      let mut is_jt_rel = false
      for r in cfg.all_base_rels {
        if r.name == ev.record_name && r.is_join_table && !r.is_merged_input {
          is_jt_rel = true
        }
      }
      if is_jt_rel && ev.kind == @core.MutationEventKind::Delete {
        let stripped : Map[String, @driver.SqlValue] = Map([])
        stripped.set("id", @driver.SqlValue::Text(ev.record_id))
        events[i] = @storage.RecordMutationEvent::new(
          kind=@core.MutationEventKind::Delete,
          record_name=ev.record_name,
          record_id=ev.record_id,
          record=None,
          old_record=Some(@storage.Record::new(fields=stripped)),
          changed_keys=[],
        )
        break
      }
    }
  }

  // 0. Zero synthetic "__*" internal event leakage
  for ev in events {
    if ev.record_name.has_prefix("__") {
      fail(
        label +
        " [synthetic-leak] emitted forbidden synthetic event for '" +
        ev.record_name +
        "'",
      )
    }
  }

  // Classify each tracked record name:
  // - full_entities: plain entities + WpUnion (full Create/Update/Delete + payload + changed_keys)
  // - view_entities: merged_inputs + filtered_entities (membership Create/Delete + no phantoms)
  // - full_jt_rels: JoinTable base rels + WpMrUnion (full Create/Update/Delete + endpoints + changed_keys)
  // - view_rels: merged rel inputs (WpMrA, WpMrB) + filtered_rels (membership Create/Delete + no phantoms)
  // - inline_base_rels: InlineFK base rels (represented via host entity FK column updates; skip base rel event check)
  let full_check_names : Map[String, Bool] = Map([])
  let view_check_names : Map[String, Bool] = Map([])
  let is_rel_full_names : Map[String, Bool] = Map([])

  for n in cfg.plain_entities {
    full_check_names.set(n, true)
  }
  full_check_names.set("WpUnion", true)
  for n in cfg.merged_inputs {
    view_check_names.set(n, true)
  }
  for n in cfg.filtered_entities {
    view_check_names.set(n, true)
  }
  for r in cfg.all_base_rels {
    if r.is_join_table {
      if r.is_merged_input {
        view_check_names.set(r.name, true)
      } else {
        full_check_names.set(r.name, true)
        is_rel_full_names.set(r.name, true)
      }
    }
  }
  for n in cfg.filtered_rels {
    view_check_names.set(n, true)
  }

  let check_names : Array[String] = []
  full_check_names.each(fn(k, _v) { check_names.push(k) })
  view_check_names.each(fn(k, _v) { check_names.push(k) })

  for name in check_names {
    let is_full = full_check_names.contains(name)
    let is_rel_full = is_rel_full_names.contains(name)
    let before_map = before.rows.get(name).unwrap()
    let after_map = after.rows.get(name).unwrap()

    let create_ids : Map[String, @storage.RecordMutationEvent] = Map([])
    let delete_ids : Map[String, @storage.RecordMutationEvent] = Map([])
    let update_events_by_id : Map[String, Array[@storage.RecordMutationEvent]] = Map([],
    )
    let delete_events : Array[@storage.RecordMutationEvent] = []
    let update_events : Array[@storage.RecordMutationEvent] = []

    for ev in events {
      if ev.record_name != name {
        continue
      }
      match ev.kind {
        @core.MutationEventKind::Create => create_ids.set(ev.record_id, ev)
        @core.MutationEventKind::Delete => {
          delete_ids.set(ev.record_id, ev)
          delete_events.push(ev)
        }
        @core.MutationEventKind::Update => {
          update_events.push(ev)
          match update_events_by_id.get(ev.record_id) {
            Some(arr) => arr.push(ev)
            None => update_events_by_id.set(ev.record_id, [ev])
          }
        }
        @core.MutationEventKind::Any => ()
      }
    }

    // 1. Every newly appearing id MUST have a Create event
    for id, after_fields in after_map {
      if !before_map.contains(id) {
        match create_ids.get(id) {
          None => {
            let ev_summary = events
              .map(fn(e) {
                let k = match e.kind {
                  @core.MutationEventKind::Create => "C"
                  @core.MutationEventKind::Update => "U"
                  @core.MutationEventKind::Delete => "D"
                  @core.MutationEventKind::Any => "A"
                }
                k + ":" + e.record_name + "#" + e.record_id
              })
              .join(",")
            fail(
              label +
              " [event-completeness] " +
              name +
              "#" +
              id +
              " appeared in storage but has NO Create event (events=[" +
              ev_summary +
              "])",
            )
          }
          Some(cev) =>
            if is_full {
              match cev.record {
                None =>
                  fail(
                    label +
                    " [event-completeness] " +
                    name +
                    "#" +
                    id +
                    " Create event has None record payload",
                  )
                Some(crec) =>
                  for fk, fv in after_fields {
                    if !fv.is_null() {
                      let pv = crec.fields
                        .get(fk)
                        .unwrap_or(@driver.SqlValue::Null)
                      if !fuzz_sql_value_eq(pv, fv) {
                        fail(
                          label +
                          " [event-completeness] " +
                          name +
                          "#" +
                          id +
                          " Create payload mismatch on field '" +
                          fk +
                          "': row=" +
                          fuzz_sql_value_str(fv) +
                          " payload=" +
                          fuzz_sql_value_str(pv),
                        )
                      }
                    }
                  }
              }
            }
        }
      }
    }

    // 2. Every disappearing id MUST have a Delete event
    for id, _bf in before_map {
      if !after_map.contains(id) && !delete_ids.contains(id) {
        fail(
          label +
          " [event-completeness] " +
          name +
          "#" +
          id +
          " disappeared from storage but has NO Delete event",
        )
      }
    }

    // 3. Reverse check: no phantom Create or Delete events
    for id, _ev in create_ids {
      let in_after = after_map.contains(id)
      let in_before = before_map.contains(id)
      let also_deleted = delete_ids.contains(id)
      if !in_after && !also_deleted {
        fail(
          label +
          " [event-completeness] phantom Create event for " +
          name +
          "#" +
          id +
          " (absent from after snapshot and not deleted)",
        )
      }
      if in_before && !also_deleted {
        fail(
          label +
          " [event-completeness] phantom Create event for already-existing " +
          name +
          "#" +
          id,
        )
      }
    }
    for id, _ev in delete_ids {
      let in_before = before_map.contains(id)
      let in_after = after_map.contains(id)
      let also_created = create_ids.contains(id)
      if !in_before && !also_created {
        fail(
          label +
          " [event-completeness] phantom Delete event for " +
          name +
          "#" +
          id +
          " (absent from before snapshot and not created)",
        )
      }
      if in_after && !also_created {
        fail(
          label +
          " [event-completeness] phantom Delete event for still-existing " +
          name +
          "#" +
          id,
        )
      }
    }

    // 4. For full base records: field changes MUST be covered by Update.changed_keys
    if is_full {
      for id, after_fields in after_map {
        match before_map.get(id) {
          None => ()
          Some(before_fields) => {
            let changed_fields : Array[String] = []
            let keys_seen : Map[String, Bool] = Map([])
            before_fields.each(fn(k, _v) { keys_seen.set(k, true) })
            after_fields.each(fn(k, _v) { keys_seen.set(k, true) })
            keys_seen.each(fn(k, _v) {
              if k != "id" {
                let bv = before_fields.get(k).unwrap_or(@driver.SqlValue::Null)
                let av = after_fields.get(k).unwrap_or(@driver.SqlValue::Null)
                if !fuzz_sql_value_eq(bv, av) {
                  changed_fields.push(k)
                }
              }
            })
            if changed_fields.length() > 0 {
              let covered : Map[String, Bool] = Map([])
              match update_events_by_id.get(id) {
                Some(evs) =>
                  for uev in evs {
                    for ck in uev.changed_keys {
                      covered.set(ck, true)
                    }
                  }
                None => ()
              }
              for cf in changed_fields {
                if !covered.contains(cf) {
                  fail(
                    label +
                    " [event-completeness] " +
                    name +
                    "#" +
                    id +
                    " field '" +
                    cf +
                    "' changed without covering Update event",
                  )
                }
              }
            }
          }
        }
      }
    }

    // 5. JoinTable relation Delete & Update endpoint completeness (source_id / target_id)
    if is_rel_full {
      for dev in delete_events {
        let sid = wp_event_endpoint(dev, "source_id")
        let tid = wp_event_endpoint(dev, "target_id")
        if sid is None || tid is None {
          fail(
            label +
            " [event-completeness] " +
            name +
            "#" +
            dev.record_id +
            " Delete event missing source_id/target_id endpoints",
          )
        }
        match before_map.get(dev.record_id) {
          Some(bf) => {
            let bsid = bf.get("source_id").bind(fn(v) { v.as_text() })
            let btid = bf.get("target_id").bind(fn(v) { v.as_text() })
            if bsid != sid || btid != tid {
              fail(
                label +
                " [event-completeness] " +
                name +
                "#" +
                dev.record_id +
                " Delete endpoints diverge from before snapshot",
              )
            }
          }
          None => ()
        }
      }
      for uev in update_events {
        let sid = wp_event_endpoint(uev, "source_id")
        let tid = wp_event_endpoint(uev, "target_id")
        if sid is None || tid is None {
          fail(
            label +
            " [event-completeness] " +
            name +
            "#" +
            uev.record_id +
            " Update event missing source_id/target_id endpoints",
          )
        }
      }
    }
  }
}

///|
fn hydrated_related_ids(
  rec : @storage.Record,
  prop : String,
  label : String,
) -> Array[String] raise {
  let out : Array[String] = []
  match rec.get_relation(prop) {
    None => ()
    Some(@storage.HydratedRelation::One(None)) => ()
    Some(@storage.HydratedRelation::One(Some(rr))) => {
      let mut has_substance = false
      rr.fields.each(fn(k, v) {
        if k != "id" && !v.is_null() {
          has_substance = true
        }
      })
      match rr.id() {
        Some(id) => out.push(id)
        None =>
          if has_substance {
            fail(
              label +
              " [identity] " +
              prop +
              " hydrated related object with substance but NO id",
            )
          }
      }
    }
    Some(@storage.HydratedRelation::Many(arr)) =>
      for rr in arr {
        let mut has_substance = false
        rr.fields.each(fn(k, v) {
          if k != "id" && !v.is_null() {
            has_substance = true
          }
        })
        match rr.id() {
          Some(id) => out.push(id)
          None =>
            if has_substance {
              fail(
                label +
                " [identity] " +
                prop +
                " hydrated related object with substance but NO id",
              )
            }
        }
      }
  }
  out
}

///|
fn canonical_undirected_pair(a : String, b : String) -> String {
  if a <= b {
    a + "<->" + b
  } else {
    b + "<->" + a
  }
}

///|
async fn assert_wp_structural_invariants(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  cfg : WpSchemaConfig,
  snap : WpSnapshot,
  label : String,
  fault : WpFault,
) -> Unit {
  // 1. Logical ID uniqueness was already verified during take_wp_snapshot(label~).
  // 2. Bidirectional consistency + Exclusive-side uniqueness + Pairing-read consistency + Identity
  for r in cfg.all_base_rels {
    let link_map = snap.rows.get(r.name).unwrap()
    // 2a. Exclusive-side uniqueness
    if r.cardinality != @core.Cardinality::ManyToMany {
      let src_seen : Map[String, Bool] = Map([])
      let tgt_seen : Map[String, Bool] = Map([])
      for _lid, lk in link_map {
        let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
        let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
        if r.cardinality == @core.Cardinality::OneToOne ||
          r.cardinality == @core.Cardinality::ManyToOne {
          if src_seen.contains(sid) {
            fail(
              label +
              " [exclusive-unique] " +
              r.name +
              " duplicate source_id '" +
              sid +
              "'",
            )
          }
          src_seen.set(sid, true)
        }
        if r.cardinality == @core.Cardinality::OneToOne ||
          r.cardinality == @core.Cardinality::OneToMany {
          if tgt_seen.contains(tid) {
            fail(
              label +
              " [exclusive-unique] " +
              r.name +
              " duplicate target_id '" +
              tid +
              "'",
            )
          }
          tgt_seen.set(tid, true)
        }
      }
    }

    // 2b. Hydrated source -> target pairs
    let src_rows = storage.find(
      driver,
      r.source,
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new(r.source_prop, fields=[
          "id", "label", "score",
        ]),
      ]),
    )
    let fwd_pairs : Array[String] = []
    let fwd_undir : Map[String, Bool] = Map([])
    for row in src_rows {
      let sid = row.id().unwrap()
      let rids = hydrated_related_ids(row, r.source_prop, label)
      for tid in rids {
        if r.is_symmetric {
          fwd_undir.set(canonical_undirected_pair(sid, tid), true)
        } else {
          fwd_pairs.push(sid + "->" + tid)
        }
      }
    }
    if fault == WpFault::CorruptPairingRead && r.name == "WpR0" {
      fwd_pairs.push("__corrupted__->__pair__")
    }

    if r.is_symmetric {
      // Symmetric: no duplicate reverse rows in find_relations AND undirected pairs match hydration
      let link_undir : Map[String, Bool] = Map([])
      for _lid, lk in link_map {
        let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
        let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
        let pair = canonical_undirected_pair(sid, tid)
        if link_undir.contains(pair) {
          fail(
            label +
            " [symmetric-dedup] " +
            r.name +
            " has duplicate reverse edge " +
            pair,
          )
        }
        link_undir.set(pair, true)
      }
      // Also verify symmetry of hydration: if a sees b then b sees a
      let adj : Map[String, Map[String, Bool]] = Map([])
      for row in src_rows {
        let sid = row.id().unwrap()
        let m : Map[String, Bool] = Map([])
        for tid in hydrated_related_ids(row, r.source_prop, label) {
          m.set(tid, true)
        }
        adj.set(sid, m)
      }
      for a, nbrs in adj {
        for b, _v in nbrs {
          let back = match adj.get(b) {
            Some(bm) => bm.contains(a)
            None => false
          }
          if !back {
            fail(
              label +
              " [symmetric-bidir] " +
              r.name +
              ": " +
              a +
              " sees " +
              b +
              " but reverse is absent",
            )
          }
        }
      }
      let fa : Array[String] = []
      fwd_undir.each(fn(k, _v) { fa.push(k) })
      let la : Array[String] = []
      link_undir.each(fn(k, _v) { la.push(k) })
      if fuzz_sort_strings(fa) != fuzz_sort_strings(la) {
        fail(
          label +
          " [symmetric-pairing] " +
          r.name +
          " hydrated=" +
          fuzz_join_strings(fuzz_sort_strings(fa)) +
          " links=" +
          fuzz_join_strings(fuzz_sort_strings(la)),
        )
      }
    } else {
      // Non-symmetric: bidirectional hydration parity + link-record pairing parity
      let tgt_rows = storage.find(
        driver,
        r.target,
        query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
          @storage.RelationQuery::new(r.target_prop, fields=["id"]),
        ]),
      )
      let rev_pairs : Array[String] = []
      for row in tgt_rows {
        let tid = row.id().unwrap()
        for sid in hydrated_related_ids(row, r.target_prop, label) {
          rev_pairs.push(sid + "->" + tid)
        }
      }
      let link_pairs : Array[String] = []
      for _lid, lk in link_map {
        let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
        let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
        link_pairs.push(sid + "->" + tid)
      }
      let (f_s, r_s, l_s) = if r.is_merged_union {
        // MergedRelation union may contain edges from multiple input relations sharing (source, target),
        // while entity hydration yields the distinct set of related target/source entities.
        (
          fuzz_dedup_sorted(fwd_pairs),
          fuzz_dedup_sorted(rev_pairs),
          fuzz_dedup_sorted(link_pairs),
        )
      } else {
        (
          fuzz_sort_strings(fwd_pairs),
          fuzz_sort_strings(rev_pairs),
          fuzz_sort_strings(link_pairs),
        )
      }
      if f_s != r_s {
        fail(
          label +
          " [bidirectional] " +
          r.name +
          " fwd=" +
          fuzz_join_strings(f_s) +
          " rev=" +
          fuzz_join_strings(r_s),
        )
      }
      if f_s != l_s {
        fail(
          label +
          " [pairing-read] " +
          r.name +
          " entity_hydrated=" +
          fuzz_join_strings(f_s) +
          " link_face=" +
          fuzz_join_strings(l_s),
        )
      }
    }
  }

  // 3. Independent FilteredEntity predicate truth (verified against live snapshot)
  let e0_map = snap.rows.get("WpE0").unwrap()
  let exp_high_e0 : Array[String] = []
  let exp_nested_high_e0 : Array[String] = []
  for id, fields in e0_map {
    let score_ok = match fields.get("score") {
      Some(@driver.SqlValue::Int(s)) =>
        if fault == WpFault::CorruptFilteredViewTruth {
          s >= 0L
        } else {
          s >= 5L
        }
      _ => false
    }
    let active_ok = match fields.get("active") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    if score_ok {
      exp_high_e0.push(id)
      if active_ok {
        exp_nested_high_e0.push(id)
      }
    }
  }
  let act_high_e0 : Array[String] = []
  snap.rows.get("WpHighE0").unwrap().each(fn(id, _v) { act_high_e0.push(id) })
  if fuzz_sort_strings(act_high_e0) != fuzz_sort_strings(exp_high_e0) {
    fail(
      label +
      " [filtered-entity] WpHighE0 expected=" +
      fuzz_join_strings(fuzz_sort_strings(exp_high_e0)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(act_high_e0)),
    )
  }
  let act_nested_e0 : Array[String] = []
  snap.rows
  .get("WpNestedHighE0")
  .unwrap()
  .each(fn(id, _v) { act_nested_e0.push(id) })
  if fuzz_sort_strings(act_nested_e0) != fuzz_sort_strings(exp_nested_high_e0) {
    fail(
      label +
      " [filtered-entity] WpNestedHighE0 expected=" +
      fuzz_join_strings(fuzz_sort_strings(exp_nested_high_e0)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(act_nested_e0)),
    )
  }

  // 3b. Cross-entity FilteredEntity WpLinkedHighE0 (when R0 is n:1 or 1:1)
  if cfg.has_linked_high_e0 {
    let e1_map = snap.rows.get("WpE1").unwrap()
    let e1_score_ok : Map[String, Bool] = Map([])
    for id, fields in e1_map {
      match fields.get("score") {
        Some(@driver.SqlValue::Int(s)) if s >= 5L => e1_score_ok.set(id, true)
        _ => ()
      }
    }
    let r0_map = snap.rows.get("WpR0").unwrap()
    let exp_linked : Array[String] = []
    for _lid, lk in r0_map {
      let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
      let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
      if e1_score_ok.contains(tid) {
        exp_linked.push(sid)
      }
    }
    let act_linked : Array[String] = []
    snap.rows
    .get("WpLinkedHighE0")
    .unwrap()
    .each(fn(id, _v) { act_linked.push(id) })
    if fuzz_sort_strings(act_linked) != fuzz_sort_strings(exp_linked) {
      fail(
        label +
        " [cross-entity-filtered] WpLinkedHighE0 expected=" +
        fuzz_join_strings(fuzz_sort_strings(exp_linked)) +
        " actual=" +
        fuzz_join_strings(fuzz_sort_strings(act_linked)),
      )
    }
  }

  // 4. Independent FilteredRelation WpFilteredR0 truth + nested read face + x:1 trunk deep read
  let r0_map = snap.rows.get("WpR0").unwrap()
  let exp_fr0_ids : Array[String] = []
  let exp_fr0_pairs : Array[String] = []
  for id, lk in r0_map {
    let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
    let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
    let ok = if cfg.r0_filter_by_weight {
      match lk.get("weight") {
        Some(@driver.SqlValue::Int(w)) => w >= 5L
        _ => false
      }
    } else {
      match e0_map.get(sid) {
        Some(sr) =>
          match sr.get("score") {
            Some(@driver.SqlValue::Int(s)) => s >= 5L
            _ => false
          }
        None => false
      }
    }
    if ok {
      exp_fr0_ids.push(id)
      exp_fr0_pairs.push(sid + "->" + tid)
    }
  }
  let act_fr0_ids : Array[String] = []
  snap.rows
  .get("WpFilteredR0")
  .unwrap()
  .each(fn(id, _v) { act_fr0_ids.push(id) })
  if fuzz_sort_strings(act_fr0_ids) != fuzz_sort_strings(exp_fr0_ids) {
    fail(
      label +
      " [filtered-relation] WpFilteredR0 link ids expected=" +
      fuzz_join_strings(fuzz_sort_strings(exp_fr0_ids)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(act_fr0_ids)),
    )
  }
  // FilteredRelation nested read face via WpE0.fr_r0_src
  let fr0_nested_rows = storage.find(
    driver,
    "WpE0",
    query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
      @storage.RelationQuery::new("fr_r0_src", fields=["id"]),
    ]),
  )
  let fr0_nested_pairs : Array[String] = []
  for row in fr0_nested_rows {
    let sid = row.id().unwrap()
    for tid in hydrated_related_ids(row, "fr_r0_src", label) {
      fr0_nested_pairs.push(sid + "->" + tid)
    }
  }
  if fuzz_sort_strings(fr0_nested_pairs) != fuzz_sort_strings(exp_fr0_pairs) {
    fail(
      label +
      " [filtered-relation-nested] WpE0.fr_r0_src expected=" +
      fuzz_join_strings(fuzz_sort_strings(exp_fr0_pairs)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(fr0_nested_pairs)),
    )
  }

  // Deep x:1 trunk read: if R0 is 1:n or 1:1, WpE1.r0_tgt is x:1 to WpE0 -> check WpE1.r0_tgt.fr_r0_src
  if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
    cfg.r0_spec.cardinality == @core.Cardinality::OneToOne {
    let q = @storage.RelationQuery::new("r0_tgt", fields=["id"])
    let _ = q.add_child(
      @storage.NestedRelationQueryNode::new("fr_r0_src", fields=["id"]),
    )
    let e1_deep = storage.find(
      driver,
      "WpE1",
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[q]),
    )
    let reachable_e0 : Map[String, Bool] = Map([])
    let deep_pairs : Map[String, Bool] = Map([])
    for row in e1_deep {
      match row.get_related_one("r0_tgt") {
        Some(host) =>
          match host.id() {
            Some(hid) => {
              reachable_e0.set(hid, true)
              match host.get_nested_many("fr_r0_src") {
                Some(nodes) =>
                  for n in nodes {
                    match n.id() {
                      Some(nid) => deep_pairs.set(hid + "->" + nid, true)
                      None => ()
                    }
                  }
                None =>
                  match host.get_nested_one("fr_r0_src") {
                    Some(n) =>
                      match n.id() {
                        Some(nid) => deep_pairs.set(hid + "->" + nid, true)
                        None => ()
                      }
                    None => ()
                  }
              }
            }
            None => ()
          }
        None => ()
      }
    }
    let exp_deep : Array[String] = []
    for p in exp_fr0_pairs {
      let sid = p.split("->").collect()[0].to_owned()
      if reachable_e0.contains(sid) {
        exp_deep.push(p)
      }
    }
    let act_deep : Array[String] = []
    deep_pairs.each(fn(k, _v) { act_deep.push(k) })
    if fuzz_sort_strings(act_deep) != fuzz_sort_strings(exp_deep) {
      fail(
        label +
        " [filtered-relation-deep-trunk] WpE1.r0_tgt.fr_r0_src expected=" +
        fuzz_join_strings(fuzz_sort_strings(exp_deep)) +
        " actual=" +
        fuzz_join_strings(fuzz_sort_strings(act_deep)),
      )
    }
  }

  // 5. MergedEntity disjoint union + __type + FilteredEntity over MergedEntity
  let rows_a = snap.rows.get("WpInputA").unwrap()
  let rows_b = snap.rows.get("WpInputB").unwrap()
  let rows_u = snap.rows.get("WpUnion").unwrap()
  let ids_ab : Array[String] = []
  let seen_ab : Map[String, Bool] = Map([])
  let exp_high_a : Array[String] = []
  let exp_high_u : Array[String] = []
  for id, fields in rows_a {
    if fields.get("__type") != Some(@driver.SqlValue::Text("WpInputA")) {
      fail(label + " [merged-type] WpInputA#" + id + " wrong __type")
    }
    ids_ab.push(id)
    seen_ab.set(id, true)
    match fields.get("score") {
      Some(@driver.SqlValue::Int(s)) if s >= 5L => {
        exp_high_a.push(id)
        exp_high_u.push(id)
      }
      _ => ()
    }
  }
  for id, fields in rows_b {
    if fields.get("__type") != Some(@driver.SqlValue::Text("WpInputB")) {
      fail(label + " [merged-type] WpInputB#" + id + " wrong __type")
    }
    if seen_ab.contains(id) {
      fail(
        label +
        " [merged-disjoint] overlapping id '" +
        id +
        "' between WpInputA and WpInputB",
      )
    }
    ids_ab.push(id)
    match fields.get("score") {
      Some(@driver.SqlValue::Int(s)) if s >= 5L => exp_high_u.push(id)
      _ => ()
    }
  }
  let ids_u : Array[String] = []
  rows_u.each(fn(id, _v) { ids_u.push(id) })
  if fuzz_sort_strings(ids_u) != fuzz_sort_strings(ids_ab) {
    fail(
      label +
      " [merged-union] WpUnion expected=" +
      fuzz_join_strings(fuzz_sort_strings(ids_ab)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(ids_u)),
    )
  }
  let act_high_a : Array[String] = []
  snap.rows
  .get("WpHighInputA")
  .unwrap()
  .each(fn(id, _v) { act_high_a.push(id) })
  if fuzz_sort_strings(act_high_a) != fuzz_sort_strings(exp_high_a) {
    fail(label + " [filtered-merged-input] WpHighInputA mismatch")
  }
  let act_high_u : Array[String] = []
  snap.rows.get("WpHighUnion").unwrap().each(fn(id, _v) { act_high_u.push(id) })
  if fuzz_sort_strings(act_high_u) != fuzz_sort_strings(exp_high_u) {
    fail(label + " [filtered-merged-union] WpHighUnion mismatch")
  }

  // 6. MergedRelation disjoint union + FilteredRelation over MergedRelation
  let mra_links = snap.rows.get("WpMrA").unwrap()
  let mrb_links = snap.rows.get("WpMrB").unwrap()
  let mru_links = snap.rows.get("WpMrUnion").unwrap()
  let hmru_links = snap.rows.get("WpHighMrUnion").unwrap()
  let mr_seen : Map[String, Bool] = Map([])
  let mr_ab_ids : Array[String] = []
  let exp_hmru_ids : Array[String] = []
  for id, lk in mra_links {
    mr_seen.set(id, true)
    mr_ab_ids.push(id)
    match lk.get("weight") {
      Some(@driver.SqlValue::Int(w)) if w >= 5L => exp_hmru_ids.push(id)
      _ => ()
    }
  }
  for id, lk in mrb_links {
    if mr_seen.contains(id) {
      fail(
        label +
        " [merged-rel-disjoint] overlapping id '" +
        id +
        "' between WpMrA and WpMrB",
      )
    }
    mr_ab_ids.push(id)
    match lk.get("weight") {
      Some(@driver.SqlValue::Int(w)) if w >= 5L => exp_hmru_ids.push(id)
      _ => ()
    }
  }
  let mru_ids : Array[String] = []
  mru_links.each(fn(id, _v) { mru_ids.push(id) })
  if fuzz_sort_strings(mru_ids) != fuzz_sort_strings(mr_ab_ids) {
    fail(
      label +
      " [merged-rel-union] WpMrUnion expected=" +
      fuzz_join_strings(fuzz_sort_strings(mr_ab_ids)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(mru_ids)),
    )
  }
  let hmru_ids : Array[String] = []
  let exp_hmru_pairs : Array[String] = []
  for id, lk in hmru_links {
    hmru_ids.push(id)
    let sid = lk.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
    let tid = lk.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
    exp_hmru_pairs.push(sid + "->" + tid)
  }
  if fuzz_sort_strings(hmru_ids) != fuzz_sort_strings(exp_hmru_ids) {
    fail(
      label +
      " [filtered-merged-rel] WpHighMrUnion expected=" +
      fuzz_join_strings(fuzz_sort_strings(exp_hmru_ids)) +
      " actual=" +
      fuzz_join_strings(fuzz_sort_strings(hmru_ids)),
    )
  }
  // FilteredRelation over MergedRelation nested read face via WpE0.hmru_src
  let hmru_nested_rows = storage.find(
    driver,
    "WpE0",
    query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
      @storage.RelationQuery::new("hmru_src", fields=["id"]),
    ]),
  )
  let hmru_nested_pairs : Array[String] = []
  for row in hmru_nested_rows {
    let sid = row.id().unwrap()
    for tid in hydrated_related_ids(row, "hmru_src", label) {
      hmru_nested_pairs.push(sid + "->" + tid)
    }
  }
  if fuzz_dedup_sorted(hmru_nested_pairs) != fuzz_dedup_sorted(exp_hmru_pairs) {
    fail(
      label +
      " [filtered-merged-rel-nested] WpE0.hmru_src expected=" +
      fuzz_join_strings(fuzz_dedup_sorted(exp_hmru_pairs)) +
      " actual=" +
      fuzz_join_strings(fuzz_dedup_sorted(hmru_nested_pairs)),
    )
  }

  // Decimal(18, 6) scale & CheckConstraint (balance >= reserved) invariant across all surviving WpE0 & WpE2 rows
  let mut injected_dec_fault = false
  for checked_ent in ["WpE0", "WpE2"] {
    let rows = snap.rows.get(checked_ent).unwrap()
    for id, fields in rows {
      let bal_v = fields.get("balance").unwrap_or(@driver.SqlValue::Null)
      let res_v = fields.get("reserved").unwrap_or(@driver.SqlValue::Null)
      match (bal_v, res_v) {
        (@driver.SqlValue::Decimal(b), @driver.SqlValue::Decimal(r)) => {
          let eff_b = if fault == WpFault::CorruptDecimalCheckInvariant &&
            !injected_dec_fault {
            injected_dec_fault = true
            r.sub(fuzz_dec("0.000001"))
          } else {
            b
          }
          if eff_b.scale != 6 || r.scale != 6 {
            fail(
              label +
              " [decimal-scale] " +
              checked_ent +
              "#" +
              id +
              " expected scale=6, got balance=" +
              eff_b.to_string() +
              " reserved=" +
              r.to_string(),
            )
          }
          if eff_b.compare(r) < 0 {
            fail(
              label +
              " [check-invariant] " +
              checked_ent +
              "#" +
              id +
              " violated balance >= reserved: balance=" +
              eff_b.to_string() +
              " reserved=" +
              r.to_string(),
            )
          }
        }
        (@driver.SqlValue::Decimal(b), @driver.SqlValue::Null) =>
          if b.scale != 6 {
            fail(
              label +
              " [decimal-scale] " +
              checked_ent +
              "#" +
              id +
              " balance expected scale=6, got " +
              b.to_string(),
            )
          }
        (@driver.SqlValue::Null, @driver.SqlValue::Decimal(r)) =>
          if r.scale != 6 {
            fail(
              label +
              " [decimal-scale] " +
              checked_ent +
              "#" +
              id +
              " reserved expected scale=6, got " +
              r.to_string(),
            )
          }
        (@driver.SqlValue::Null, @driver.SqlValue::Null) => ()
        _ =>
          fail(
            label +
            " [decimal-type] " +
            checked_ent +
            "#" +
            id +
            " non-Decimal value in balance/reserved: balance=" +
            fuzz_sql_value_str(bal_v) +
            " reserved=" +
            fuzz_sql_value_str(res_v),
          )
      }
    }
  }
}

///|
fn assert_wp_snapshots_equal(
  before : WpSnapshot,
  after : WpSnapshot,
  label : String,
) -> Unit raise {
  for name, bmap in before.rows {
    let amap = after.rows.get(name).unwrap()
    if bmap.length() != amap.length() {
      fail(
        label +
        " [rejected-op-atomicity] " +
        name +
        " row count changed after rejected op: before=" +
        bmap.length().to_string() +
        " after=" +
        amap.length().to_string(),
      )
    }
    for id, bfields in bmap {
      match amap.get(id) {
        None =>
          fail(
            label +
            " [rejected-op-atomicity] " +
            name +
            "#" +
            id +
            " vanished after rejected op",
          )
        Some(afields) =>
          for fk, bv in bfields {
            let av = afields.get(fk).unwrap_or(@driver.SqlValue::Null)
            if !fuzz_sql_value_eq(bv, av) {
              fail(
                label +
                " [rejected-op-atomicity] " +
                name +
                "#" +
                id +
                "." +
                fk +
                " mutated after rejected op",
              )
            }
          }
      }
    }
  }
}

///|
fn describe_wp_storage_error(err : @storage.StorageError) -> String {
  match err {
    @storage.StorageError::UnknownEntity(e) => "UnknownEntity(" + e + ")"
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      "UnknownProperty(" + entity + "." + property + ")"
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      "UnknownRelation(" + owner + "." + relation + ")"
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      "RecordNotFound(" + entity + "#" + id + ")"
    @storage.StorageError::UniqueConstraintViolation(entity~, message~, ..) =>
      "UniqueConstraintViolation(" + entity + ": " + message + ")"
    @storage.StorageError::NonNullConstraintViolation(entity~, message~, ..) =>
      "NonNullConstraintViolation(" + entity + ": " + message + ")"
    @storage.StorageError::CheckConstraintViolation(entity~, message~, ..) =>
      "CheckConstraintViolation(" + entity + ": " + message + ")"
    @storage.StorageError::Driver(d) =>
      match d {
        @driver.DriverError::ConnectionFailed(m) =>
          "Driver.ConnectionFailed(" + m + ")"
        @driver.DriverError::QueryFailed(message~, ..) =>
          "Driver.QueryFailed(" + message + ")"
        @driver.DriverError::UniqueViolation(message~, ..) =>
          "Driver.UniqueViolation(" + message + ")"
        @driver.DriverError::CheckViolation(message~, ..) =>
          "Driver.CheckViolation(" + message + ")"
        @driver.DriverError::ForeignKeyViolation(message~) =>
          "Driver.ForeignKeyViolation(" + message + ")"
        @driver.DriverError::NotNullViolation(message~, ..) =>
          "Driver.NotNullViolation(" + message + ")"
        @driver.DriverError::RetryableConflict(message~, ..) =>
          "Driver.RetryableConflict(" + message + ")"
        @driver.DriverError::TransactionCapability(m) =>
          "Driver.TransactionCapability(" + m + ")"
        @driver.DriverError::ConnectionBusy(m) =>
          "Driver.ConnectionBusy(" + m + ")"
        @driver.DriverError::Closed => "Driver.Closed"
        @driver.DriverError::Unsupported(m) => "Driver.Unsupported(" + m + ")"
      }
    @storage.StorageError::OlderInternalState(key~, message~) =>
      "OlderInternalState(" + key + ": " + message + ")"
    @storage.StorageError::InvalidRecord(m) => "InvalidRecord(" + m + ")"
    @storage.StorageError::InvalidQuery(m) => "InvalidQuery(" + m + ")"
    @storage.StorageError::Unsupported(m) => "Unsupported(" + m + ")"
  }
}

///|
fn is_expected_wp_storage_rejection(err : @storage.StorageError) -> Bool {
  match err {
    @storage.StorageError::UniqueConstraintViolation(..)
    | @storage.StorageError::CheckConstraintViolation(..)
    | @storage.StorageError::RecordNotFound(..)
    | @storage.StorageError::InvalidRecord(_)
    | @storage.StorageError::UnknownProperty(..)
    | @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..))
    | @storage.StorageError::Driver(@driver.DriverError::CheckViolation(..))
    | @storage.StorageError::Driver(
      @driver.DriverError::ForeignKeyViolation(..),
    ) => true
    _ => false
  }
}

///|
fn gen_wp_valid_decimal_pair(
  rng : FuzzRng,
) -> (@driver.SqlValue, @driver.SqlValue) {
  if rng.chance(1, 6) {
    return (@driver.SqlValue::Null, @driver.SqlValue::Null)
  }
  let pool = fuzz_dec_pool()
  let a = fuzz_dec(rng.pick(pool))
  let b = fuzz_dec(rng.pick(pool))
  if a.compare(b) >= 0 {
    (@driver.SqlValue::Decimal(a), @driver.SqlValue::Decimal(b))
  } else {
    (@driver.SqlValue::Decimal(b), @driver.SqlValue::Decimal(a))
  }
}

///|
fn gen_wp_invalid_decimal_pair(
  rng : FuzzRng,
) -> (@driver.SqlValue, @driver.SqlValue) {
  // Always strictly violates balance >= reserved (including tricky cross-digit 9.5 vs 10.0 and negatives!)
  match rng.next_int(3) {
    0 =>
      (
        @driver.SqlValue::Decimal(fuzz_dec("9.500000")),
        @driver.SqlValue::Decimal(fuzz_dec("10.000000")),
      )
    1 =>
      (
        @driver.SqlValue::Decimal(fuzz_dec("-100.000000")),
        @driver.SqlValue::Decimal(fuzz_dec("-12.500000")),
      )
    _ =>
      (
        @driver.SqlValue::Decimal(fuzz_dec("0.000000")),
        @driver.SqlValue::Decimal(fuzz_dec("0.000001")),
      )
  }
}

///|
fn gen_wp_score(rng : FuzzRng) -> @driver.SqlValue {
  if rng.chance(1, 5) {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Int(rng.next_int(10).to_int64())
  }
}

///|
fn gen_wp_label(rng : FuzzRng) -> @driver.SqlValue {
  @driver.SqlValue::Text(rng.pick(["alpha", "beta", "gamma", "delta"]))
}

///|
async fn run_wp_fuzz_seed(
  backend_label : String,
  seed : Int32,
  steps : Int32,
  driver : &@driver.DatabaseDriver,
  dialect : @driver.Dialect,
  fault : WpFault,
) -> Int32 {
  let rng = FuzzRng::new(seed)
  let cfg = build_wp_fuzz_schema(rng)
  let storage = @storage.ERStorage::new(cfg.schema, dialect)
  storage.setup(driver)

  let mut executed = 0
  let (spy_drv, spy_log) = FuzzSqlSpyDriver::wrap(driver)
  let mut cur_snap = take_wp_snapshot(storage, driver, cfg)
  for step = 0; step < steps; step = step + 1 {
    let before = cur_snap
    let e0_ids : Array[String] = []
    before.rows.get("WpE0").unwrap().each(fn(id, _v) { e0_ids.push(id) })
    let e1_ids : Array[String] = []
    before.rows.get("WpE1").unwrap().each(fn(id, _v) { e1_ids.push(id) })
    let e2_ids : Array[String] = []
    before.rows.get("WpE2").unwrap().each(fn(id, _v) { e2_ids.push(id) })
    let ma_ids : Array[String] = []
    before.rows.get("WpInputA").unwrap().each(fn(id, _v) { ma_ids.push(id) })
    let mb_ids : Array[String] = []
    before.rows.get("WpInputB").unwrap().each(fn(id, _v) { mb_ids.push(id) })
    let mu_ids : Array[String] = []
    before.rows.get("WpUnion").unwrap().each(fn(id, _v) { mu_ids.push(id) })

    let events : Array[@storage.RecordMutationEvent] = []
    let mut op_desc = ""
    let mut rejected = false
    let mut must_reject = false
    let mut must_be_check_violation = false
    let mut got_check_violation = false
    let mut ran_blind_update = false

    // Early steps bias toward populating entities so pools fill immediately
    let roll = if step < 6 { rng.next_int(35) } else { rng.next_int(100) }

    try {
      if roll < 18 {
        // Create plain entity WpE0 / WpE1 / WpE2 (with Decimal balance/reserved on WpE0/WpE2)
        let ename = rng.pick(cfg.plain_entities)
        op_desc = "create(" + ename + ")"
        let data : Map[String, @driver.SqlValue] = Map([])
        data.set("label", gen_wp_label(rng))
        data.set("score", gen_wp_score(rng))
        data.set("active", @driver.SqlValue::Bool(rng.chance(2, 3)))
        if ename == "WpE0" || ename == "WpE2" {
          let (bal, res) = gen_wp_valid_decimal_pair(rng)
          data.set("balance", bal)
          data.set("reserved", res)
        }
        let _ = storage.create(@kernel.Cap::mint(), driver, ename, data, events)
      } else if roll < 28 {
        // Create MergedEntity concrete input (WpInputA or WpInputB)
        let is_a = rng.chance(1, 2)
        let ename = if is_a { "WpInputA" } else { "WpInputB" }
        op_desc = "create(" + ename + ")"
        let data : Map[String, @driver.SqlValue] = Map([])
        data.set("label", gen_wp_label(rng))
        data.set("score", gen_wp_score(rng))
        if is_a && rng.chance(1, 2) {
          data.set("tagA", @driver.SqlValue::Text(rng.pick(["a1", "a2"])))
        } else if !is_a && rng.chance(1, 2) {
          data.set("tagB", @driver.SqlValue::Text(rng.pick(["b1", "b2"])))
        }
        let _ = storage.create(@kernel.Cap::mint(), driver, ename, data, events)
      } else if roll < 38 {
        // CreateWithRelations on WpE0 (nested WpE1 or link existing WpE1 via WpR0)
        op_desc = "create_with_relations(WpE0,r0_src)"
        let fields : Map[String, @driver.SqlValue] = Map([])
        fields.set("label", gen_wp_label(rng))
        fields.set("score", gen_wp_score(rng))
        fields.set("active", @driver.SqlValue::Bool(rng.chance(2, 3)))
        let (bal, res) = gen_wp_valid_decimal_pair(rng)
        fields.set("balance", bal)
        fields.set("reserved", res)
        let wr = @storage.WriteWithRelations::new(fields~)
        let rprops : Map[String, @driver.SqlValue] = Map([])
        if cfg.r0_spec.has_props {
          rprops.set("weight", gen_wp_score(rng))
          rprops.set("note", gen_wp_label(rng))
        }
        let use_nested = e1_ids.length() == 0 || rng.chance(1, 2)
        if use_nested {
          let cf : Map[String, @driver.SqlValue] = Map([])
          cf.set("label", gen_wp_label(rng))
          cf.set("score", gen_wp_score(rng))
          cf.set("active", @driver.SqlValue::Bool(rng.chance(1, 2)))
          let idx = wr.add_nested(@storage.NestedWriteNode::new(fields=cf))
          if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
            cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
            wr.relations.set(
              "r0_src",
              @storage.RelationWriteOp::create_nested_many([(idx, rprops)]),
            )
          } else {
            wr.relations.set(
              "r0_src",
              @storage.RelationWriteOp::create_nested(idx, properties=rprops),
            )
          }
        } else {
          let tid = rng.pick(e1_ids)
          if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
            cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
            wr.relations.set(
              "r0_src",
              @storage.RelationWriteOp::link_many_with_props([(tid, rprops)]),
            )
          } else {
            wr.relations.set(
              "r0_src",
              @storage.RelationWriteOp::link(tid, properties=rprops),
            )
          }
        }
        let _ = storage.create_with_relations(
          @kernel.Cap::mint(),
          driver,
          "WpE0",
          wr,
          events,
        )
      } else if roll < 45 {
        // PlanDriven blind set UPDATE on WpE2 (no FilteredEntity/FilteredRelation views, no live_old_columns):
        // MUST execute with 0 pre-write SELECTs and emit old_record=None!
        if e2_ids.length() > 0 {
          let id = rng.pick(e2_ids)
          op_desc = "blind_update(WpE2#" + id + ")"
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set("label", gen_wp_label(rng))
          let (bal, res) = gen_wp_valid_decimal_pair(rng)
          patch.set("balance", bal)
          patch.set("reserved", res)
          let eff_policy = if fault == WpFault::DegradeBlindUpdateToPreSelect {
            @storage.UpdateOldRecordPolicy::FullSnapshot
          } else {
            @storage.UpdateOldRecordPolicy::PlanDriven
          }
          spy_log.clear()
          let _ = storage.update(
            @kernel.Cap::mint(),
            spy_drv,
            "WpE2",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            patch,
            events,
            old_record_policy=eff_policy,
          )
          ran_blind_update = true
        } else {
          op_desc = "noop(empty_blind_update_pool)"
        }
      } else if roll < 52 {
        // Update scalar fields (plain, merged input, merged union, or filtered entity!)
        let pick_kind = rng.next_int(5)
        let (target_name, pool) = if pick_kind == 0 {
          ("WpE0", e0_ids)
        } else if pick_kind == 1 {
          ("WpE1", e1_ids)
        } else if pick_kind == 2 {
          ("WpE2", e2_ids)
        } else if pick_kind == 3 {
          ("WpUnion", mu_ids)
        } else {
          ("WpHighE0", e0_ids)
        }
        if pool.length() > 0 {
          let id = rng.pick(pool)
          op_desc = "update(" + target_name + "#" + id + ")"
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set("score", gen_wp_score(rng))
          if rng.chance(1, 2) {
            patch.set("label", gen_wp_label(rng))
          }
          if target_name != "WpUnion" && rng.chance(1, 2) {
            patch.set("active", @driver.SqlValue::Bool(rng.chance(1, 2)))
          }
          if (target_name == "WpE0" || target_name == "WpE2") &&
            rng.chance(1, 2) {
            let (bal, res) = gen_wp_valid_decimal_pair(rng)
            patch.set("balance", bal)
            patch.set("reserved", res)
          }
          let _ = storage.update(
            @kernel.Cap::mint(),
            driver,
            target_name,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            patch,
            events,
          )
        } else {
          op_desc = "noop(empty_update_pool)"
        }
      } else if roll < 64 {
        // UpdateWithRelations (rebind or unlink on WpR0, WpR1, or WpR3)
        let which = rng.next_int(3)
        if which == 0 && e0_ids.length() > 0 {
          let sid = rng.pick(e0_ids)
          let fields : Map[String, @driver.SqlValue] = Map([])
          if rng.chance(1, 2) {
            fields.set("score", gen_wp_score(rng))
          }
          let wr = @storage.WriteWithRelations::new(fields~)
          if e1_ids.length() == 0 || rng.chance(1, 3) {
            op_desc = "update_with_relations(WpE0#" + sid + ",unlink r0_src)"
            wr.relations.set("r0_src", @storage.RelationWriteOp::Unlink)
          } else {
            let tid = rng.pick(e1_ids)
            op_desc = "update_with_relations(WpE0#" +
              sid +
              ",rebind r0_src->" +
              tid +
              ")"
            let rprops : Map[String, @driver.SqlValue] = Map([])
            if cfg.r0_spec.has_props {
              rprops.set("weight", gen_wp_score(rng))
            }
            if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
              cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
              wr.relations.set(
                "r0_src",
                @storage.RelationWriteOp::link_many_with_props([(tid, rprops)]),
              )
            } else {
              wr.relations.set(
                "r0_src",
                @storage.RelationWriteOp::link(tid, properties=rprops),
              )
            }
          }
          let _ = storage.update_with_relations(
            @kernel.Cap::mint(),
            driver,
            "WpE0",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
            wr,
            events,
          )
        } else if which == 1 && e2_ids.length() > 0 {
          // Rebind/unlink WpR3 (WpE2 -> WpUnion) to ensure unlink preserves WpUnion host!
          let sid = rng.pick(e2_ids)
          let wr = @storage.WriteWithRelations::new()
          if mu_ids.length() == 0 || rng.chance(1, 2) {
            op_desc = "update_with_relations(WpE2#" + sid + ",unlink union_ref)"
            wr.relations.set("union_ref", @storage.RelationWriteOp::Unlink)
          } else {
            let uid = rng.pick(mu_ids)
            op_desc = "update_with_relations(WpE2#" +
              sid +
              ",link union_ref->" +
              uid +
              ")"
            if cfg.r3_spec.cardinality == @core.Cardinality::ManyToMany {
              wr.relations.set(
                "union_ref",
                @storage.RelationWriteOp::link_many([uid]),
              )
            } else {
              wr.relations.set("union_ref", @storage.RelationWriteOp::link(uid))
            }
          }
          let _ = storage.update_with_relations(
            @kernel.Cap::mint(),
            driver,
            "WpE2",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
            wr,
            events,
          )
        } else if e1_ids.length() > 0 && e2_ids.length() > 0 {
          let sid = rng.pick(e1_ids)
          let tid = rng.pick(e2_ids)
          op_desc = "create_relation(WpR1," + sid + "->" + tid + ")"
          let rprops : Map[String, @driver.SqlValue] = Map([])
          if cfg.r1_spec.has_props {
            rprops.set("weight", gen_wp_score(rng))
          }
          let _ = storage.create_relation(
            @kernel.Cap::mint(),
            driver,
            "WpR1",
            sid,
            tid,
            events,
            properties=rprops,
          )
        } else {
          op_desc = "noop(empty_rebind_pool)"
        }
      } else if roll < 76 {
        // CreateRelation across WpR0, WpR1, WpR2 (self/sym), WpR3, WpMrA, WpMrB
        let which = rng.next_int(6)
        if which == 0 && e0_ids.length() > 0 && e1_ids.length() > 0 {
          let sid = rng.pick(e0_ids)
          let tid = rng.pick(e1_ids)
          op_desc = "create_relation(WpR0," + sid + "->" + tid + ")"
          let rprops : Map[String, @driver.SqlValue] = Map([])
          if cfg.r0_spec.has_props {
            rprops.set("weight", gen_wp_score(rng))
            rprops.set("note", gen_wp_label(rng))
          }
          let _ = storage.create_relation(
            @kernel.Cap::mint(),
            driver,
            "WpR0",
            sid,
            tid,
            events,
            properties=rprops,
          )
        } else if which == 1 && e1_ids.length() > 0 && e2_ids.length() > 0 {
          let sid = rng.pick(e1_ids)
          let tid = rng.pick(e2_ids)
          op_desc = "create_relation(WpR1," + sid + "->" + tid + ")"
          let rprops : Map[String, @driver.SqlValue] = Map([])
          if cfg.r1_spec.has_props {
            rprops.set("weight", gen_wp_score(rng))
          }
          let _ = storage.create_relation(
            @kernel.Cap::mint(),
            driver,
            "WpR1",
            sid,
            tid,
            events,
            properties=rprops,
          )
        } else if which == 2 {
          let pool = if cfg.r2_spec.source == "WpE0" { e0_ids } else { e2_ids }
          if pool.length() > 0 {
            let sid = rng.pick(pool)
            let tid = rng.pick(pool)
            op_desc = "create_relation(WpR2," + sid + "->" + tid + ")"
            let rprops : Map[String, @driver.SqlValue] = Map([])
            if cfg.r2_spec.has_props {
              rprops.set("rank", gen_wp_score(rng))
            }
            let _ = storage.create_relation(
              @kernel.Cap::mint(),
              driver,
              "WpR2",
              sid,
              tid,
              events,
              properties=rprops,
            )
          } else {
            op_desc = "noop(empty_r2_pool)"
          }
        } else if which == 3 && e2_ids.length() > 0 && mu_ids.length() > 0 {
          let sid = rng.pick(e2_ids)
          let tid = rng.pick(mu_ids)
          op_desc = "create_relation(WpR3," + sid + "->" + tid + ")"
          let _ = storage.create_relation(
            @kernel.Cap::mint(),
            driver,
            "WpR3",
            sid,
            tid,
            events,
          )
        } else if e0_ids.length() > 0 && e1_ids.length() > 0 {
          let is_a = which == 4
          let rname = if is_a { "WpMrA" } else { "WpMrB" }
          let sid = rng.pick(e0_ids)
          let tid = rng.pick(e1_ids)
          op_desc = "create_relation(" + rname + "," + sid + "->" + tid + ")"
          let rprops : Map[String, @driver.SqlValue] = Map([])
          rprops.set("weight", gen_wp_score(rng))
          if is_a && rng.chance(1, 2) {
            rprops.set("kindA", @driver.SqlValue::Text("ka1"))
          } else if !is_a && rng.chance(1, 2) {
            rprops.set("kindB", @driver.SqlValue::Text("kb1"))
          }
          let _ = storage.create_relation(
            @kernel.Cap::mint(),
            driver,
            rname,
            sid,
            tid,
            events,
            properties=rprops,
          )
        } else {
          op_desc = "noop(empty_rel_pool)"
        }
      } else if roll < 84 {
        // UpdateRelation on JoinTable relation with properties (WpR0 / WpR1 / WpR2 / WpMrUnion / WpMrA)
        let candidates : Array[(String, String)] = []
        if cfg.r0_spec.has_props {
          candidates.push(("WpR0", "weight"))
        }
        if cfg.r1_spec.has_props {
          candidates.push(("WpR1", "weight"))
        }
        if cfg.r2_spec.has_props {
          candidates.push(("WpR2", "rank"))
        }
        candidates.push(("WpMrUnion", "weight"))
        candidates.push(("WpMrA", "weight"))
        let (rname, prop_name) = rng.pick(candidates)
        let link_ids : Array[String] = []
        before.rows.get(rname).unwrap().each(fn(id, _v) { link_ids.push(id) })
        if link_ids.length() > 0 {
          let lid = rng.pick(link_ids)
          op_desc = "update_relation(" + rname + "#" + lid + ")"
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set(prop_name, gen_wp_score(rng))
          if rng.chance(1, 2) {
            let _ = storage.update_relation_by_id(
              @kernel.Cap::mint(),
              driver,
              rname,
              lid,
              patch,
              events,
            )
          } else {
            let _ = storage.update_relation(
              @kernel.Cap::mint(),
              driver,
              rname,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
              patch,
              events,
            )
          }
        } else {
          op_desc = "noop(no_links_to_update)"
        }
      } else if roll < 91 {
        // DeleteRelation (including reverse (b, a) order on symmetric WpR2!)
        let rel_choice = rng.pick([
          cfg.r0_spec,
          cfg.r1_spec,
          cfg.r2_spec,
          cfg.r3_spec,
          cfg.mr_a_spec,
          cfg.mr_b_spec,
        ])
        let existing = before.rows.get(rel_choice.name).unwrap()
        let link_ids : Array[String] = []
        existing.each(fn(id, _v) { link_ids.push(id) })
        if link_ids.length() > 0 {
          let lid = rng.pick(link_ids)
          let fields = existing.get(lid).unwrap()
          let sid = fields.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
          let tid = fields.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
          let (ds, dt) = if rel_choice.is_symmetric && rng.chance(1, 2) {
            (tid, sid)
          } else {
            (sid, tid)
          }
          op_desc = "delete_relation(" +
            rel_choice.name +
            "," +
            ds +
            "->" +
            dt +
            ")"
          let _ = storage.delete_relation(
            @kernel.Cap::mint(),
            driver,
            rel_choice.name,
            ds,
            dt,
            events,
          )
        } else {
          op_desc = "noop(no_links_to_delete)"
        }
      } else if roll < 93 {
        // DeleteEntity (plain, merged input, merged union, or filtered entity -> exercises cascades!)
        let pick_del = rng.next_int(6)
        let (target_name, pool) = if pick_del == 0 {
          ("WpE0", e0_ids)
        } else if pick_del == 1 {
          ("WpE1", e1_ids)
        } else if pick_del == 2 {
          ("WpE2", e2_ids)
        } else if pick_del == 3 {
          ("WpInputA", ma_ids)
        } else if pick_del == 4 {
          ("WpUnion", mu_ids)
        } else {
          ("WpHighE0", e0_ids)
        }
        if pool.length() > 0 {
          let id = rng.pick(pool)
          op_desc = "delete(" + target_name + "#" + id + ")"
          let _ = storage.delete(
            @kernel.Cap::mint(),
            driver,
            target_name,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            events,
          )
        } else {
          op_desc = "noop(empty_delete_pool)"
        }
      } else {
        // Negative fail-fast guard probes: CheckConstraint (create, full update, blind update)
        // plus abstract create / sibling column pollution / unknown field
        must_reject = true
        match rng.next_int(6) {
          0 => {
            op_desc = "guard_check_create(WpE0)"
            must_be_check_violation = true
            let (bal, res) = gen_wp_invalid_decimal_pair(rng)
            let data : Map[String, @driver.SqlValue] = Map([])
            data.set("label", gen_wp_label(rng))
            data.set("balance", bal)
            data.set("reserved", res)
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "WpE0",
              data,
              events,
            )
          }
          1 =>
            if e2_ids.length() > 0 {
              let id = rng.pick(e2_ids)
              op_desc = "guard_check_blind_update(WpE2#" + id + ")"
              must_be_check_violation = true
              let (bal, res) = gen_wp_invalid_decimal_pair(rng)
              let patch : Map[String, @driver.SqlValue] = Map([])
              patch.set("balance", bal)
              patch.set("reserved", res)
              let _ = storage.update(
                @kernel.Cap::mint(),
                driver,
                "WpE2",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
                patch,
                events,
                old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
              )
            } else {
              op_desc = "guard_check_create(WpE2)"
              must_be_check_violation = true
              let (bal, res) = gen_wp_invalid_decimal_pair(rng)
              let data : Map[String, @driver.SqlValue] = Map([])
              data.set("label", gen_wp_label(rng))
              data.set("balance", bal)
              data.set("reserved", res)
              let _ = storage.create(
                @kernel.Cap::mint(),
                driver,
                "WpE2",
                data,
                events,
              )
            }
          2 =>
            if e0_ids.length() > 0 {
              let id = rng.pick(e0_ids)
              op_desc = "guard_check_update(WpE0#" + id + ")"
              must_be_check_violation = true
              let (bal, res) = gen_wp_invalid_decimal_pair(rng)
              let patch : Map[String, @driver.SqlValue] = Map([])
              patch.set("balance", bal)
              patch.set("reserved", res)
              let _ = storage.update(
                @kernel.Cap::mint(),
                driver,
                "WpE0",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
                patch,
                events,
              )
            } else {
              op_desc = "guard_check_create(WpE0_fallback)"
              must_be_check_violation = true
              let (bal, res) = gen_wp_invalid_decimal_pair(rng)
              let data : Map[String, @driver.SqlValue] = Map([])
              data.set("label", gen_wp_label(rng))
              data.set("balance", bal)
              data.set("reserved", res)
              let _ = storage.create(
                @kernel.Cap::mint(),
                driver,
                "WpE0",
                data,
                events,
              )
            }
          3 => {
            op_desc = "guard_abstract_create(WpUnion)"
            let data : Map[String, @driver.SqlValue] = Map([])
            data.set("label", @driver.SqlValue::Text("illegal"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "WpUnion",
              data,
              events,
            )
          }
          4 => {
            op_desc = "guard_sibling_pollution(WpInputA.tagB)"
            let data : Map[String, @driver.SqlValue] = Map([])
            data.set("label", @driver.SqlValue::Text("illegal"))
            data.set("tagB", @driver.SqlValue::Text("polluted"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "WpInputA",
              data,
              events,
            )
          }
          _ => {
            op_desc = "guard_unknown_field(WpE0.no_such_col)"
            let data : Map[String, @driver.SqlValue] = Map([])
            data.set("label", @driver.SqlValue::Text("illegal"))
            data.set("no_such_col", @driver.SqlValue::Int(1L))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "WpE0",
              data,
              events,
            )
          }
        }
      }
    } catch {
      err => {
        rejected = true
        match err {
          @storage.StorageError::CheckConstraintViolation(..) =>
            if fault != WpFault::SkipCheckViolationClassification {
              got_check_violation = true
            }
          _ => ()
        }
        if !is_expected_wp_storage_rejection(err) {
          fail(
            "[write_path_structural_fuzz backend=" +
            backend_label +
            " seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            " op=" +
            op_desc +
            "] unexpected StorageError: " +
            describe_wp_storage_error(err),
          )
        }
      }
    }

    let step_label = "[write_path_structural_fuzz backend=" +
      backend_label +
      " seed=" +
      seed.to_string() +
      " step=" +
      step.to_string() +
      " op=" +
      op_desc +
      "]"

    if must_reject && !rejected {
      fail(step_label + " expected fail-fast rejection but write SUCCEEDED")
    }
    if must_be_check_violation && !got_check_violation {
      fail(
        step_label +
        " [check-classification] expected StorageError::CheckConstraintViolation",
      )
    }
    if ran_blind_update {
      let pre_selects = spy_log.count_kind("SELECT")
      let updates = spy_log.count_kind("UPDATE")
      if pre_selects != 0 || updates != 1 {
        fail(
          step_label +
          " [blind-update-pushdown] expected 0 pre-write SELECT and 1 UPDATE, got selects=" +
          pre_selects.to_string() +
          " updates=" +
          updates.to_string(),
        )
      }
      for ev in events {
        if ev.kind == @core.MutationEventKind::Update &&
          !(ev.old_record is None) {
          fail(
            step_label +
            " [blind-update-event] expected old_record=None on PlanDriven blind update",
          )
        }
      }
    }

    let after = take_wp_snapshot(storage, driver, cfg, label=step_label)
    if rejected {
      // Rejected writes run inside a transaction and must leave storage completely unchanged and emit zero events
      if events.length() > 0 {
        fail(
          step_label +
          " [rejected-op-atomicity] rejected write emitted " +
          events.length().to_string() +
          " event(s)",
        )
      }
      assert_wp_snapshots_equal(before, after, step_label)
    } else {
      executed = executed + 1
      assert_wp_events_explain_diff(
        before, after, events, cfg, step_label, fault,
      )
    }
    cur_snap = after

    // Structural invariants MUST hold after EVERY step (including rejected ops!)
    assert_wp_structural_invariants(
      storage, driver, cfg, after, step_label, fault,
    )
  }
  executed
}

///|
async test "write_path_structural_fuzz SQLite (multi-cardinality + Decimal + CheckConstraint + PlanDriven blind UPDATE + event oracle)" {
  let seeds = fuzz_seed_count()
  let mut ran = 0
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let db = @driver.SqliteDriver::open_memory()
    let drv : &@driver.DatabaseDriver = db
    let executed = run_wp_fuzz_seed(
      "sqlite",
      seed,
      36,
      drv,
      @driver.Dialect::Sqlite,
      WpFault::NoFault,
    )
    drv.close()
    assert_true(
      executed >= 10,
      msg="seed=" +
        seed.to_string() +
        " executed too few ops (" +
        executed.to_string() +
        ")",
    )
    ran = ran + 1
  }
  assert_eq(ran, seeds)
  println(
    "[fuzz-seeds] suite=write_path_structural_fuzz backend=sqlite seeds=" +
    ran.to_string(),
  )
}

///|
async test "write_path_structural_fuzz Postgres (multi-cardinality + Decimal + CheckConstraint + PlanDriven blind UPDATE + event oracle)" {
  let seeds = fuzz_seed_count()
  @driver.with_isolated_pg_db("wp_fuzz", async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let mut ran = 0
    for seed = 1; seed <= seeds; seed = seed + 1 {
      fuzz_reset_pg_public_schema(drv)
      let executed = run_wp_fuzz_seed(
        "postgres",
        seed,
        36,
        drv,
        @driver.Dialect::Postgres,
        WpFault::NoFault,
      )
      assert_true(
        executed >= 10,
        msg="pg seed=" +
          seed.to_string() +
          " executed too few ops (" +
          executed.to_string() +
          ")",
      )
      ran = ran + 1
    }
    assert_eq(ran, seeds)
    println(
      "[fuzz-seeds] suite=write_path_structural_fuzz backend=postgres seeds=" +
      ran.to_string(),
    )
  })
}

///|
async test "write_path_structural_fuzz bad-truth sensitivity (events, views, blind-update pre-select, check classification, decimal invariant)" {
  let faults : Array[(String, WpFault)] = [
    ("drop_event", WpFault::DropEvent),
    ("phantom_delete_event", WpFault::PhantomDeleteEvent),
    ("strip_relation_delete_endpoint", WpFault::StripRelationDeleteEndpoint),
    ("corrupt_pairing_read", WpFault::CorruptPairingRead),
    ("corrupt_filtered_view_truth", WpFault::CorruptFilteredViewTruth),
    (
      "degrade_blind_update_to_pre_select",
      WpFault::DegradeBlindUpdateToPreSelect,
    ),
    (
      "skip_check_violation_classification",
      WpFault::SkipCheckViolationClassification,
    ),
    ("corrupt_decimal_check_invariant", WpFault::CorruptDecimalCheckInvariant),
  ]
  for entry in faults {
    let (fault_name, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    for seed = 1; seed <= 12 && !caught; seed = seed + 1 {
      let db = @driver.SqliteDriver::open_memory()
      let drv : &@driver.DatabaseDriver = db
      try {
        let _ = run_wp_fuzz_seed(
          "sqlite-bad-truth",
          seed,
          32,
          drv,
          @driver.Dialect::Sqlite,
          fault,
        )
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      drv.close()
    }
    assert_true(
      caught,
      msg="bad-truth fault '" +
        fault_name +
        "' was NOT caught by write_path_structural_fuzz",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fault_name +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
}
