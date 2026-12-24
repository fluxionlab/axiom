///|
#derive(Eq)
priv enum DfFault {
  NoFault
  DivergeErrorClassification
  DropPgEvent
  CorruptPgSnapshotField
  CorruptPgQueryOrder
  CorruptPgBijectionId
  CorruptPgDecimalAggregate
  CorruptPgCheckClassification
  CorruptPgHierarchyResult
}

///|
priv struct DfRelSpec {
  name : String
  source : String
  target : String
  cardinality : @core.Cardinality
  is_symmetric : Bool
  has_props : Bool
}

///|
priv struct DfSchemaConfig {
  schema : @core.Schema
  plain_entities : Array[String]
  merged_inputs : Array[String]
  filtered_entities : Array[String]
  has_linked_high_e0 : Bool
  r0_spec : DfRelSpec
  r1_spec : DfRelSpec
  r2_spec : DfRelSpec
  r3_spec : DfRelSpec
  mr_a_spec : DfRelSpec
  mr_b_spec : DfRelSpec
  all_base_rels : Array[DfRelSpec]
  filtered_rels : Array[String]
  rel_by_name : Map[String, DfRelSpec]
}

///|
fn df_pick_cardinality(rng : FuzzRng) -> @core.Cardinality {
  match rng.next_int(4) {
    0 => @core.Cardinality::OneToOne
    1 => @core.Cardinality::OneToMany
    2 => @core.Cardinality::ManyToOne
    _ => @core.Cardinality::ManyToMany
  }
}

///|
fn build_df_fuzz_schema(
  rng : FuzzRng,
) -> DfSchemaConfig raise @core.SchemaError {
  let avail_check = @core.CheckConstraint::new(
    "avail_ge_zero",
    @core.ScalarExpr::Compare(
      op=@core.ScalarCompareOp::Gte,
      lhs=@core.ScalarExpr::Column("balance"),
      rhs=@core.ScalarExpr::Column("reserved"),
    ),
  )
  let e0 = @core.Entity::new(
    "DfE0",
    properties=[
      @core.Property::int("seq", nullable=false),
      @core.Property::string(
        "label",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("init")),
        ),
      ),
      @core.Property::string("tag", nullable=true),
      @core.Property::int("score", nullable=true),
      @core.Property::int("alt_score", nullable=true),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
      @core.Property::decimal("reserved", precision=18, scale=6, nullable=true),
    ],
    check_constraints=[avail_check],
  )
  let e1 = @core.Entity::new("DfE1", properties=[
    @core.Property::int("seq", nullable=false),
    @core.Property::string(
      "label",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("init"))),
    ),
    @core.Property::string("tag", nullable=true),
    @core.Property::int("score", nullable=true),
    @core.Property::int("alt_score", nullable=true),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
    @core.Property::decimal("reserved", precision=18, scale=6, nullable=true),
  ])
  let e2 = @core.Entity::new("DfE2", properties=[
    @core.Property::int("seq", nullable=false),
    @core.Property::string(
      "label",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("init"))),
    ),
    @core.Property::string("tag", nullable=true),
    @core.Property::int("score", nullable=true),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
  ])

  let input_a = @core.Entity::new("DfInputA", properties=[
    @core.Property::int("seq", nullable=false),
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
  let input_b = @core.Entity::new("DfInputB", properties=[
    @core.Property::int("seq", nullable=false),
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
    "DfUnion",
    input_entities=["DfInputA", "DfInputB"],
    common_properties=[
      @core.Property::int("seq", nullable=false),
      @core.Property::string("label"),
      @core.Property::int("score", nullable=true),
    ],
  )

  let high_e0 = @core.Entity::filtered(
    "DfHighE0",
    base_entity="DfE0",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )
  let nested_high_e0 = @core.Entity::filtered(
    "DfNestedHighE0",
    base_entity="DfHighE0",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let high_union = @core.Entity::filtered(
    "DfHighUnion",
    base_entity="DfUnion",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )
  let high_input_a = @core.Entity::filtered(
    "DfHighInputA",
    base_entity="DfInputA",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )

  // R0: DfE0 -> DfE1
  let r0_card = df_pick_cardinality(rng)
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
    name=Some("DfR0"),
    source="DfE0",
    source_property="r0_src",
    target="DfE1",
    target_property="r0_tgt",
    cardinality=r0_card,
    is_target_reliance=r0_reliance,
    properties=r0_props,
  )
  let r0_spec : DfRelSpec = {
    name: "DfR0",
    source: "DfE0",
    target: "DfE1",
    cardinality: r0_card,
    is_symmetric: false,
    has_props: r0_has_props,
  }

  // R1: DfE1 -> DfE2
  let r1_card = df_pick_cardinality(rng)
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
    name=Some("DfR1"),
    source="DfE1",
    source_property="r1_src",
    target="DfE2",
    target_property="r1_tgt",
    cardinality=r1_card,
    is_target_reliance=r1_reliance,
    properties=r1_props,
  )
  let r1_spec : DfRelSpec = {
    name: "DfR1",
    source: "DfE1",
    target: "DfE2",
    cardinality: r1_card,
    is_symmetric: false,
    has_props: r1_has_props,
  }

  // R2: self-relation (50% symmetric n:n on DfE0, 25% n:1 tree on DfE2, 25% 1:1 on DfE2)
  let r2_mode = rng.next_int(4)
  let (r2, r2_spec) = if r2_mode < 2 {
    let sym_has_props = rng.chance(1, 2)
    let sym_props : Array[@core.Property] = if sym_has_props {
      [@core.Property::int("rank", nullable=true)]
    } else {
      []
    }
    let rel = @core.Relation::new(
      name=Some("DfR2"),
      source="DfE0",
      source_property="sym_peers",
      target="DfE0",
      target_property="sym_peers",
      cardinality=@core.Cardinality::ManyToMany,
      is_symmetric=true,
      properties=sym_props,
    )
    let spec : DfRelSpec = {
      name: "DfR2",
      source: "DfE0",
      target: "DfE0",
      cardinality: @core.Cardinality::ManyToMany,
      is_symmetric: true,
      has_props: sym_has_props,
    }
    (rel, spec)
  } else if r2_mode == 2 {
    let rel = @core.Relation::new(
      name=Some("DfR2"),
      source="DfE2",
      source_property="parent",
      target="DfE2",
      target_property="children",
      cardinality=@core.Cardinality::ManyToOne,
    )
    let spec : DfRelSpec = {
      name: "DfR2",
      source: "DfE2",
      target: "DfE2",
      cardinality: @core.Cardinality::ManyToOne,
      is_symmetric: false,
      has_props: false,
    }
    (rel, spec)
  } else {
    let r2_rel = rng.chance(1, 2)
    let rel = @core.Relation::new(
      name=Some("DfR2"),
      source="DfE2",
      source_property="buddy",
      target="DfE2",
      target_property="buddy_of",
      cardinality=@core.Cardinality::OneToOne,
      is_target_reliance=r2_rel,
    )
    let spec : DfRelSpec = {
      name: "DfR2",
      source: "DfE2",
      target: "DfE2",
      cardinality: @core.Cardinality::OneToOne,
      is_symmetric: false,
      has_props: false,
    }
    (rel, spec)
  }

  // R3: DfE2 -> DfUnion (50% ManyToOne InlineFK, 50% ManyToMany JoinTable)
  let r3_card = if rng.chance(1, 2) {
    @core.Cardinality::ManyToOne
  } else {
    @core.Cardinality::ManyToMany
  }
  let r3 = @core.Relation::new(
    name=Some("DfR3"),
    source="DfE2",
    source_property="union_ref",
    target="DfUnion",
    target_property="e2_refs",
    cardinality=r3_card,
  )
  let r3_spec : DfRelSpec = {
    name: "DfR3",
    source: "DfE2",
    target: "DfUnion",
    cardinality: r3_card,
    is_symmetric: false,
    has_props: false,
  }

  // FilteredRelation over DfR0
  let fr0_match = if r0_has_props {
    @core.BoolExp::atom("weight", @core.MatchOp::gte(Json::number(5.0)))
  } else {
    @core.BoolExp::atom("source.score", @core.MatchOp::gte(Json::number(5.0)))
  }
  let fr0 = @core.Relation::filtered(
    name="DfFilteredR0",
    base_relation="DfR0",
    source="DfE0",
    source_property="fr_r0_src",
    target="DfE1",
    target_property="fr_r0_tgt",
    cardinality=r0_card,
    match_exp=fr0_match,
  )

  // MergedRelation DfMrA + DfMrB -> DfMrUnion + FilteredRelation DfHighMrUnion
  let mr_a = @core.Relation::new(
    name=Some("DfMrA"),
    source="DfE0",
    source_property="mra_src",
    target="DfE1",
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
    name=Some("DfMrB"),
    source="DfE0",
    source_property="mrb_src",
    target="DfE1",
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
    name="DfMrUnion",
    input_relations=["DfMrA", "DfMrB"],
    source="DfE0",
    source_property="mru_src",
    target="DfE1",
    target_property="mru_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    common_properties=[@core.Property::int("weight", nullable=true)],
  )
  let high_mr_union = @core.Relation::filtered(
    name="DfHighMrUnion",
    base_relation="DfMrUnion",
    source="DfE0",
    source_property="hmru_src",
    target="DfE1",
    target_property="hmru_tgt",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "weight",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )

  let mr_a_spec : DfRelSpec = {
    name: "DfMrA",
    source: "DfE0",
    target: "DfE1",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
  }
  let mr_b_spec : DfRelSpec = {
    name: "DfMrB",
    source: "DfE0",
    target: "DfE1",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
  }
  let mr_union_spec : DfRelSpec = {
    name: "DfMrUnion",
    source: "DfE0",
    target: "DfE1",
    cardinality: @core.Cardinality::ManyToMany,
    is_symmetric: false,
    has_props: true,
  }

  let entities : Array[@core.Entity] = [
    e0, e1, e2, input_a, input_b, union_ent, high_e0, nested_high_e0, high_union,
    high_input_a,
  ]
  let filtered_entities : Array[String] = [
    "DfHighE0", "DfNestedHighE0", "DfHighUnion", "DfHighInputA",
  ]
  let has_linked_high_e0 = r0_card == @core.Cardinality::ManyToOne ||
    r0_card == @core.Cardinality::OneToOne
  if has_linked_high_e0 {
    let linked_high_e0 = @core.Entity::filtered(
      "DfLinkedHighE0",
      base_entity="DfE0",
      match_exp=@core.BoolExp::atom(
        "r0_src.score",
        @core.MatchOp::gte(Json::number(5.0)),
      ),
    )
    entities.push(linked_high_e0)
    filtered_entities.push("DfLinkedHighE0")
  }

  // Dedicated self-referential hierarchy relation on DfE2 (present in 100% of seeds for HierarchyMatch CTE parity)
  let e2_tree = @core.Relation::new(
    name=Some("DfE2Tree"),
    source="DfE2",
    source_property="tree_parent",
    target="DfE2",
    target_property="tree_children",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let e2_tree_spec : DfRelSpec = {
    name: "DfE2Tree",
    source: "DfE2",
    target: "DfE2",
    cardinality: @core.Cardinality::ManyToOne,
    is_symmetric: false,
    has_props: false,
  }

  let all_base_rels : Array[DfRelSpec] = [
    r0_spec, r1_spec, r2_spec, r3_spec, e2_tree_spec, mr_a_spec, mr_b_spec, mr_union_spec,
  ]
  let rel_by_name : Map[String, DfRelSpec] = Map([])
  for r in all_base_rels {
    rel_by_name.set(r.name, r)
  }

  let schema = @core.Schema::new(entities~, relations=[
    r0, r1, r2, r3, e2_tree, fr0, mr_a, mr_b, mr_union, high_mr_union,
  ])
  {
    schema,
    plain_entities: ["DfE0", "DfE1", "DfE2"],
    merged_inputs: ["DfInputA", "DfInputB"],
    filtered_entities,
    has_linked_high_e0,
    r0_spec,
    r1_spec,
    r2_spec,
    r3_spec,
    mr_a_spec,
    mr_b_spec,
    all_base_rels,
    filtered_rels: ["DfFilteredR0", "DfHighMrUnion"],
    rel_by_name,
  }
}

///|
fn DfSchemaConfig::all_entity_names(self : DfSchemaConfig) -> Array[String] {
  let out : Array[String] = []
  for n in self.plain_entities {
    out.push(n)
  }
  out.push("DfUnion")
  for n in self.merged_inputs {
    out.push(n)
  }
  for n in self.filtered_entities {
    out.push(n)
  }
  out
}

///|
fn DfSchemaConfig::all_relation_names(self : DfSchemaConfig) -> Array[String] {
  let out : Array[String] = []
  for r in self.all_base_rels {
    out.push(r.name)
  }
  for n in self.filtered_rels {
    out.push(n)
  }
  out
}

///|
/// Explicit bidirectional ID bijection between SQLite logical IDs and PostgreSQL logical IDs,
/// keyed by physical entity/relation domain so views & merged inputs share one canonical identity.
priv struct DfIdBijection {
  table_map : @storage.EntityToTableMap
  ent_s2p : Map[String, String]
  ent_p2s : Map[String, String]
  rel_s2p : Map[String, String]
  rel_p2s : Map[String, String]
}

///|
fn DfIdBijection::new(table_map : @storage.EntityToTableMap) -> DfIdBijection {
  {
    table_map,
    ent_s2p: Map([]),
    ent_p2s: Map([]),
    rel_s2p: Map([]),
    rel_p2s: Map([]),
  }
}

///|
fn DfIdBijection::phys_entity(self : DfIdBijection, name : String) -> String {
  self.table_map.resolve_base_entity_name(name)
}

///|
fn DfIdBijection::phys_rel(self : DfIdBijection, name : String) -> String {
  self.table_map.resolve_base_relation_name(name)
}

///|
fn DfIdBijection::register_entity(
  self : DfIdBijection,
  entity_name : String,
  sql_id : String,
  pg_id : String,
  ctx : String,
) -> Unit raise {
  let phys = self.phys_entity(entity_name)
  let sk = phys + ":" + sql_id
  let pk = phys + ":" + pg_id
  match self.ent_s2p.get(sk) {
    Some(existing) if existing != pg_id =>
      fail(
        ctx +
        " [bijection-conflict] entity " +
        sk +
        " already maps to PG " +
        existing +
        ", got " +
        pg_id,
      )
    _ => ()
  }
  match self.ent_p2s.get(pk) {
    Some(existing) if existing != sql_id =>
      fail(
        ctx +
        " [bijection-conflict] PG entity " +
        pk +
        " already maps to SQLite " +
        existing +
        ", got " +
        sql_id,
      )
    _ => ()
  }
  self.ent_s2p.set(sk, pg_id)
  self.ent_p2s.set(pk, sql_id)
}

///|
fn DfIdBijection::register_join_rel(
  self : DfIdBijection,
  rel_name : String,
  sql_id : String,
  pg_id : String,
  ctx : String,
) -> Unit raise {
  let phys = self.phys_rel(rel_name)
  let sk = phys + ":" + sql_id
  let pk = phys + ":" + pg_id
  match self.rel_s2p.get(sk) {
    Some(existing) if existing != pg_id =>
      fail(
        ctx +
        " [bijection-conflict] rel " +
        sk +
        " already maps to PG " +
        existing +
        ", got " +
        pg_id,
      )
    _ => ()
  }
  match self.rel_p2s.get(pk) {
    Some(existing) if existing != sql_id =>
      fail(
        ctx +
        " [bijection-conflict] PG rel " +
        pk +
        " already maps to SQLite " +
        existing +
        ", got " +
        sql_id,
      )
    _ => ()
  }
  self.rel_s2p.set(sk, pg_id)
  self.rel_p2s.set(pk, sql_id)
}

///|
fn DfIdBijection::entity_to_pg(
  self : DfIdBijection,
  entity_name : String,
  sql_id : String,
  ctx : String,
) -> String raise {
  let phys = self.phys_entity(entity_name)
  match self.ent_s2p.get(phys + ":" + sql_id) {
    Some(pid) => pid
    None =>
      fail(
        ctx +
        " [bijection-missing] no PG id mapped for SQLite entity " +
        phys +
        ":" +
        sql_id,
      )
  }
}

///|
fn DfIdBijection::entity_to_sqlite(
  self : DfIdBijection,
  entity_name : String,
  pg_id : String,
  ctx : String,
) -> String raise {
  let phys = self.phys_entity(entity_name)
  match self.ent_p2s.get(phys + ":" + pg_id) {
    Some(sid) => sid
    None =>
      fail(
        ctx +
        " [bijection-missing] no SQLite id mapped for PG entity " +
        phys +
        ":" +
        pg_id,
      )
  }
}

///|
fn DfIdBijection::has_entity_sql(
  self : DfIdBijection,
  entity_name : String,
  sql_id : String,
) -> Bool {
  self.ent_s2p.contains(self.phys_entity(entity_name) + ":" + sql_id)
}

///|
fn DfIdBijection::has_join_rel_sql(
  self : DfIdBijection,
  rel_name : String,
  sql_id : String,
) -> Bool {
  self.rel_s2p.contains(self.phys_rel(rel_name) + ":" + sql_id)
}

///|
fn DfIdBijection::rel_to_pg(
  self : DfIdBijection,
  rel_name : String,
  sql_id : String,
  ctx : String,
) -> String raise {
  let phys = self.phys_rel(rel_name)
  match self.rel_s2p.get(phys + ":" + sql_id) {
    Some(pid) => pid
    None =>
      fail(
        ctx +
        " [bijection-missing] no PG link_id mapped for SQLite relation " +
        phys +
        ":" +
        sql_id,
      )
  }
}

///|
fn DfIdBijection::rel_to_sqlite(
  self : DfIdBijection,
  rel_name : String,
  pg_id : String,
  ctx : String,
) -> String raise {
  let phys = self.phys_rel(rel_name)
  match self.table_map.get_relation(phys) {
    Some(rm) =>
      match rm.layout {
        @storage.RelationLayout::JoinTable(..) =>
          match self.rel_p2s.get(phys + ":" + pg_id) {
            Some(sid) => sid
            None =>
              fail(
                ctx +
                " [bijection-missing] no SQLite link_id mapped for PG relation " +
                phys +
                ":" +
                pg_id,
              )
          }
        @storage.RelationLayout::InlineForeignKey(..) =>
          self.inline_link_id_to_sqlite(rm, pg_id, ctx)
      }
    None =>
      fail(
        ctx + " [bijection-missing] unknown physical relation '" + phys + "'",
      )
  }
}

///|
fn split_arrow_pair(s : String) -> (String, String)? {
  let chars = s.to_array()
  let n = chars.length()
  let mut idx = -1
  for i = 0; i + 1 < n; i = i + 1 {
    if chars[i] == '-' && chars[i + 1] == '>' {
      idx = i
      break
    }
  }
  if idx < 0 {
    return None
  }
  let left = StringBuilder()
  for i = 0; i < idx; i = i + 1 {
    left.write_char(chars[i])
  }
  let right = StringBuilder()
  for i = idx + 2; i < n; i = i + 1 {
    right.write_char(chars[i])
  }
  Some((left.to_string(), right.to_string()))
}

///|
fn DfIdBijection::inline_link_id_to_sqlite(
  self : DfIdBijection,
  rm : @storage.RelationMapping,
  pg_link_id : String,
  ctx : String,
) -> String raise {
  match split_arrow_pair(pg_link_id) {
    Some((ps, pt)) => {
      let ss = self.entity_to_sqlite(rm.source_entity, ps, ctx)
      let st = self.entity_to_sqlite(rm.target_entity, pt, ctx)
      ss + "->" + st
    }
    None =>
      fail(
        ctx +
        " [bijection-inline] expected 'src->tgt' inline link id, got '" +
        pg_link_id +
        "'",
      )
  }
}

///|
fn DfIdBijection::record_id_to_sqlite(
  self : DfIdBijection,
  record_name : String,
  pg_id : String,
  ctx : String,
) -> String raise {
  if self.table_map.is_entity_or_entity_view(record_name) {
    self.entity_to_sqlite(record_name, pg_id, ctx)
  } else if self.table_map.is_relation_or_relation_view(record_name) {
    self.rel_to_sqlite(record_name, pg_id, ctx)
  } else {
    fail(ctx + " [bijection] unknown record_name '" + record_name + "'")
  }
}

///|
/// Normalizes a field map of an entity/relation record from PG ID space back to SQLite ID space.
fn DfIdBijection::normalize_pg_fields(
  self : DfIdBijection,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
  ctx : String,
) -> Map[String, @driver.SqlValue] raise {
  let out : Map[String, @driver.SqlValue] = Map([])
  if self.table_map.is_entity_or_entity_view(record_name) {
    let phys = self.phys_entity(record_name)
    let em = self.table_map.get_entity(phys).unwrap()
    // Build map of inline FK property -> target entity name
    let fk_targets : Map[String, String] = Map([])
    for rname in self.table_map.relation_order {
      match self.table_map.get_relation(rname) {
        Some(rm) =>
          match rm.layout {
            @storage.RelationLayout::InlineForeignKey(
              host_entity~,
              fk_property~,
              target_entity~,
              ..
            ) =>
              if host_entity == phys {
                fk_targets.set(fk_property, target_entity)
              }
            _ => ()
          }
        None => ()
      }
    }
    let keys : Array[String] = []
    fields.each(fn(k, _v) { keys.push(k) })
    for k in keys {
      let v = fields.get(k).unwrap()
      if k == "id" {
        match v {
          @driver.SqlValue::Text(pid) =>
            out.set(
              k,
              @driver.SqlValue::Text(self.entity_to_sqlite(phys, pid, ctx)),
            )
          _ => out.set(k, v)
        }
      } else {
        match fk_targets.get(k) {
          Some(tgt_ent) =>
            match v {
              @driver.SqlValue::Text(pid) =>
                out.set(
                  k,
                  @driver.SqlValue::Text(
                    self.entity_to_sqlite(tgt_ent, pid, ctx),
                  ),
                )
              _ => out.set(k, v)
            }
          None => {
            let _ = em
            out.set(k, v)
          }
        }
      }
    }
  } else if self.table_map.is_relation_or_relation_view(record_name) {
    let phys = self.phys_rel(record_name)
    let rm = self.table_map.get_relation(phys).unwrap()
    let keys : Array[String] = []
    fields.each(fn(k, _v) { keys.push(k) })
    for k in keys {
      let v = fields.get(k).unwrap()
      if k == "id" {
        match v {
          @driver.SqlValue::Text(pid) =>
            out.set(
              k,
              @driver.SqlValue::Text(self.rel_to_sqlite(phys, pid, ctx)),
            )
          _ => out.set(k, v)
        }
      } else if k == "source_id" {
        match v {
          @driver.SqlValue::Text(pid) =>
            out.set(
              k,
              @driver.SqlValue::Text(
                self.entity_to_sqlite(rm.source_entity, pid, ctx),
              ),
            )
          _ => out.set(k, v)
        }
      } else if k == "target_id" {
        match v {
          @driver.SqlValue::Text(pid) =>
            out.set(
              k,
              @driver.SqlValue::Text(
                self.entity_to_sqlite(rm.target_entity, pid, ctx),
              ),
            )
          _ => out.set(k, v)
        }
      } else {
        out.set(k, v)
      }
    }
  } else {
    fields.each(fn(k, v) { out.set(k, v) })
  }
  out
}

///|
fn df_canonical_fields_str(fields : Map[String, @driver.SqlValue]) -> String {
  let keys : Array[String] = []
  fields.each(fn(k, _v) { keys.push(k) })
  keys.sort()
  let parts : Array[String] = []
  for k in keys {
    parts.push(k + "=" + fuzz_sql_value_str(fields.get(k).unwrap()))
  }
  "{" + parts.join(",") + "}"
}

///|
fn df_classify_storage_error(err : @storage.StorageError) -> String {
  match err {
    @storage.StorageError::UnknownEntity(_) => "UnknownEntity"
    @storage.StorageError::UnknownProperty(..) => "UnknownProperty"
    @storage.StorageError::UnknownRelation(..) => "UnknownRelation"
    @storage.StorageError::RecordNotFound(..) => "RecordNotFound"
    @storage.StorageError::UniqueConstraintViolation(..) =>
      "UniqueConstraintViolation"
    @storage.StorageError::NonNullConstraintViolation(..) =>
      "NonNullConstraintViolation"
    @storage.StorageError::CheckConstraintViolation(..) =>
      "CheckConstraintViolation"
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      "UniqueViolation"
    @storage.StorageError::Driver(@driver.DriverError::CheckViolation(..)) =>
      "CheckViolation"
    @storage.StorageError::Driver(@driver.DriverError::ForeignKeyViolation(..)) =>
      "ForeignKeyViolation"
    @storage.StorageError::Driver(@driver.DriverError::NotNullViolation(..)) =>
      "NotNullViolation"
    @storage.StorageError::Driver(_) => "DriverOther"
    @storage.StorageError::OlderInternalState(..) => "OlderInternalState"
    @storage.StorageError::InvalidRecord(_) => "InvalidRecord"
    @storage.StorageError::InvalidQuery(_) => "InvalidQuery"
    @storage.StorageError::Unsupported(_) => "Unsupported"
  }
}

///|
fn df_describe_driver_error(d : @driver.DriverError) -> String {
  match d {
    @driver.DriverError::ConnectionFailed(m) => "ConnectionFailed(" + m + ")"
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      "QueryFailed(" + sqlstate.unwrap_or("") + ":" + message + ")"
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      "UniqueViolation(" + constraint.unwrap_or("") + ":" + message + ")"
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      "CheckViolation(" + constraint.unwrap_or("") + ":" + message + ")"
    @driver.DriverError::ForeignKeyViolation(message~) =>
      "ForeignKeyViolation(" + message + ")"
    @driver.DriverError::NotNullViolation(column~, message~) =>
      "NotNullViolation(" + column.unwrap_or("") + ":" + message + ")"
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      "RetryableConflict(" + sqlstate.unwrap_or("") + ":" + message + ")"
    @driver.DriverError::TransactionCapability(m) =>
      "TransactionCapability(" + m + ")"
    @driver.DriverError::ConnectionBusy(m) => "ConnectionBusy(" + m + ")"
    @driver.DriverError::Closed => "Closed"
    @driver.DriverError::Unsupported(m) => "Unsupported(" + m + ")"
  }
}

///|
fn df_describe_storage_error(err : @storage.StorageError) -> String {
  match err {
    @storage.StorageError::UnknownEntity(e) => "UnknownEntity(" + e + ")"
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      "UnknownProperty(" + entity + "." + property + ")"
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      "UnknownRelation(" + owner + "." + relation + ")"
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      "RecordNotFound(" + entity + "#" + id + ")"
    @storage.StorageError::UniqueConstraintViolation(entity~, message~, ..) =>
      "UniqueConstraintViolation(" + entity + ":" + message + ")"
    @storage.StorageError::NonNullConstraintViolation(
      entity~,
      property~,
      message~,
      ..
    ) =>
      "NonNullConstraintViolation(" +
      entity +
      "." +
      property +
      ":" +
      message +
      ")"
    @storage.StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      message~,
      ..
    ) =>
      "CheckConstraintViolation(" +
      entity +
      "." +
      constraint +
      ":" +
      message +
      ")"
    @storage.StorageError::Driver(d) =>
      "Driver(" + df_describe_driver_error(d) + ")"
    @storage.StorageError::OlderInternalState(key~, message~) =>
      "OlderInternalState(" + key + ":" + message + ")"
    @storage.StorageError::InvalidRecord(m) => "InvalidRecord(" + m + ")"
    @storage.StorageError::InvalidQuery(m) => "InvalidQuery(" + m + ")"
    @storage.StorageError::Unsupported(m) => "Unsupported(" + m + ")"
  }
}

///|
fn df_mutation_kind_str(k : @core.MutationEventKind) -> String {
  match k {
    @core.MutationEventKind::Create => "Create"
    @core.MutationEventKind::Update => "Update"
    @core.MutationEventKind::Delete => "Delete"
    @core.MutationEventKind::Any => "Any"
  }
}

///|
fn df_copy_fields(
  src : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  src.each(fn(k, v) { out.set(k, v) })
  out
}

///|
fn df_translate_rel_op(
  bijection : DfIdBijection,
  owner_entity : String,
  rel_prop : String,
  op : @storage.RelationWriteOp,
  src_nodes : Array[@storage.NestedWriteNode],
  out_nodes : Array[@storage.NestedWriteNode],
  ctx : String,
) -> @storage.RelationWriteOp raise {
  let ep_opt = bijection.table_map.get_relation_endpoint(owner_entity, rel_prop)
  match ep_opt {
    None => op
    Some(ep) => {
      let tgt = ep.target_entity
      match op {
        @storage.RelationWriteOp::Unlink => @storage.RelationWriteOp::Unlink
        @storage.RelationWriteOp::LinkId(id~, properties~) =>
          @storage.RelationWriteOp::LinkId(
            id=bijection.entity_to_pg(tgt, id, ctx),
            properties=df_copy_fields(properties),
          )
        @storage.RelationWriteOp::LinkManyIds(items) => {
          let translated : Array[(String, Map[String, @driver.SqlValue])] = []
          for pair in items {
            let (id, props) = pair
            translated.push(
              (bijection.entity_to_pg(tgt, id, ctx), df_copy_fields(props)),
            )
          }
          @storage.RelationWriteOp::LinkManyIds(translated)
        }
        @storage.RelationWriteOp::CreateNested(node_index~, properties~) => {
          let src_node = src_nodes[node_index]
          let new_rels : Map[String, @storage.RelationWriteOp] = Map([])
          let rkeys : Array[String] = []
          src_node.relations.each(fn(k, _v) { rkeys.push(k) })
          rkeys.sort()
          for rk in rkeys {
            let rop = src_node.relations.get(rk).unwrap()
            new_rels.set(
              rk,
              df_translate_rel_op(
                bijection, tgt, rk, rop, src_nodes, out_nodes, ctx,
              ),
            )
          }
          let new_idx = out_nodes.length()
          out_nodes.push(
            @storage.NestedWriteNode::new(
              fields=df_copy_fields(src_node.fields),
              relations=new_rels,
            ),
          )
          @storage.RelationWriteOp::CreateNested(
            node_index=new_idx,
            properties=df_copy_fields(properties),
          )
        }
        @storage.RelationWriteOp::CreateNestedMany(items) => {
          let translated : Array[(Int32, Map[String, @driver.SqlValue])] = []
          for pair in items {
            let (node_index, props) = pair
            let src_node = src_nodes[node_index]
            let new_rels : Map[String, @storage.RelationWriteOp] = Map([])
            let rkeys : Array[String] = []
            src_node.relations.each(fn(k, _v) { rkeys.push(k) })
            rkeys.sort()
            for rk in rkeys {
              let rop = src_node.relations.get(rk).unwrap()
              new_rels.set(
                rk,
                df_translate_rel_op(
                  bijection, tgt, rk, rop, src_nodes, out_nodes, ctx,
                ),
              )
            }
            let new_idx = out_nodes.length()
            out_nodes.push(
              @storage.NestedWriteNode::new(
                fields=df_copy_fields(src_node.fields),
                relations=new_rels,
              ),
            )
            translated.push((new_idx, df_copy_fields(props)))
          }
          @storage.RelationWriteOp::CreateNestedMany(translated)
        }
      }
    }
  }
}

///|
fn df_translate_write_with_relations(
  bijection : DfIdBijection,
  entity : String,
  w : @storage.WriteWithRelations,
  ctx : String,
) -> @storage.WriteWithRelations raise {
  let out_nodes : Array[@storage.NestedWriteNode] = []
  let out_rels : Map[String, @storage.RelationWriteOp] = Map([])
  let rkeys : Array[String] = []
  w.relations.each(fn(k, _v) { rkeys.push(k) })
  rkeys.sort()
  for rk in rkeys {
    let rop = w.relations.get(rk).unwrap()
    out_rels.set(
      rk,
      df_translate_rel_op(
        bijection,
        entity,
        rk,
        rop,
        w.nested_nodes,
        out_nodes,
        ctx,
      ),
    )
  }
  @storage.WriteWithRelations::new(
    fields=df_copy_fields(w.fields),
    relations=out_rels,
    nested_nodes=out_nodes,
  )
}

///|
priv enum DfOpIntent {
  CreateEntity(String, Map[String, @driver.SqlValue])
  CreateWithRelations(String, @storage.WriteWithRelations)
  UpdateEntity(String, String, Map[String, @driver.SqlValue])
  AtomicDeltaDecimal(String, String, Map[String, @driver.SqlValue])
  UpdateWithRelations(String, String, @storage.WriteWithRelations)
  CreateRelation(String, String, String, Map[String, @driver.SqlValue])
  UpdateRelationById(String, String, Map[String, @driver.SqlValue])
  UpdateRelationByMatch(String, String, Map[String, @driver.SqlValue])
  DeleteRelation(String, String, String)
  DeleteEntity(String, String)
  GuardFailFast(Int32, String?, String?, String?)
}

///|
fn DfOpIntent::describe(self : DfOpIntent) -> String {
  match self {
    DfOpIntent::CreateEntity(e, _) => "create(" + e + ")"
    DfOpIntent::CreateWithRelations(e, _) => "create_with_relations(" + e + ")"
    DfOpIntent::UpdateEntity(e, id, _) => "update(" + e + "#" + id + ")"
    DfOpIntent::AtomicDeltaDecimal(e, id, _) =>
      "atomic_delta(" + e + "#" + id + ")"
    DfOpIntent::UpdateWithRelations(e, id, _) =>
      "update_with_relations(" + e + "#" + id + ")"
    DfOpIntent::CreateRelation(r, s, t, _) =>
      "create_relation(" + r + "," + s + "->" + t + ")"
    DfOpIntent::UpdateRelationById(r, lid, _) =>
      "update_relation_by_id(" + r + "#" + lid + ")"
    DfOpIntent::UpdateRelationByMatch(r, lid, _) =>
      "update_relation(" + r + "#" + lid + ")"
    DfOpIntent::DeleteRelation(r, s, t) =>
      "delete_relation(" + r + "," + s + "->" + t + ")"
    DfOpIntent::DeleteEntity(e, id) => "delete(" + e + "#" + id + ")"
    DfOpIntent::GuardFailFast(k, _, _, _) =>
      "guard_fail_fast(" + k.to_string() + ")"
  }
}

///|
fn DfOpIntent::translate_to_pg(
  self : DfOpIntent,
  bijection : DfIdBijection,
  cfg : DfSchemaConfig,
  ctx : String,
) -> DfOpIntent raise {
  match self {
    DfOpIntent::CreateEntity(e, fields) =>
      DfOpIntent::CreateEntity(e, df_copy_fields(fields))
    DfOpIntent::CreateWithRelations(e, w) =>
      DfOpIntent::CreateWithRelations(
        e,
        df_translate_write_with_relations(bijection, e, w, ctx),
      )
    DfOpIntent::UpdateEntity(e, id, patch) =>
      DfOpIntent::UpdateEntity(
        e,
        bijection.entity_to_pg(e, id, ctx),
        df_copy_fields(patch),
      )
    DfOpIntent::AtomicDeltaDecimal(e, id, deltas) =>
      DfOpIntent::AtomicDeltaDecimal(
        e,
        bijection.entity_to_pg(e, id, ctx),
        df_copy_fields(deltas),
      )
    DfOpIntent::UpdateWithRelations(e, id, w) =>
      DfOpIntent::UpdateWithRelations(
        e,
        bijection.entity_to_pg(e, id, ctx),
        df_translate_write_with_relations(bijection, e, w, ctx),
      )
    DfOpIntent::CreateRelation(r, s, t, props) => {
      let spec = cfg.rel_by_name.get(r).unwrap()
      DfOpIntent::CreateRelation(
        r,
        bijection.entity_to_pg(spec.source, s, ctx),
        bijection.entity_to_pg(spec.target, t, ctx),
        df_copy_fields(props),
      )
    }
    DfOpIntent::UpdateRelationById(r, lid, patch) =>
      DfOpIntent::UpdateRelationById(
        r,
        bijection.rel_to_pg(r, lid, ctx),
        df_copy_fields(patch),
      )
    DfOpIntent::UpdateRelationByMatch(r, lid, patch) =>
      DfOpIntent::UpdateRelationByMatch(
        r,
        bijection.rel_to_pg(r, lid, ctx),
        df_copy_fields(patch),
      )
    DfOpIntent::DeleteRelation(r, s, t) => {
      let spec = cfg.rel_by_name.get(r).unwrap()
      DfOpIntent::DeleteRelation(
        r,
        bijection.entity_to_pg(spec.source, s, ctx),
        bijection.entity_to_pg(spec.target, t, ctx),
      )
    }
    DfOpIntent::DeleteEntity(e, id) =>
      DfOpIntent::DeleteEntity(e, bijection.entity_to_pg(e, id, ctx))
    DfOpIntent::GuardFailFast(kind, maybe_a_id, maybe_e0_id, maybe_e1_id) => {
      let translated_a = match maybe_a_id {
        Some(id) => Some(bijection.entity_to_pg("DfInputA", id, ctx))
        None => None
      }
      let translated_e0 = match maybe_e0_id {
        Some(id) => Some(bijection.entity_to_pg("DfE0", id, ctx))
        None => None
      }
      let translated_e1 = match maybe_e1_id {
        Some(id) => Some(bijection.entity_to_pg("DfE1", id, ctx))
        None => None
      }
      DfOpIntent::GuardFailFast(
        kind, translated_a, translated_e0, translated_e1,
      )
    }
  }
}

///|
async fn execute_df_intent(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  intent : DfOpIntent,
  events : Array[@storage.RecordMutationEvent],
) -> @storage.StorageError? {
  try {
    match intent {
      DfOpIntent::CreateEntity(e, fields) => {
        let _ = storage.create(@kernel.Cap::mint(), driver, e, fields, events)
      }
      DfOpIntent::CreateWithRelations(e, w) => {
        let _ = storage.create_with_relations(
          @kernel.Cap::mint(),
          driver,
          e,
          w,
          events,
        )
      }
      DfOpIntent::UpdateEntity(e, id, patch) => {
        let _ = storage.update(
          @kernel.Cap::mint(),
          driver,
          e,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
          patch,
          events,
        )
      }
      DfOpIntent::AtomicDeltaDecimal(e, id, deltas) => {
        let _ = storage.atomic_delta(
          @kernel.Cap::mint(),
          driver,
          e,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
          deltas,
          events,
          old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
        )
      }
      DfOpIntent::UpdateWithRelations(e, id, w) => {
        let _ = storage.update_with_relations(
          @kernel.Cap::mint(),
          driver,
          e,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
          w,
          events,
        )
      }
      DfOpIntent::CreateRelation(r, s, t, props) => {
        let _ = storage.create_relation(
          @kernel.Cap::mint(),
          driver,
          r,
          s,
          t,
          events,
          properties=props,
        )
      }
      DfOpIntent::UpdateRelationById(r, lid, patch) => {
        let _ = storage.update_relation_by_id(
          @kernel.Cap::mint(),
          driver,
          r,
          lid,
          patch,
          events,
        )
      }
      DfOpIntent::UpdateRelationByMatch(r, lid, patch) => {
        let _ = storage.update_relation(
          @kernel.Cap::mint(),
          driver,
          r,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
          patch,
          events,
        )
      }
      DfOpIntent::DeleteRelation(r, s, t) => {
        let _ = storage.delete_relation(
          @kernel.Cap::mint(),
          driver,
          r,
          s,
          t,
          events,
        )
      }
      DfOpIntent::DeleteEntity(e, id) => {
        let _ = storage.delete(
          @kernel.Cap::mint(),
          driver,
          e,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
          events,
        )
      }
      DfOpIntent::GuardFailFast(kind, maybe_a_id, maybe_e0_id, maybe_e1_id) =>
        match kind {
          0 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfUnion",
              d,
              events,
            )
          }
          1 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfHighUnion",
              d,
              events,
            )
          }
          2 => {
            let _ = storage.create_relation(
              @kernel.Cap::mint(),
              driver,
              "DfMrUnion",
              "x",
              "y",
              events,
            )
          }
          3 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            d.set("tagB", @driver.SqlValue::Text("polluted"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfInputA",
              d,
              events,
            )
          }
          4 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            d.set("__type", @driver.SqlValue::Text("DfInputB"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfInputA",
              d,
              events,
            )
          }
          5 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            d.set("no_such_col", @driver.SqlValue::Int(1L))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfE0",
              d,
              events,
            )
          }
          6 => {
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("illegal"))
            let rels : Map[String, @storage.RelationWriteOp] = Map([])
            rels.set("no_such_rel", @storage.RelationWriteOp::Unlink)
            let _ = storage.create_with_relations(
              @kernel.Cap::mint(),
              driver,
              "DfE0",
              @storage.WriteWithRelations::new(fields=d, relations=rels),
              events,
            )
          }
          7 =>
            match (maybe_e0_id, maybe_e1_id) {
              (Some(e0), Some(e1)) => {
                let props : Map[String, @driver.SqlValue] = Map([])
                props.set("kindB", @driver.SqlValue::Text("polluted"))
                let _ = storage.create_relation(
                  @kernel.Cap::mint(),
                  driver,
                  "DfMrA",
                  e0,
                  e1,
                  events,
                  properties=props,
                )
              }
              _ => {
                let d : Map[String, @driver.SqlValue] = Map([])
                d.set("seq", @driver.SqlValue::Int(999L))
                d.set("label", @driver.SqlValue::Text("illegal"))
                let _ = storage.create(
                  @kernel.Cap::mint(),
                  driver,
                  "DfUnion",
                  d,
                  events,
                )
              }
            }
          8 => {
            // Missing required non-null property `seq` on DfE0
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("label", @driver.SqlValue::Text("missing_seq"))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfE0",
              d,
              events,
            )
          }
          9 => {
            // CheckConstraint violation on create (9.500000 < 10.000000)
            let d : Map[String, @driver.SqlValue] = Map([])
            d.set("seq", @driver.SqlValue::Int(999L))
            d.set("label", @driver.SqlValue::Text("check_fail_create"))
            d.set("balance", @driver.SqlValue::Decimal(fuzz_dec("9.500000")))
            d.set("reserved", @driver.SqlValue::Decimal(fuzz_dec("10.000000")))
            let _ = storage.create(
              @kernel.Cap::mint(),
              driver,
              "DfE0",
              d,
              events,
            )
          }
          10 =>
            match maybe_e0_id {
              Some(e0id) => {
                // CheckConstraint violation on update (-100.000000 < -12.500000)
                let d : Map[String, @driver.SqlValue] = Map([])
                d.set(
                  "balance",
                  @driver.SqlValue::Decimal(fuzz_dec("-100.000000")),
                )
                d.set(
                  "reserved",
                  @driver.SqlValue::Decimal(fuzz_dec("-12.500000")),
                )
                let _ = storage.update(
                  @kernel.Cap::mint(),
                  driver,
                  "DfE0",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e0id)),
                  d,
                  events,
                )
              }
              None => {
                let d : Map[String, @driver.SqlValue] = Map([])
                d.set("seq", @driver.SqlValue::Int(999L))
                d.set("label", @driver.SqlValue::Text("check_fail_fallback"))
                d.set(
                  "balance",
                  @driver.SqlValue::Decimal(fuzz_dec("0.000000")),
                )
                d.set(
                  "reserved",
                  @driver.SqlValue::Decimal(fuzz_dec("0.000001")),
                )
                let _ = storage.create(
                  @kernel.Cap::mint(),
                  driver,
                  "DfE0",
                  d,
                  events,
                )
              }
            }
          _ =>
            match maybe_a_id {
              Some(aid) => {
                let d : Map[String, @driver.SqlValue] = Map([])
                d.set("__type", @driver.SqlValue::Text("DfInputB"))
                let _ = storage.update(
                  @kernel.Cap::mint(),
                  driver,
                  "DfInputA",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
                  d,
                  events,
                )
              }
              None => {
                let d : Map[String, @driver.SqlValue] = Map([])
                d.set("seq", @driver.SqlValue::Int(999L))
                d.set("label", @driver.SqlValue::Text("illegal"))
                let _ = storage.create(
                  @kernel.Cap::mint(),
                  driver,
                  "DfUnion",
                  d,
                  events,
                )
              }
            }
        }
    }
    None
  } catch {
    err => Some(err)
  }
}

///|
priv struct DfSnapshot {
  rows : Map[String, Map[String, Map[String, @driver.SqlValue]]]
}

///|
fn df_link_key(rec : @storage.Record) -> String {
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
async fn take_df_snapshot(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  cfg : DfSchemaConfig,
  ctx : String,
) -> DfSnapshot {
  let rows : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([])
  for ename in cfg.all_entity_names() {
    let recs = storage.find(driver, ename, query=@storage.AttributeQuery::All)
    let m : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for rec in recs {
      let id = rec.id().unwrap()
      if m.contains(id) {
        fail(ctx + " [unique-id] duplicate entity id '" + id + "' in " + ename)
      }
      m.set(id, df_copy_fields(rec.fields))
    }
    rows.set(ename, m)
  }
  for rname in cfg.all_relation_names() {
    let recs = storage.find_relations(driver, rname)
    let m : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for rec in recs {
      let id = df_link_key(rec)
      if m.contains(id) {
        fail(
          ctx + " [unique-id] duplicate relation id '" + id + "' in " + rname,
        )
      }
      m.set(id, df_copy_fields(rec.fields))
    }
    rows.set(rname, m)
  }
  { rows, }
}

///|
fn df_event_signature_sqlite(ev : @storage.RecordMutationEvent) -> String {
  let keys = fuzz_sort_strings(ev.changed_keys)
  let rec_s = match ev.record {
    Some(r) => df_canonical_fields_str(r.fields)
    None => "None"
  }
  let old_s = match ev.old_record {
    Some(r) => df_canonical_fields_str(r.fields)
    None => "None"
  }
  df_mutation_kind_str(ev.kind) +
  "|" +
  ev.record_name +
  "|" +
  ev.record_id +
  "|keys=" +
  fuzz_join_strings(keys) +
  "|rec=" +
  rec_s +
  "|old=" +
  old_s
}

///|
fn df_event_signature_pg_normalized(
  bijection : DfIdBijection,
  ev : @storage.RecordMutationEvent,
  ctx : String,
) -> String raise {
  let mapped_id = bijection.record_id_to_sqlite(
    ev.record_name,
    ev.record_id,
    ctx,
  )
  let keys = fuzz_sort_strings(ev.changed_keys)
  let rec_s = match ev.record {
    Some(r) =>
      df_canonical_fields_str(
        bijection.normalize_pg_fields(ev.record_name, r.fields, ctx),
      )
    None => "None"
  }
  let old_s = match ev.old_record {
    Some(r) =>
      df_canonical_fields_str(
        bijection.normalize_pg_fields(ev.record_name, r.fields, ctx),
      )
    None => "None"
  }
  df_mutation_kind_str(ev.kind) +
  "|" +
  ev.record_name +
  "|" +
  mapped_id +
  "|keys=" +
  fuzz_join_strings(keys) +
  "|rec=" +
  rec_s +
  "|old=" +
  old_s
}

///|
/// Reconciles SQLite vs PG event streams in lockstep:
/// 1. Verifies identical `(kind, record_name)` group sizes;
/// 2. Registers brand-new physical entity and JoinTable relation IDs into `bijection`;
/// 3. Compares full normalized event multisets (mapped record_id, changed_keys, record & old_record).
fn reconcile_df_events(
  sql_events : Array[@storage.RecordMutationEvent],
  raw_pg_events : Array[@storage.RecordMutationEvent],
  bijection : DfIdBijection,
  ctx : String,
  fault : DfFault,
) -> Unit raise {
  let pg_events : Array[@storage.RecordMutationEvent] = []
  for ev in raw_pg_events {
    pg_events.push(ev)
  }
  if fault == DfFault::DropPgEvent && pg_events.length() > 0 {
    let _ = pg_events.pop()
  }

  let sql_groups : Map[String, Array[@storage.RecordMutationEvent]] = Map([])
  let pg_groups : Map[String, Array[@storage.RecordMutationEvent]] = Map([])
  let all_keys_set : Map[String, Bool] = Map([])
  for ev in sql_events {
    let k = df_mutation_kind_str(ev.kind) + "|" + ev.record_name
    all_keys_set.set(k, true)
    match sql_groups.get(k) {
      Some(arr) => arr.push(ev)
      None => sql_groups.set(k, [ev])
    }
  }
  for ev in pg_events {
    let k = df_mutation_kind_str(ev.kind) + "|" + ev.record_name
    all_keys_set.set(k, true)
    match pg_groups.get(k) {
      Some(arr) => arr.push(ev)
      None => pg_groups.set(k, [ev])
    }
  }

  let all_keys : Array[String] = []
  all_keys_set.each(fn(k, _v) { all_keys.push(k) })
  all_keys.sort()

  for k in all_keys {
    let sa = sql_groups.get(k).unwrap_or([])
    let pa = pg_groups.get(k).unwrap_or([])
    if sa.length() != pa.length() {
      fail(
        ctx +
        " [event-group-size] group '" +
        k +
        "' diverges: SQLite=" +
        sa.length().to_string() +
        " vs PG=" +
        pa.length().to_string(),
      )
    }
  }

  // Pass 1a: register newly created physical entity IDs (non-view entities first, then merged inputs)
  for k in all_keys {
    let sa = sql_groups.get(k).unwrap_or([])
    if sa.length() == 0 {
      continue
    }
    let first = sa[0]
    if first.kind != @core.MutationEventKind::Create {
      continue
    }
    let rname = first.record_name
    if bijection.table_map.is_entity_or_entity_view(rname) &&
      bijection.table_map.get_view(rname) is None {
      let pa = pg_groups.get(k).unwrap_or([])
      for i = 0; i < sa.length(); i = i + 1 {
        if !bijection.has_entity_sql(rname, sa[i].record_id) {
          bijection.register_entity(
            rname,
            sa[i].record_id,
            pa[i].record_id,
            ctx,
          )
        }
      }
    }
  }
  // Pass 1b: register any entity create events emitted only under a merged input/view name
  for k in all_keys {
    let sa = sql_groups.get(k).unwrap_or([])
    if sa.length() == 0 {
      continue
    }
    let first = sa[0]
    if first.kind != @core.MutationEventKind::Create {
      continue
    }
    let rname = first.record_name
    if bijection.table_map.is_entity_or_entity_view(rname) {
      let pa = pg_groups.get(k).unwrap_or([])
      for i = 0; i < sa.length(); i = i + 1 {
        if !bijection.has_entity_sql(rname, sa[i].record_id) {
          bijection.register_entity(
            rname,
            sa[i].record_id,
            pa[i].record_id,
            ctx,
          )
        }
      }
    }
  }
  // Pass 1c: register newly created JoinTable relation IDs
  for k in all_keys {
    let sa = sql_groups.get(k).unwrap_or([])
    if sa.length() == 0 {
      continue
    }
    let first = sa[0]
    if first.kind != @core.MutationEventKind::Create {
      continue
    }
    let rname = first.record_name
    if bijection.table_map.is_relation_or_relation_view(rname) {
      let phys = bijection.phys_rel(rname)
      match bijection.table_map.get_relation(phys) {
        Some(rm) =>
          match rm.layout {
            @storage.RelationLayout::JoinTable(..) => {
              let pa = pg_groups.get(k).unwrap_or([])
              for i = 0; i < sa.length(); i = i + 1 {
                if !bijection.has_join_rel_sql(phys, sa[i].record_id) {
                  bijection.register_join_rel(
                    phys,
                    sa[i].record_id,
                    pa[i].record_id,
                    ctx,
                  )
                }
              }
            }
            @storage.RelationLayout::InlineForeignKey(..) => ()
          }
        None => ()
      }
    }
  }

  // Pass 2: compare full normalized event multisets for EVERY group
  for k in all_keys {
    let sa = sql_groups.get(k).unwrap_or([])
    let pa = pg_groups.get(k).unwrap_or([])
    let sql_sigs : Array[String] = []
    for ev in sa {
      sql_sigs.push(df_event_signature_sqlite(ev))
    }
    let pg_sigs : Array[String] = []
    for ev in pa {
      pg_sigs.push(df_event_signature_pg_normalized(bijection, ev, ctx))
    }
    sql_sigs.sort()
    pg_sigs.sort()
    if sql_sigs != pg_sigs {
      fail(
        ctx +
        " [event-multiset-diverge] group '" +
        k +
        "' diverges:\n  SQLite=" +
        fuzz_join_strings(sql_sigs) +
        "\n  PG(norm)=" +
        fuzz_join_strings(pg_sigs),
      )
    }
  }
}

///|
fn assert_df_snapshots_identical_same_db(
  before : DfSnapshot,
  after : DfSnapshot,
  ctx : String,
) -> Unit raise {
  let names : Array[String] = []
  before.rows.each(fn(k, _v) { names.push(k) })
  names.sort()
  for name in names {
    let bm = before.rows.get(name).unwrap()
    let am = after.rows.get(name).unwrap()
    let bids : Array[String] = []
    bm.each(fn(id, _f) { bids.push(id) })
    bids.sort()
    let aids : Array[String] = []
    am.each(fn(id, _f) { aids.push(id) })
    aids.sort()
    if bids != aids {
      fail(
        ctx +
        " [rollback-snapshot] " +
        name +
        " id set changed on rejected write: before=" +
        fuzz_join_strings(bids) +
        " after=" +
        fuzz_join_strings(aids),
      )
    }
    for id in bids {
      let bf = df_canonical_fields_str(bm.get(id).unwrap())
      let af = df_canonical_fields_str(am.get(id).unwrap())
      if bf != af {
        fail(
          ctx +
          " [rollback-snapshot] " +
          name +
          "#" +
          id +
          " fields changed on rejected write: before=" +
          bf +
          " after=" +
          af,
        )
      }
    }
  }
}

///|
fn reconcile_df_snapshots(
  sql_snap : DfSnapshot,
  pg_snap : DfSnapshot,
  bijection : DfIdBijection,
  cfg : DfSchemaConfig,
  ctx : String,
  fault : DfFault,
) -> Unit raise {
  let all_names : Array[String] = []
  for n in cfg.all_entity_names() {
    all_names.push(n)
  }
  for n in cfg.all_relation_names() {
    all_names.push(n)
  }
  let mut injected_snapshot_fault = false
  for name in all_names {
    let sql_map = sql_snap.rows.get(name).unwrap()
    let pg_raw = pg_snap.rows.get(name).unwrap()
    // Normalize PG rows into SQLite ID space
    let pg_norm : Map[String, Map[String, @driver.SqlValue]] = Map([])
    let pg_ids : Array[String] = []
    pg_raw.each(fn(id, _f) { pg_ids.push(id) })
    pg_ids.sort()
    for pid in pg_ids {
      let mapped_id = bijection.record_id_to_sqlite(name, pid, ctx)
      let norm_fields = bijection.normalize_pg_fields(
        name,
        pg_raw.get(pid).unwrap(),
        ctx,
      )
      if fault == DfFault::CorruptPgSnapshotField &&
        !injected_snapshot_fault &&
        name == "DfE0" {
        norm_fields.set("label", @driver.SqlValue::Text("__CORRUPTED__"))
        injected_snapshot_fault = true
      }
      pg_norm.set(mapped_id, norm_fields)
    }

    let s_ids : Array[String] = []
    sql_map.each(fn(id, _f) { s_ids.push(id) })
    s_ids.sort()
    let p_ids : Array[String] = []
    pg_norm.each(fn(id, _f) { p_ids.push(id) })
    p_ids.sort()
    if s_ids != p_ids {
      fail(
        ctx +
        " [snapshot-ids] " +
        name +
        " id sets diverge: SQLite=" +
        fuzz_join_strings(s_ids) +
        " vs PG(norm)=" +
        fuzz_join_strings(p_ids),
      )
    }
    for id in s_ids {
      let sf = df_canonical_fields_str(sql_map.get(id).unwrap())
      let pf = df_canonical_fields_str(pg_norm.get(id).unwrap())
      if sf != pf {
        fail(
          ctx +
          " [snapshot-fields] " +
          name +
          "#" +
          id +
          " diverges:\n  SQLite=" +
          sf +
          "\n  PG(norm)=" +
          pf,
        )
      }
    }
  }
}

///|
fn df_gen_label(rng : FuzzRng) -> @driver.SqlValue {
  let pool : Array[String] = [
    "Alpha", "alpha", "Beta", "beta", "a_b", "A_B", "a%b", "a\\b", "x0", "X0", "gamma_1",
    "Gamma_1",
  ]
  @driver.SqlValue::Text(rng.pick(pool))
}

///|
fn df_gen_tag(rng : FuzzRng) -> @driver.SqlValue {
  if rng.chance(1, 3) {
    return @driver.SqlValue::Null
  }
  let pool : Array[String] = [
    "", "Alpha", "alpha", "a_b", "A_B", "a%b", "a\\b", "pre_Alpha", "Alpha_end",
    "beta",
  ]
  @driver.SqlValue::Text(rng.pick(pool))
}

///|
fn df_gen_score(rng : FuzzRng) -> @driver.SqlValue {
  match rng.next_int(7) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Int(0L)
    2 => @driver.SqlValue::Int(2L)
    3 => @driver.SqlValue::Int(5L)
    4 => @driver.SqlValue::Int(7L)
    5 => @driver.SqlValue::Int(10L)
    _ => @driver.SqlValue::Int(-3L)
  }
}

///|
fn df_gen_entity_fields(
  rng : FuzzRng,
  entity : String,
  seq_ref : Ref[Int64],
) -> Map[String, @driver.SqlValue] {
  let s = seq_ref.val
  seq_ref.val = s + 1L
  let m : Map[String, @driver.SqlValue] = Map([])
  m.set("seq", @driver.SqlValue::Int(s))
  if rng.chance(3, 4) {
    m.set("label", df_gen_label(rng))
  }
  m.set("score", df_gen_score(rng))
  if entity == "DfE0" || entity == "DfE1" {
    m.set("tag", df_gen_tag(rng))
    m.set("alt_score", df_gen_score(rng))
    m.set("active", @driver.SqlValue::Bool(rng.chance(2, 3)))
    if rng.chance(1, 5) {
      m.set("balance", @driver.SqlValue::Null)
      m.set("reserved", @driver.SqlValue::Null)
    } else {
      let a = fuzz_dec(rng.pick(fuzz_dec_pool()))
      let b = fuzz_dec(rng.pick(fuzz_dec_pool()))
      if a.compare(b) >= 0 {
        m.set("balance", @driver.SqlValue::Decimal(a))
        m.set("reserved", @driver.SqlValue::Decimal(b))
      } else {
        m.set("balance", @driver.SqlValue::Decimal(b))
        m.set("reserved", @driver.SqlValue::Decimal(a))
      }
    }
  } else if entity == "DfE2" {
    m.set("tag", df_gen_tag(rng))
    m.set("active", @driver.SqlValue::Bool(rng.chance(2, 3)))
  } else if entity == "DfInputA" {
    if rng.chance(2, 3) {
      m.set("tagA", df_gen_tag(rng))
    }
  } else if entity == "DfInputB" {
    if rng.chance(2, 3) {
      m.set("tagB", df_gen_tag(rng))
    }
  }
  m
}

///|
fn df_gen_rel_props(
  rng : FuzzRng,
  spec : DfRelSpec,
) -> Map[String, @driver.SqlValue] {
  let m : Map[String, @driver.SqlValue] = Map([])
  if !spec.has_props {
    return m
  }
  if spec.name == "DfR0" {
    m.set("weight", df_gen_score(rng))
    if rng.chance(1, 2) {
      m.set("note", df_gen_tag(rng))
    }
  } else if spec.name == "DfR1" {
    m.set("weight", df_gen_score(rng))
  } else if spec.name == "DfR2" {
    m.set("rank", df_gen_score(rng))
  } else if spec.name == "DfMrA" {
    m.set("weight", df_gen_score(rng))
    if rng.chance(1, 2) {
      m.set("kindA", df_gen_tag(rng))
    }
  } else if spec.name == "DfMrB" {
    m.set("weight", df_gen_score(rng))
    if rng.chance(1, 2) {
      m.set("kindB", df_gen_tag(rng))
    }
  }
  m
}

///|
fn df_sorted_ids(snap : DfSnapshot, name : String) -> Array[String] {
  let out : Array[String] = []
  match snap.rows.get(name) {
    Some(m) => m.each(fn(id, _f) { out.push(id) })
    None => ()
  }
  out.sort()
  out
}

///|
fn df_decide_intent(
  rng : FuzzRng,
  cfg : DfSchemaConfig,
  snap : DfSnapshot,
  seq_ref : Ref[Int64],
  step : Int32,
) -> DfOpIntent {
  let e0_ids = df_sorted_ids(snap, "DfE0")
  let e1_ids = df_sorted_ids(snap, "DfE1")
  let e2_ids = df_sorted_ids(snap, "DfE2")
  let ma_ids = df_sorted_ids(snap, "DfInputA")
  let mu_ids = df_sorted_ids(snap, "DfUnion")

  // Bootstrap initial rows in early steps so relation & query pools are rich
  if step < 6 {
    let target = match step % 5 {
      0 => "DfE0"
      1 => "DfE1"
      2 => "DfE2"
      3 => "DfInputA"
      _ => "DfInputB"
    }
    return DfOpIntent::CreateEntity(
      target,
      df_gen_entity_fields(rng, target, seq_ref),
    )
  }

  let roll = rng.next_int(100)
  if roll < 16 {
    // Plain / merged input entity Create
    let target = rng.pick(["DfE0", "DfE1", "DfE2", "DfInputA", "DfInputB"])
    DfOpIntent::CreateEntity(target, df_gen_entity_fields(rng, target, seq_ref))
  } else if roll < 34 {
    // CreateWithRelations (nested creates & links, including 2-hop DfE0 -> DfE1 -> DfE2!)
    let mode = rng.next_int(4)
    if mode == 0 {
      // DfE0 with r0_src (link or 2-hop nested DfE1 -> DfE2) and optionally sym_peers / mra_src
      let fields = df_gen_entity_fields(rng, "DfE0", seq_ref)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      let nested : Array[@storage.NestedWriteNode] = []
      let r0p = df_gen_rel_props(rng, cfg.r0_spec)
      if e1_ids.length() > 0 && rng.chance(1, 2) {
        if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
          let tid1 = rng.pick(e1_ids)
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::LinkManyIds([(tid1, r0p)]),
          )
        } else {
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::LinkId(
              id=rng.pick(e1_ids),
              properties=r0p,
            ),
          )
        }
      } else {
        // Create nested DfE1 (and 50% also nested DfE2 via r1_src!)
        let e1_fields = df_gen_entity_fields(rng, "DfE1", seq_ref)
        let e1_rels : Map[String, @storage.RelationWriteOp] = Map([])
        if rng.chance(1, 2) {
          let e2_fields = df_gen_entity_fields(rng, "DfE2", seq_ref)
          let e2_idx = nested.length()
          nested.push(@storage.NestedWriteNode::new(fields=e2_fields))
          let r1p = df_gen_rel_props(rng, cfg.r1_spec)
          if cfg.r1_spec.cardinality == @core.Cardinality::OneToMany ||
            cfg.r1_spec.cardinality == @core.Cardinality::ManyToMany {
            e1_rels.set(
              "r1_src",
              @storage.RelationWriteOp::CreateNestedMany([(e2_idx, r1p)]),
            )
          } else {
            e1_rels.set(
              "r1_src",
              @storage.RelationWriteOp::CreateNested(
                node_index=e2_idx,
                properties=r1p,
              ),
            )
          }
        }
        let e1_idx = nested.length()
        nested.push(
          @storage.NestedWriteNode::new(fields=e1_fields, relations=e1_rels),
        )
        if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::CreateNestedMany([(e1_idx, r0p)]),
          )
        } else {
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::CreateNested(
              node_index=e1_idx,
              properties=r0p,
            ),
          )
        }
      }
      if cfg.r2_spec.is_symmetric && e0_ids.length() > 0 && rng.chance(1, 2) {
        let p0 = rng.pick(e0_ids)
        let r2p = df_gen_rel_props(rng, cfg.r2_spec)
        rels.set(
          "sym_peers",
          @storage.RelationWriteOp::LinkManyIds([(p0, r2p)]),
        )
      }
      DfOpIntent::CreateWithRelations(
        "DfE0",
        @storage.WriteWithRelations::new(
          fields~,
          relations=rels,
          nested_nodes=nested,
        ),
      )
    } else if mode == 1 {
      // DfE1 with r1_src -> DfE2
      let fields = df_gen_entity_fields(rng, "DfE1", seq_ref)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      let nested : Array[@storage.NestedWriteNode] = []
      let r1p = df_gen_rel_props(rng, cfg.r1_spec)
      if e2_ids.length() > 0 && rng.chance(1, 2) {
        if cfg.r1_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r1_spec.cardinality == @core.Cardinality::ManyToMany {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::LinkManyIds([(rng.pick(e2_ids), r1p)]),
          )
        } else {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::LinkId(
              id=rng.pick(e2_ids),
              properties=r1p,
            ),
          )
        }
      } else {
        let e2_idx = nested.length()
        nested.push(
          @storage.NestedWriteNode::new(
            fields=df_gen_entity_fields(rng, "DfE2", seq_ref),
          ),
        )
        if cfg.r1_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r1_spec.cardinality == @core.Cardinality::ManyToMany {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::CreateNestedMany([(e2_idx, r1p)]),
          )
        } else {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::CreateNested(
              node_index=e2_idx,
              properties=r1p,
            ),
          )
        }
      }
      DfOpIntent::CreateWithRelations(
        "DfE1",
        @storage.WriteWithRelations::new(
          fields~,
          relations=rels,
          nested_nodes=nested,
        ),
      )
    } else if mode == 2 && mu_ids.length() > 0 {
      // DfE2 with union_ref -> DfUnion
      let fields = df_gen_entity_fields(rng, "DfE2", seq_ref)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      let uid = rng.pick(mu_ids)
      if cfg.r3_spec.cardinality == @core.Cardinality::ManyToMany {
        rels.set(
          "union_ref",
          @storage.RelationWriteOp::LinkManyIds([(uid, Map([]))]),
        )
      } else {
        rels.set("union_ref", @storage.RelationWriteOp::link(uid))
      }
      DfOpIntent::CreateWithRelations(
        "DfE2",
        @storage.WriteWithRelations::new(fields~, relations=rels),
      )
    } else {
      // DfE0 with merged relation mra_src / mrb_src
      let fields = df_gen_entity_fields(rng, "DfE0", seq_ref)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      if e1_ids.length() > 0 {
        let use_a = rng.chance(1, 2)
        let prop = if use_a { "mra_src" } else { "mrb_src" }
        let spec = if use_a { cfg.mr_a_spec } else { cfg.mr_b_spec }
        rels.set(
          prop,
          @storage.RelationWriteOp::LinkManyIds([
            (rng.pick(e1_ids), df_gen_rel_props(rng, spec)),
          ]),
        )
      }
      DfOpIntent::CreateWithRelations(
        "DfE0",
        @storage.WriteWithRelations::new(fields~, relations=rels),
      )
    }
  } else if roll < 50 {
    // UpdateEntity (plain, merged input, merged union, filtered entity)
    let pick = rng.next_int(6)
    let (ename, pool) = if pick == 0 {
      ("DfE0", e0_ids)
    } else if pick == 1 {
      ("DfE1", e1_ids)
    } else if pick == 2 {
      ("DfE2", e2_ids)
    } else if pick == 3 {
      ("DfInputA", ma_ids)
    } else if pick == 4 {
      ("DfUnion", mu_ids)
    } else {
      ("DfHighE0", e0_ids)
    }
    if pool.length() > 0 {
      let id = rng.pick(pool)
      let patch : Map[String, @driver.SqlValue] = Map([])
      if rng.chance(2, 3) {
        patch.set("score", df_gen_score(rng))
      }
      if rng.chance(1, 2) {
        patch.set("label", df_gen_label(rng))
      }
      if (ename == "DfE0" || ename == "DfE1" || ename == "DfHighE0") &&
        rng.chance(1, 2) {
        patch.set("tag", df_gen_tag(rng))
        patch.set("alt_score", df_gen_score(rng))
        patch.set("active", @driver.SqlValue::Bool(rng.chance(1, 2)))
      } else if ename == "DfInputA" && rng.chance(1, 2) {
        patch.set("tagA", df_gen_tag(rng))
      }
      if patch.length() == 0 {
        patch.set("score", df_gen_score(rng))
      }
      DfOpIntent::UpdateEntity(ename, id, patch)
    } else {
      DfOpIntent::CreateEntity(
        "DfE0",
        df_gen_entity_fields(rng, "DfE0", seq_ref),
      )
    }
  } else if roll < 64 {
    // UpdateWithRelations (rebind / unlink / nested create on update)
    let mode = rng.next_int(3)
    if mode == 0 && e0_ids.length() > 0 {
      let id = rng.pick(e0_ids)
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set("score", df_gen_score(rng))
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      let nested : Array[@storage.NestedWriteNode] = []
      if rng.chance(1, 3) || e1_ids.length() == 0 {
        rels.set("r0_src", @storage.RelationWriteOp::Unlink)
      } else {
        let r0p = df_gen_rel_props(rng, cfg.r0_spec)
        if cfg.r0_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r0_spec.cardinality == @core.Cardinality::ManyToMany {
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::LinkManyIds([(rng.pick(e1_ids), r0p)]),
          )
        } else {
          rels.set(
            "r0_src",
            @storage.RelationWriteOp::LinkId(
              id=rng.pick(e1_ids),
              properties=r0p,
            ),
          )
        }
      }
      DfOpIntent::UpdateWithRelations(
        "DfE0",
        id,
        @storage.WriteWithRelations::new(
          fields=patch,
          relations=rels,
          nested_nodes=nested,
        ),
      )
    } else if mode == 1 && e2_ids.length() > 0 {
      // Rebind or unlink DfE2.union_ref (tests merged FK unlink preserves host!)
      let id = rng.pick(e2_ids)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      if rng.chance(1, 2) || mu_ids.length() == 0 {
        rels.set("union_ref", @storage.RelationWriteOp::Unlink)
      } else if cfg.r3_spec.cardinality == @core.Cardinality::ManyToMany {
        rels.set(
          "union_ref",
          @storage.RelationWriteOp::LinkManyIds([(rng.pick(mu_ids), Map([]))]),
        )
      } else {
        rels.set("union_ref", @storage.RelationWriteOp::link(rng.pick(mu_ids)))
      }
      DfOpIntent::UpdateWithRelations(
        "DfE2",
        id,
        @storage.WriteWithRelations::new(relations=rels),
      )
    } else if e1_ids.length() > 0 {
      let id = rng.pick(e1_ids)
      let rels : Map[String, @storage.RelationWriteOp] = Map([])
      if rng.chance(1, 2) || e2_ids.length() == 0 {
        rels.set("r1_src", @storage.RelationWriteOp::Unlink)
      } else {
        let r1p = df_gen_rel_props(rng, cfg.r1_spec)
        if cfg.r1_spec.cardinality == @core.Cardinality::OneToMany ||
          cfg.r1_spec.cardinality == @core.Cardinality::ManyToMany {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::LinkManyIds([(rng.pick(e2_ids), r1p)]),
          )
        } else {
          rels.set(
            "r1_src",
            @storage.RelationWriteOp::LinkId(
              id=rng.pick(e2_ids),
              properties=r1p,
            ),
          )
        }
      }
      DfOpIntent::UpdateWithRelations(
        "DfE1",
        id,
        @storage.WriteWithRelations::new(relations=rels),
      )
    } else {
      DfOpIntent::CreateEntity(
        "DfE0",
        df_gen_entity_fields(rng, "DfE0", seq_ref),
      )
    }
  } else if roll < 76 {
    // CreateRelation (including DfE2Tree hierarchy edges + deliberate reverse edges on symmetric DfR2!)
    let which = rng.next_int(8)
    if which == 6 && e2_ids.length() >= 2 {
      // Wire DfE2Tree self-referential hierarchy edge (including occasional cycles!)
      let child = rng.pick(e2_ids)
      let parent = rng.pick(e2_ids)
      DfOpIntent::CreateRelation("DfE2Tree", child, parent, Map([]))
    } else if which == 7 && e0_ids.length() > 0 {
      // Atomic Decimal(18, 6) delta on DfE0.balance (may either succeed or trip CheckConstraint!)
      let id = rng.pick(e0_ids)
      let delta = @driver.SqlValue::Decimal(
        fuzz_dec(rng.pick(fuzz_dec_delta_pool())),
      )
      DfOpIntent::AtomicDeltaDecimal("DfE0", id, Map([("balance", delta)]))
    } else if which == 0 && e0_ids.length() > 0 && e1_ids.length() > 0 {
      DfOpIntent::CreateRelation(
        "DfR0",
        rng.pick(e0_ids),
        rng.pick(e1_ids),
        df_gen_rel_props(rng, cfg.r0_spec),
      )
    } else if which == 1 && e1_ids.length() > 0 && e2_ids.length() > 0 {
      DfOpIntent::CreateRelation(
        "DfR1",
        rng.pick(e1_ids),
        rng.pick(e2_ids),
        df_gen_rel_props(rng, cfg.r1_spec),
      )
    } else if which == 2 {
      let r2_pool = if cfg.r2_spec.source == "DfE0" { e0_ids } else { e2_ids }
      if r2_pool.length() > 0 {
        // On symmetric DfR2, 35% of the time deliberately try reverse (b, a) of an existing edge
        if cfg.r2_spec.is_symmetric && rng.chance(35, 100) {
          let existing = df_sorted_ids(snap, "DfR2")
          if existing.length() > 0 {
            let lid = rng.pick(existing)
            let f = snap.rows.get("DfR2").unwrap().get(lid).unwrap()
            let s = f.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
            let t = f.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
            return DfOpIntent::CreateRelation(
              "DfR2",
              t,
              s,
              df_gen_rel_props(rng, cfg.r2_spec),
            )
          }
        }
        DfOpIntent::CreateRelation(
          "DfR2",
          rng.pick(r2_pool),
          rng.pick(r2_pool),
          df_gen_rel_props(rng, cfg.r2_spec),
        )
      } else {
        DfOpIntent::CreateEntity(
          "DfE0",
          df_gen_entity_fields(rng, "DfE0", seq_ref),
        )
      }
    } else if which == 3 && e2_ids.length() > 0 && mu_ids.length() > 0 {
      DfOpIntent::CreateRelation(
        "DfR3",
        rng.pick(e2_ids),
        rng.pick(mu_ids),
        Map([]),
      )
    } else if e0_ids.length() > 0 && e1_ids.length() > 0 {
      let use_a = which == 4
      let spec = if use_a { cfg.mr_a_spec } else { cfg.mr_b_spec }
      DfOpIntent::CreateRelation(
        spec.name,
        rng.pick(e0_ids),
        rng.pick(e1_ids),
        df_gen_rel_props(rng, spec),
      )
    } else {
      DfOpIntent::CreateEntity(
        "DfE0",
        df_gen_entity_fields(rng, "DfE0", seq_ref),
      )
    }
  } else if roll < 83 {
    // UpdateRelation (by id or by match) on JoinTable relations with properties
    let candidates : Array[(String, String)] = []
    if cfg.r0_spec.has_props {
      candidates.push(("DfR0", "weight"))
    }
    if cfg.r1_spec.has_props {
      candidates.push(("DfR1", "weight"))
    }
    if cfg.r2_spec.has_props {
      candidates.push(("DfR2", "rank"))
    }
    candidates.push(("DfMrUnion", "weight"))
    candidates.push(("DfMrA", "weight"))
    let (rname, prop) = rng.pick(candidates)
    let lids = df_sorted_ids(snap, rname)
    if lids.length() > 0 {
      let lid = rng.pick(lids)
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set(prop, df_gen_score(rng))
      if rng.chance(1, 2) {
        DfOpIntent::UpdateRelationById(rname, lid, patch)
      } else {
        DfOpIntent::UpdateRelationByMatch(rname, lid, patch)
      }
    } else {
      DfOpIntent::CreateEntity(
        "DfE1",
        df_gen_entity_fields(rng, "DfE1", seq_ref),
      )
    }
  } else if roll < 90 {
    // DeleteRelation (including reverse (b, a) on symmetric DfR2!)
    let rel_spec = rng.pick([
      cfg.r0_spec,
      cfg.r1_spec,
      cfg.r2_spec,
      cfg.r3_spec,
      cfg.mr_a_spec,
      cfg.mr_b_spec,
    ])
    let lids = df_sorted_ids(snap, rel_spec.name)
    if lids.length() > 0 {
      let lid = rng.pick(lids)
      let f = snap.rows.get(rel_spec.name).unwrap().get(lid).unwrap()
      let sid = f.get("source_id").bind(fn(v) { v.as_text() }).unwrap()
      let tid = f.get("target_id").bind(fn(v) { v.as_text() }).unwrap()
      let (ds, dt) = if rel_spec.is_symmetric && rng.chance(1, 2) {
        (tid, sid)
      } else {
        (sid, tid)
      }
      DfOpIntent::DeleteRelation(rel_spec.name, ds, dt)
    } else {
      DfOpIntent::CreateEntity(
        "DfE2",
        df_gen_entity_fields(rng, "DfE2", seq_ref),
      )
    }
  } else if roll < 95 {
    // DeleteEntity (triggers multi-hop reliance cascades & merged physical+view deletes!)
    let pick = rng.next_int(6)
    let (ename, pool) = if pick == 0 {
      ("DfE0", e0_ids)
    } else if pick == 1 {
      ("DfE1", e1_ids)
    } else if pick == 2 {
      ("DfE2", e2_ids)
    } else if pick == 3 {
      ("DfInputA", ma_ids)
    } else if pick == 4 {
      ("DfUnion", mu_ids)
    } else {
      ("DfHighE0", e0_ids)
    }
    if pool.length() > 0 {
      DfOpIntent::DeleteEntity(ename, rng.pick(pool))
    } else {
      DfOpIntent::CreateEntity(
        "DfE0",
        df_gen_entity_fields(rng, "DfE0", seq_ref),
      )
    }
  } else {
    // Negative fail-fast guard probe (must reject with identical error classification & 0 events)
    let kind = rng.next_int(12)
    let maybe_a = if ma_ids.length() > 0 {
      Some(rng.pick(ma_ids))
    } else {
      None
    }
    let maybe_e0 = if e0_ids.length() > 0 {
      Some(rng.pick(e0_ids))
    } else {
      None
    }
    let maybe_e1 = if e1_ids.length() > 0 {
      Some(rng.pick(e1_ids))
    } else {
      None
    }
    DfOpIntent::GuardFailFast(kind, maybe_a, maybe_e0, maybe_e1)
  }
}

///|
fn df_gen_scalar_match(
  rng : FuzzRng,
  has_tag : Bool,
  has_alt : Bool,
) -> @storage.MatchExp {
  let roll = rng.next_int(20)
  let int_vals : Array[@driver.SqlValue] = [
    @driver.SqlValue::Null,
    @driver.SqlValue::Int(-3L),
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Int(5L),
    @driver.SqlValue::Int(7L),
    @driver.SqlValue::Int(10L),
  ]
  let non_null_ints : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(-3L),
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Int(5L),
    @driver.SqlValue::Int(7L),
    @driver.SqlValue::Int(10L),
  ]
  match roll {
    0 => @storage.MatchExp::Eq("score", rng.pick(int_vals))
    1 => @storage.MatchExp::Ne("score", rng.pick(int_vals))
    2 => @storage.MatchExp::Gt("score", rng.pick(non_null_ints))
    3 => @storage.MatchExp::Gte("score", rng.pick(non_null_ints))
    4 => @storage.MatchExp::Lt("score", rng.pick(non_null_ints))
    5 => @storage.MatchExp::Lte("score", rng.pick(non_null_ints))
    6 =>
      @storage.MatchExp::IsNull(
        if has_tag && rng.chance(1, 2) {
          "tag"
        } else {
          "score"
        },
      )
    7 =>
      @storage.MatchExp::IsNotNull(
        if has_tag && rng.chance(1, 2) {
          "tag"
        } else {
          "score"
        },
      )
    8 => {
      // In: empty, with Null, or without Null
      let sub = rng.next_int(3)
      if sub == 0 {
        @storage.MatchExp::In("score", [])
      } else if sub == 1 {
        @storage.MatchExp::In("score", [
          @driver.SqlValue::Null,
          rng.pick(non_null_ints),
        ])
      } else {
        @storage.MatchExp::In("score", [
          rng.pick(non_null_ints),
          rng.pick(non_null_ints),
        ])
      }
    }
    9 => {
      // NotIn: empty, with Null (classic 3VL trap!), or without Null
      let sub = rng.next_int(3)
      if sub == 0 {
        @storage.MatchExp::NotIn("score", [])
      } else if sub == 1 {
        @storage.MatchExp::NotIn("score", [
          @driver.SqlValue::Null,
          rng.pick(non_null_ints),
        ])
      } else {
        @storage.MatchExp::NotIn("score", [
          rng.pick(non_null_ints),
          rng.pick(non_null_ints),
        ])
      }
    }
    10 =>
      // Between on score or text label (exercises PG COLLATE "C" on text BETWEEN)
      if rng.chance(2, 3) {
        let a = rng.pick(non_null_ints)
        let b = rng.pick(non_null_ints)
        @storage.MatchExp::Between("score", a, b)
      } else {
        @storage.MatchExp::Between(
          "label",
          @driver.SqlValue::Text("A"),
          @driver.SqlValue::Text("b"),
        )
      }
    11 => {
      // Like / NotLike (case-sensitive + wildcard + escape!)
      let col = if has_tag && rng.chance(1, 2) { "tag" } else { "label" }
      let pat = rng.pick([
        "Alpha%", "alpha%", "%\\%%", "%\\_%", "%\\\\%", "_lpha", "Beta",
      ])
      if rng.chance(1, 2) {
        @storage.MatchExp::Like(col, pat)
      } else {
        @storage.MatchExp::NotLike(col, pat)
      }
    }
    12 => {
      let col = if has_tag && rng.chance(1, 2) { "tag" } else { "label" }
      let needle = rng.pick(["Alpha", "alpha", "_", "%", "\\", "a_b"])
      @storage.MatchExp::Contains(col, needle)
    }
    13 => {
      let col = if has_tag && rng.chance(1, 2) { "tag" } else { "label" }
      let needle = rng.pick(["Alpha", "alpha", "a_", "A_", "a%", "pre_"])
      @storage.MatchExp::StartsWith(col, needle)
    }
    14 => {
      let col = if has_tag && rng.chance(1, 2) { "tag" } else { "label" }
      let needle = rng.pick(["Alpha", "alpha", "_b", "_B", "_end", "0"])
      @storage.MatchExp::EndsWith(col, needle)
    }
    15 =>
      if has_alt {
        let op = match rng.next_int(6) {
          0 => @storage.FieldRefOp::Eq
          1 => @storage.FieldRefOp::Ne
          2 => @storage.FieldRefOp::Gt
          3 => @storage.FieldRefOp::Gte
          4 => @storage.FieldRefOp::Lt
          _ => @storage.FieldRefOp::Lte
        }
        if has_tag && rng.chance(1, 3) {
          @storage.MatchExp::FieldRef("label", op, "tag")
        } else {
          @storage.MatchExp::FieldRef("score", op, "alt_score")
        }
      } else {
        @storage.MatchExp::Eq("label", df_gen_label(rng))
      }
    16 => {
      // String range comparison on label/tag (catches cross-dialect text collation drift!)
      let col = if has_tag && rng.chance(1, 2) { "tag" } else { "label" }
      let rhs = df_gen_label(rng)
      match rng.next_int(4) {
        0 => @storage.MatchExp::Gt(col, rhs)
        1 => @storage.MatchExp::Gte(col, rhs)
        2 => @storage.MatchExp::Lt(col, rhs)
        _ => @storage.MatchExp::Lte(col, rhs)
      }
    }
    17 =>
      if has_alt {
        // Decimal(18, 6) comparison / Between / FieldRef parity across SQLite & PG
        match rng.next_int(4) {
          0 => {
            let rhs = fuzz_pick_decimal(rng, false)
            match rng.next_int(4) {
              0 => @storage.MatchExp::Gt("balance", rhs)
              1 => @storage.MatchExp::Gte("balance", rhs)
              2 => @storage.MatchExp::Lt("balance", rhs)
              _ => @storage.MatchExp::Lte("balance", rhs)
            }
          }
          1 => {
            let lo = fuzz_pick_decimal(rng, false)
            let hi = fuzz_pick_decimal(rng, false)
            @storage.MatchExp::Between("balance", lo, hi)
          }
          2 => {
            let op = match rng.next_int(6) {
              0 => @storage.FieldRefOp::Eq
              1 => @storage.FieldRefOp::Ne
              2 => @storage.FieldRefOp::Gt
              3 => @storage.FieldRefOp::Gte
              4 => @storage.FieldRefOp::Lt
              _ => @storage.FieldRefOp::Lte
            }
            @storage.MatchExp::FieldRef("balance", op, "reserved")
          }
          _ => @storage.MatchExp::Eq("balance", fuzz_pick_decimal(rng, true))
        }
      } else {
        @storage.MatchExp::Eq("label", df_gen_label(rng))
      }
    _ =>
      if has_tag {
        @storage.MatchExp::Eq(
          "active",
          @driver.SqlValue::Bool(rng.chance(1, 2)),
        )
      } else {
        @storage.MatchExp::Eq("label", df_gen_label(rng))
      }
  }
}

///|
fn df_gen_e0_match(
  rng : FuzzRng,
  cfg : DfSchemaConfig,
  depth : Int32,
) -> @storage.MatchExp {
  if depth <= 0 {
    return df_gen_scalar_match(rng, true, true)
  }
  let roll = rng.next_int(12)
  if roll < 4 {
    df_gen_scalar_match(rng, true, true)
  } else if roll == 4 {
    @storage.MatchExp::Not(df_gen_e0_match(rng, cfg, depth - 1))
  } else if roll == 5 {
    @storage.MatchExp::And(
      df_gen_e0_match(rng, cfg, depth - 1),
      df_gen_e0_match(rng, cfg, depth - 1),
    )
  } else if roll == 6 {
    @storage.MatchExp::Or(
      df_gen_e0_match(rng, cfg, depth - 1),
      df_gen_e0_match(rng, cfg, depth - 1),
    )
  } else if roll == 7 {
    // Dotted path 1-hop or 2-hop (r0_src.score / r0_src.r1_src.score / r0_src.tag)
    let path = rng.pick([
      "r0_src.score", "r0_src.tag", "r0_src.r1_src.score", "r0_src.r1_src.label",
    ])
    match rng.next_int(4) {
      0 => @storage.MatchExp::Gte(path, @driver.SqlValue::Int(5L))
      1 => @storage.MatchExp::IsNull(path)
      2 => @storage.MatchExp::IsNotNull(path)
      _ =>
        @storage.MatchExp::Not(
          @storage.MatchExp::Eq(path, @driver.SqlValue::Int(2L)),
        )
    }
  } else if roll == 8 {
    // 2-hop nested RelationMatch: r0_src -> r1_src
    let inner_e2 = df_gen_scalar_match(rng, true, false)
    let inner_e1 = if rng.chance(1, 2) {
      @storage.MatchExp::RelationMatch("r1_src", inner_e2)
    } else {
      @storage.MatchExp::And(
        df_gen_scalar_match(rng, true, true),
        @storage.MatchExp::Not(
          @storage.MatchExp::RelationMatch("r1_src", inner_e2),
        ),
      )
    }
    let rm = @storage.MatchExp::RelationMatch("r0_src", inner_e1)
    if rng.chance(1, 3) {
      @storage.MatchExp::Not(rm)
    } else {
      rm
    }
  } else if roll == 9 {
    // RelationLinkMatch (filter on relation properties + target properties)
    if cfg.r0_spec.has_props && rng.chance(1, 2) {
      let lmatch = if rng.chance(1, 2) {
        @storage.MatchExp::Gte("weight", @driver.SqlValue::Int(5L))
      } else {
        @storage.MatchExp::IsNull("weight")
      }
      @storage.MatchExp::RelationLinkMatch(
        "r0_src",
        lmatch,
        df_gen_scalar_match(rng, true, true),
      )
    } else {
      let lmatch = @storage.MatchExp::Gte("weight", @driver.SqlValue::Int(2L))
      let rprop = if rng.chance(1, 2) { "mru_src" } else { "mra_src" }
      @storage.MatchExp::RelationLinkMatch(
        rprop,
        lmatch,
        df_gen_scalar_match(rng, true, true),
      )
    }
  } else if roll == 10 && cfg.r2_spec.is_symmetric {
    // Symmetric RelationMatch / RelationLinkMatch on sym_peers
    let inner = df_gen_scalar_match(rng, true, true)
    let expr = if cfg.r2_spec.has_props && rng.chance(1, 2) {
      @storage.MatchExp::RelationLinkMatch(
        "sym_peers",
        @storage.MatchExp::Gte("rank", @driver.SqlValue::Int(2L)),
        inner,
      )
    } else {
      @storage.MatchExp::RelationMatch("sym_peers", inner)
    }
    if rng.chance(1, 3) {
      @storage.MatchExp::Not(expr)
    } else {
      expr
    }
  } else {
    // Filtered relation existential match (fr_r0_src or hmru_src)
    let rprop = if rng.chance(1, 2) { "fr_r0_src" } else { "hmru_src" }
    let rm = @storage.MatchExp::RelationMatch(
      rprop,
      df_gen_scalar_match(rng, true, true),
    )
    if rng.chance(1, 3) {
      @storage.MatchExp::Not(rm)
    } else {
      rm
    }
  }
}

///|
fn df_gen_order_by(rng : FuzzRng, col : String) -> @storage.OrderBy {
  let nulls : @storage.NullsOrder? = match rng.next_int(3) {
    0 => None
    1 => Some(@storage.NullsOrder::NullsFirst)
    _ => Some(@storage.NullsOrder::NullsLast)
  }
  if rng.chance(1, 2) {
    @storage.OrderBy::asc(col, nulls~)
  } else {
    @storage.OrderBy::desc(col, nulls~)
  }
}

///|
fn df_normalize_hydrated_node(
  bijection : DfIdBijection,
  entity_name : String,
  nodes : Array[@storage.HydratedNode],
  idx : Int32,
  ctx : String,
) -> String raise {
  let node = nodes[idx]
  let norm_fields = bijection.normalize_pg_fields(entity_name, node.fields, ctx)
  let link_parts : Array[String] = []
  let lkeys : Array[String] = []
  node.links.each(fn(k, _v) { lkeys.push(k) })
  lkeys.sort()
  for lk in lkeys {
    let ep = bijection.table_map.get_relation_endpoint(entity_name, lk).unwrap()
    let lval = node.links.get(lk).unwrap()
    let s = match lval {
      @storage.HydratedNodeLinks::One(None) => "One(None)"
      @storage.HydratedNodeLinks::One(Some(ci)) =>
        "One(" +
        df_normalize_hydrated_node(bijection, ep.target_entity, nodes, ci, ctx) +
        ")"
      @storage.HydratedNodeLinks::Many(cis) => {
        let items : Array[String] = []
        for ci in cis {
          items.push(
            df_normalize_hydrated_node(
              bijection,
              ep.target_entity,
              nodes,
              ci,
              ctx,
            ),
          )
        }
        "Many([" + items.join(",") + "])"
      }
    }
    link_parts.push(lk + ":" + s)
  }
  "Node(" +
  df_canonical_fields_str(norm_fields) +
  "|links={" +
  link_parts.join(",") +
  "})"
}

///|
fn df_sqlite_hydrated_node(
  nodes : Array[@storage.HydratedNode],
  idx : Int32,
) -> String {
  let node = nodes[idx]
  let link_parts : Array[String] = []
  let lkeys : Array[String] = []
  node.links.each(fn(k, _v) { lkeys.push(k) })
  lkeys.sort()
  for lk in lkeys {
    let lval = node.links.get(lk).unwrap()
    let s = match lval {
      @storage.HydratedNodeLinks::One(None) => "One(None)"
      @storage.HydratedNodeLinks::One(Some(ci)) =>
        "One(" + df_sqlite_hydrated_node(nodes, ci) + ")"
      @storage.HydratedNodeLinks::Many(cis) => {
        let items : Array[String] = []
        for ci in cis {
          items.push(df_sqlite_hydrated_node(nodes, ci))
        }
        "Many([" + items.join(",") + "])"
      }
    }
    link_parts.push(lk + ":" + s)
  }
  "Node(" +
  df_canonical_fields_str(node.fields) +
  "|links={" +
  link_parts.join(",") +
  "})"
}

///|
fn df_sqlite_record_signature(rec : @storage.Record) -> String {
  let rel_parts : Array[String] = []
  let rkeys : Array[String] = []
  rec.relations.each(fn(k, _v) { rkeys.push(k) })
  rkeys.sort()
  for rk in rkeys {
    let h = rec.relations.get(rk).unwrap()
    let s = match h {
      @storage.HydratedRelation::One(None) => "One(None)"
      @storage.HydratedRelation::One(Some(rr)) => {
        let nl_parts : Array[String] = []
        let nl_keys : Array[String] = []
        rr.nested_links.each(fn(k, _v) { nl_keys.push(k) })
        nl_keys.sort()
        for nlk in nl_keys {
          let lv = rr.nested_links.get(nlk).unwrap()
          let ls = match lv {
            @storage.HydratedNodeLinks::One(None) => "One(None)"
            @storage.HydratedNodeLinks::One(Some(ci)) =>
              "One(" + df_sqlite_hydrated_node(rr.nested_nodes, ci) + ")"
            @storage.HydratedNodeLinks::Many(cis) => {
              let items : Array[String] = []
              for ci in cis {
                items.push(df_sqlite_hydrated_node(rr.nested_nodes, ci))
              }
              "Many([" + items.join(",") + "])"
            }
          }
          nl_parts.push(nlk + ":" + ls)
        }
        "One(" +
        df_canonical_fields_str(rr.fields) +
        "|nested={" +
        nl_parts.join(",") +
        "})"
      }
      @storage.HydratedRelation::Many(rrs) => {
        let items : Array[String] = []
        for rr in rrs {
          let nl_parts : Array[String] = []
          let nl_keys : Array[String] = []
          rr.nested_links.each(fn(k, _v) { nl_keys.push(k) })
          nl_keys.sort()
          for nlk in nl_keys {
            let lv = rr.nested_links.get(nlk).unwrap()
            let ls = match lv {
              @storage.HydratedNodeLinks::One(None) => "One(None)"
              @storage.HydratedNodeLinks::One(Some(ci)) =>
                "One(" + df_sqlite_hydrated_node(rr.nested_nodes, ci) + ")"
              @storage.HydratedNodeLinks::Many(cis) => {
                let citems : Array[String] = []
                for ci in cis {
                  citems.push(df_sqlite_hydrated_node(rr.nested_nodes, ci))
                }
                "Many([" + citems.join(",") + "])"
              }
            }
            nl_parts.push(nlk + ":" + ls)
          }
          items.push(
            df_canonical_fields_str(rr.fields) +
            "|nested={" +
            nl_parts.join(",") +
            "}",
          )
        }
        "Many([" + items.join(",") + "])"
      }
    }
    rel_parts.push(rk + ":" + s)
  }
  "Rec(" +
  df_canonical_fields_str(rec.fields) +
  "|rels={" +
  rel_parts.join(",") +
  "})"
}

///|
fn df_pg_record_signature_normalized(
  bijection : DfIdBijection,
  entity_name : String,
  rec : @storage.Record,
  ctx : String,
) -> String raise {
  let norm_fields = bijection.normalize_pg_fields(entity_name, rec.fields, ctx)
  let rel_parts : Array[String] = []
  let rkeys : Array[String] = []
  rec.relations.each(fn(k, _v) { rkeys.push(k) })
  rkeys.sort()
  for rk in rkeys {
    let ep = bijection.table_map.get_relation_endpoint(entity_name, rk).unwrap()
    let tgt = ep.target_entity
    let h = rec.relations.get(rk).unwrap()
    let s = match h {
      @storage.HydratedRelation::One(None) => "One(None)"
      @storage.HydratedRelation::One(Some(rr)) => {
        let rr_fields = bijection.normalize_pg_fields(tgt, rr.fields, ctx)
        let nl_parts : Array[String] = []
        let nl_keys : Array[String] = []
        rr.nested_links.each(fn(k, _v) { nl_keys.push(k) })
        nl_keys.sort()
        for nlk in nl_keys {
          let nep = bijection.table_map.get_relation_endpoint(tgt, nlk).unwrap()
          let lv = rr.nested_links.get(nlk).unwrap()
          let ls = match lv {
            @storage.HydratedNodeLinks::One(None) => "One(None)"
            @storage.HydratedNodeLinks::One(Some(ci)) =>
              "One(" +
              df_normalize_hydrated_node(
                bijection,
                nep.target_entity,
                rr.nested_nodes,
                ci,
                ctx,
              ) +
              ")"
            @storage.HydratedNodeLinks::Many(cis) => {
              let items : Array[String] = []
              for ci in cis {
                items.push(
                  df_normalize_hydrated_node(
                    bijection,
                    nep.target_entity,
                    rr.nested_nodes,
                    ci,
                    ctx,
                  ),
                )
              }
              "Many([" + items.join(",") + "])"
            }
          }
          nl_parts.push(nlk + ":" + ls)
        }
        "One(" +
        df_canonical_fields_str(rr_fields) +
        "|nested={" +
        nl_parts.join(",") +
        "})"
      }
      @storage.HydratedRelation::Many(rrs) => {
        let items : Array[String] = []
        for rr in rrs {
          let rr_fields = bijection.normalize_pg_fields(tgt, rr.fields, ctx)
          let nl_parts : Array[String] = []
          let nl_keys : Array[String] = []
          rr.nested_links.each(fn(k, _v) { nl_keys.push(k) })
          nl_keys.sort()
          for nlk in nl_keys {
            let nep = bijection.table_map
              .get_relation_endpoint(tgt, nlk)
              .unwrap()
            let lv = rr.nested_links.get(nlk).unwrap()
            let ls = match lv {
              @storage.HydratedNodeLinks::One(None) => "One(None)"
              @storage.HydratedNodeLinks::One(Some(ci)) =>
                "One(" +
                df_normalize_hydrated_node(
                  bijection,
                  nep.target_entity,
                  rr.nested_nodes,
                  ci,
                  ctx,
                ) +
                ")"
              @storage.HydratedNodeLinks::Many(cis) => {
                let citems : Array[String] = []
                for ci in cis {
                  citems.push(
                    df_normalize_hydrated_node(
                      bijection,
                      nep.target_entity,
                      rr.nested_nodes,
                      ci,
                      ctx,
                    ),
                  )
                }
                "Many([" + citems.join(",") + "])"
              }
            }
            nl_parts.push(nlk + ":" + ls)
          }
          items.push(
            df_canonical_fields_str(rr_fields) +
            "|nested={" +
            nl_parts.join(",") +
            "}",
          )
        }
        "Many([" + items.join(",") + "])"
      }
    }
    rel_parts.push(rk + ":" + s)
  }
  "Rec(" +
  df_canonical_fields_str(norm_fields) +
  "|rels={" +
  rel_parts.join(",") +
  "})"
}

///|
async fn run_df_query_checks(
  rng : FuzzRng,
  cfg : DfSchemaConfig,
  sql_storage : @storage.ERStorage,
  sql_drv : &@driver.DatabaseDriver,
  pg_storage : @storage.ERStorage,
  pg_drv : &@driver.DatabaseDriver,
  bijection : DfIdBijection,
  snap : DfSnapshot,
  seed : Int32,
  phase_step : Int32,
  fault : DfFault,
) -> Unit {
  let base_ctx = "[driver_differential_fuzz seed=" +
    seed.to_string() +
    " step=" +
    phase_step.to_string()

  // 1. 6 complex MatchExp + Modifier (paginated deterministic order) queries across base & view roots
  let roots : Array[String] = [
    "DfE0", "DfHighE0", "DfNestedHighE0", "DfUnion", "DfHighUnion", "DfInputA",
  ]
  if cfg.has_linked_high_e0 {
    roots.push("DfLinkedHighE0")
  }
  for qi = 0; qi < 6; qi = qi + 1 {
    let qctx = base_ctx + " query=match#" + qi.to_string() + "]"
    let root = rng.pick(roots)
    let is_e0_root = root == "DfE0" ||
      root == "DfHighE0" ||
      root == "DfNestedHighE0" ||
      root == "DfLinkedHighE0"
    let exp = if is_e0_root {
      df_gen_e0_match(rng, cfg, 2)
    } else {
      df_gen_scalar_match(rng, false, false)
    }
    let col1 = if is_e0_root {
      rng.pick(["score", "label", "tag", "active", "balance"])
    } else {
      rng.pick(["score", "label"])
    }
    let col2 = rng.pick(["score", "label"])
    let lim_opt : Int32? = if rng.chance(2, 3) {
      Some(1 + rng.next_int(4))
    } else {
      None
    }
    let off_opt : Int32? = if lim_opt is Some(_) && rng.chance(1, 2) {
      Some(rng.next_int(3))
    } else {
      None
    }
    let modifier = @storage.Modifier::new(
      order_by=[
        df_gen_order_by(rng, col1),
        df_gen_order_by(rng, col2),
        @storage.OrderBy::asc("seq"),
      ],
      limit=lim_opt,
      offset=off_opt,
    )
    let sql_res = sql_storage.find(
      sql_drv,
      root,
      match_exp=exp,
      query=@storage.AttributeQuery::All,
      modifier=Some(modifier),
    )
    let pg_res = pg_storage.find(
      pg_drv,
      root,
      match_exp=exp,
      query=@storage.AttributeQuery::All,
      modifier=Some(modifier),
    )

    let sql_sigs : Array[String] = []
    for r in sql_res {
      sql_sigs.push(df_sqlite_record_signature(r))
    }
    let pg_sigs : Array[String] = []
    for r in pg_res {
      let mut sig = df_pg_record_signature_normalized(bijection, root, r, qctx)
      if fault == DfFault::CorruptPgBijectionId &&
        qi == 0 &&
        pg_sigs.length() == 0 {
        sig = sig + "|BAD_ID"
      }
      pg_sigs.push(sig)
    }
    if fault == DfFault::CorruptPgQueryOrder && pg_sigs.length() >= 2 {
      let tmp = pg_sigs[0]
      pg_sigs[0] = pg_sigs[1]
      pg_sigs[1] = tmp
    }
    if sql_sigs != pg_sigs {
      fail(
        qctx +
        " [query-match-diverge] root=" +
        root +
        " exp=" +
        describe_match_exp(exp) +
        "\n  SQLite=" +
        fuzz_join_strings(sql_sigs) +
        "\n  PG(norm)=" +
        fuzz_join_strings(pg_sigs),
      )
    }
  }

  // 2. Pure NULLS & multi-column OrderBy WITHOUT `seq` tie-breaker (no limit/offset)
  // Verifies identical translated ID set AND identical index-by-index (col1, col2) tuple order!
  for oi = 0; oi < 2; oi = oi + 1 {
    let qctx = base_ctx + " query=order_nulls#" + oi.to_string() + "]"
    let col1 = if oi == 0 { "score" } else { "tag" }
    let col2 = if oi == 0 { "label" } else { "score" }
    let modifier = @storage.Modifier::new(order_by=[
      df_gen_order_by(rng, col1),
      df_gen_order_by(rng, col2),
    ])
    let sql_res = sql_storage.find(
      sql_drv,
      "DfE0",
      query=@storage.AttributeQuery::Fields(["id", col1, col2]),
      modifier=Some(modifier),
    )
    let pg_res = pg_storage.find(
      pg_drv,
      "DfE0",
      query=@storage.AttributeQuery::Fields(["id", col1, col2]),
      modifier=Some(modifier),
    )
    let sql_ids : Array[String] = []
    let sql_keys : Array[String] = []
    for r in sql_res {
      sql_ids.push(r.id().unwrap())
      sql_keys.push(
        fuzz_sql_value_str(r.get(col1).unwrap_or(@driver.SqlValue::Null)) +
        "|" +
        fuzz_sql_value_str(r.get(col2).unwrap_or(@driver.SqlValue::Null)),
      )
    }
    let pg_ids : Array[String] = []
    let pg_keys : Array[String] = []
    for r in pg_res {
      pg_ids.push(bijection.entity_to_sqlite("DfE0", r.id().unwrap(), qctx))
      pg_keys.push(
        fuzz_sql_value_str(r.get(col1).unwrap_or(@driver.SqlValue::Null)) +
        "|" +
        fuzz_sql_value_str(r.get(col2).unwrap_or(@driver.SqlValue::Null)),
      )
    }
    if fault == DfFault::CorruptPgQueryOrder && pg_keys.length() >= 2 {
      let tmp = pg_keys[0]
      pg_keys[0] = pg_keys[pg_keys.length() - 1]
      pg_keys[pg_keys.length() - 1] = tmp
    }
    let s_sorted = fuzz_sort_strings(sql_ids)
    let p_sorted = fuzz_sort_strings(pg_ids)
    if s_sorted != p_sorted {
      fail(
        qctx +
        " [order-ids-diverge] SQLite=" +
        fuzz_join_strings(s_sorted) +
        " vs PG(norm)=" +
        fuzz_join_strings(p_sorted),
      )
    }
    if sql_keys != pg_keys {
      fail(
        qctx +
        " [order-keys-diverge] cols=(" +
        col1 +
        "," +
        col2 +
        ")\n  SQLite=" +
        fuzz_join_strings(sql_keys) +
        "\n  PG=" +
        fuzz_join_strings(pg_keys),
      )
    }
  }

  // 2b. Dedicated case-sensitive LIKE / Contains / escape parity probe on DfE0
  {
    let qctx = base_ctx + " query=like_case_escape]"
    let like_exp = match rng.next_int(3) {
      0 => @storage.MatchExp::Like("label", "alpha%")
      1 => @storage.MatchExp::Like("label", "Alpha%")
      _ => @storage.MatchExp::Contains("label", "alpha")
    }
    let like_mod = @storage.Modifier::new(order_by=[
      @storage.OrderBy::asc("seq"),
    ])
    let sql_res = sql_storage.find(
      sql_drv,
      "DfE0",
      match_exp=like_exp,
      query=@storage.AttributeQuery::Fields(["id", "seq", "label"]),
      modifier=Some(like_mod),
    )
    let pg_res = pg_storage.find(
      pg_drv,
      "DfE0",
      match_exp=like_exp,
      query=@storage.AttributeQuery::Fields(["id", "seq", "label"]),
      modifier=Some(like_mod),
    )
    let sql_sigs = sql_res.map(df_sqlite_record_signature)
    let pg_sigs : Array[String] = []
    for r in pg_res {
      pg_sigs.push(
        df_pg_record_signature_normalized(bijection, "DfE0", r, qctx),
      )
    }
    if sql_sigs != pg_sigs {
      fail(
        qctx +
        " [like-case-diverge] exp=" +
        describe_match_exp(like_exp) +
        "\n  SQLite=" +
        fuzz_join_strings(sql_sigs) +
        "\n  PG(norm)=" +
        fuzz_join_strings(pg_sigs),
      )
    }
  }

  // 3. Multi-level AttributeQuery::Tree hydration (2-hop DfE0 -> r0_src -> r1_src + sym_peers/fr_r0_src/mru_src)
  {
    let qctx = base_ctx + " query=hydrate_tree_e0]"
    let r0_q = @storage.RelationQuery::new(
      "r0_src",
      fields=["id", "seq", "label", "score"],
      match_exp=if rng.chance(1, 2) {
        @storage.MatchExp::All
      } else {
        @storage.MatchExp::IsNotNull("score")
      },
      modifier=Some(
        @storage.Modifier::new(
          order_by=[
            @storage.OrderBy::desc(
              "score",
              nulls=Some(@storage.NullsOrder::NullsLast),
            ),
            @storage.OrderBy::asc("seq"),
          ],
          limit=Some(3),
        ),
      ),
    )
    let _ = r0_q.add_child(
      @storage.NestedRelationQueryNode::new(
        "r1_src",
        fields=["id", "seq", "label", "score"],
        modifier=Some(
          @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
        ),
      ),
    )
    let rel_qs : Array[@storage.RelationQuery] = [
      r0_q,
      @storage.RelationQuery::new(
        "fr_r0_src",
        fields=["id", "seq", "score"],
        modifier=Some(
          @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
        ),
      ),
      @storage.RelationQuery::new(
        "mru_src",
        fields=["id", "seq", "label"],
        modifier=Some(
          @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
        ),
      ),
    ]
    if cfg.r2_spec.is_symmetric {
      rel_qs.push(
        @storage.RelationQuery::new(
          "sym_peers",
          fields=["id", "seq", "label"],
          modifier=Some(
            @storage.Modifier::new(order_by=[
              @storage.OrderBy::desc("label"),
              @storage.OrderBy::asc("seq"),
            ]),
          ),
        ),
      )
    }
    let tree_q = @storage.AttributeQuery::Tree(
      fields=["id", "seq", "label", "score", "tag"],
      relations=rel_qs,
    )
    let root_order : Array[@storage.OrderBy] = if cfg.has_linked_high_e0 &&
      rng.chance(1, 2) {
      [
        @storage.OrderBy::desc(
          "r0_src.label",
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
        @storage.OrderBy::asc("seq"),
      ]
    } else {
      [
        @storage.OrderBy::asc(
          "score",
          nulls=Some(@storage.NullsOrder::NullsFirst),
        ),
        @storage.OrderBy::asc("seq"),
      ]
    }
    let root_mod = @storage.Modifier::new(
      order_by=root_order,
      limit=Some(4),
      offset=Some(rng.next_int(2)),
    )
    let sql_res = sql_storage.find(
      sql_drv,
      "DfE0",
      query=tree_q,
      modifier=Some(root_mod),
    )
    let pg_res = pg_storage.find(
      pg_drv,
      "DfE0",
      query=tree_q,
      modifier=Some(root_mod),
    )
    let sql_sigs = sql_res.map(df_sqlite_record_signature)
    let pg_sigs : Array[String] = []
    for r in pg_res {
      pg_sigs.push(
        df_pg_record_signature_normalized(bijection, "DfE0", r, qctx),
      )
    }
    if sql_sigs != pg_sigs {
      fail(
        qctx +
        " [hydrate-tree-e0-diverge]\n  SQLite=" +
        fuzz_join_strings(sql_sigs) +
        "\n  PG(norm)=" +
        fuzz_join_strings(pg_sigs),
      )
    }
  }

  // 4. Hydrate DfE2 -> union_ref (MergedEntity hydration!)
  {
    let qctx = base_ctx + " query=hydrate_tree_e2_merged]"
    let tree_q = @storage.AttributeQuery::Tree(
      fields=["id", "seq", "label", "score"],
      relations=[
        @storage.RelationQuery::new(
          "union_ref",
          fields=["id", "seq", "label", "score", "__type"],
          modifier=Some(
            @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
          ),
        ),
      ],
    )
    let root_mod = @storage.Modifier::new(order_by=[
      @storage.OrderBy::asc("seq"),
    ])
    let sql_res = sql_storage.find(
      sql_drv,
      "DfE2",
      query=tree_q,
      modifier=Some(root_mod),
    )
    let pg_res = pg_storage.find(
      pg_drv,
      "DfE2",
      query=tree_q,
      modifier=Some(root_mod),
    )
    let sql_sigs = sql_res.map(df_sqlite_record_signature)
    let pg_sigs : Array[String] = []
    for r in pg_res {
      pg_sigs.push(
        df_pg_record_signature_normalized(bijection, "DfE2", r, qctx),
      )
    }
    if sql_sigs != pg_sigs {
      fail(
        qctx +
        " [hydrate-tree-e2-diverge]\n  SQLite=" +
        fuzz_join_strings(sql_sigs) +
        "\n  PG(norm)=" +
        fuzz_join_strings(pg_sigs),
      )
    }
  }

  // 5. find_relations (filtered by source_id / target_id) & find_relation_by_id parity
  {
    let qctx = base_ctx + " query=find_relations_filtered]"
    let e0_ids = df_sorted_ids(snap, "DfE0")
    if e0_ids.length() > 0 {
      let sid = rng.pick(e0_ids)
      let pg_sid = bijection.entity_to_pg("DfE0", sid, qctx)
      let check_rels : Array[String] = [
        "DfR0", "DfFilteredR0", "DfMrUnion", "DfHighMrUnion",
      ]
      if cfg.r2_spec.is_symmetric {
        check_rels.push("DfR2")
      }
      for rname in check_rels {
        let s_links = sql_storage.find_relations(
          sql_drv,
          rname,
          source_id=Some(sid),
        )
        let p_links = pg_storage.find_relations(
          pg_drv,
          rname,
          source_id=Some(pg_sid),
        )
        let s_sigs : Array[String] = []
        for lr in s_links {
          s_sigs.push(df_canonical_fields_str(lr.fields))
        }
        let p_sigs : Array[String] = []
        for lr in p_links {
          p_sigs.push(
            df_canonical_fields_str(
              bijection.normalize_pg_fields(rname, lr.fields, qctx),
            ),
          )
        }
        s_sigs.sort()
        p_sigs.sort()
        if s_sigs != p_sigs {
          fail(
            qctx +
            " [find-relations-diverge] rel=" +
            rname +
            " sid=" +
            sid +
            "\n  SQLite=" +
            fuzz_join_strings(s_sigs) +
            "\n  PG(norm)=" +
            fuzz_join_strings(p_sigs),
          )
        }
      }
    }
    let mr_lids = df_sorted_ids(snap, "DfMrUnion")
    if mr_lids.length() > 0 {
      let lid = rng.pick(mr_lids)
      let pg_lid = bijection.rel_to_pg("DfMrUnion", lid, qctx)
      let s_rec = sql_storage.find_relation_by_id(sql_drv, "DfMrUnion", lid)
      let p_rec = pg_storage.find_relation_by_id(pg_drv, "DfMrUnion", pg_lid)
      let s_str = match s_rec {
        Some(r) => df_canonical_fields_str(r.fields)
        None => "None"
      }
      let p_str = match p_rec {
        Some(r) =>
          df_canonical_fields_str(
            bijection.normalize_pg_fields("DfMrUnion", r.fields, qctx),
          )
        None => "None"
      }
      if s_str != p_str {
        fail(
          qctx +
          " [find-relation-by-id-diverge] lid=" +
          lid +
          " SQLite=" +
          s_str +
          " PG(norm)=" +
          p_str,
        )
      }
    }
  }

  // 6. Invalid query fail-fast parity (Between with Null bound must raise InvalidQuery on both)
  let qctx = base_ctx + " query=invalid_between_null]"
  let bad_exp = @storage.MatchExp::Between(
    "score",
    @driver.SqlValue::Null,
    @driver.SqlValue::Int(5L),
  )
  let sql_err : @storage.StorageError? = try {
    let _ = sql_storage.find(sql_drv, "DfE0", match_exp=bad_exp)
    None
  } catch {
    err => Some(err)
  }
  let pg_err : @storage.StorageError? = try {
    let _ = pg_storage.find(pg_drv, "DfE0", match_exp=bad_exp)
    None
  } catch {
    err => Some(err)
  }
  match (sql_err, pg_err) {
    (Some(se), Some(pe)) => {
      let sc = df_classify_storage_error(se)
      let pc = df_classify_storage_error(pe)
      if sc != "InvalidQuery" || pc != "InvalidQuery" {
        fail(
          qctx +
          " expected InvalidQuery on both, got SQLite=" +
          sc +
          " PG=" +
          pc,
        )
      }
    }
    _ =>
      fail(
        qctx +
        " expected both SQLite and PG to reject Null-bound Between with InvalidQuery",
      )
  }

  // 7. Decimal(18, 6) aggregate arithmetic parity (GROUP BY active: COUNT, SUM, MIN, MAX on balance)
  let agg_ctx = base_ctx + " query=decimal_aggregate]"
  let agg_req = @storage.AggregateRequest::new(
    group_by=["active"],
    metrics=[
      @storage.AggregateMetric::count_all(alias_name="cnt"),
      @storage.AggregateMetric::sum("sum_bal", "balance"),
      @storage.AggregateMetric::min("min_bal", "balance"),
      @storage.AggregateMetric::max("max_bal", "balance"),
    ],
    order_by=[@storage.OrderBy::asc("active")],
  )
  let sql_agg = sql_storage.aggregate(sql_drv, "DfE0", agg_req)
  let pg_agg = pg_storage.aggregate(pg_drv, "DfE0", agg_req)
  let sql_agg_sigs : Array[String] = []
  for row in sql_agg {
    sql_agg_sigs.push(
      df_canonical_fields_str(row.group_keys) +
      "=>" +
      df_canonical_fields_str(row.metrics),
    )
  }
  let pg_agg_sigs : Array[String] = []
  for i = 0; i < pg_agg.length(); i = i + 1 {
    let row = pg_agg[i]
    let mcopy = df_copy_fields(row.metrics)
    if fault == DfFault::CorruptPgDecimalAggregate && i == 0 {
      mcopy.set("sum_bal", @driver.SqlValue::Decimal(fuzz_dec("999999.999999")))
    }
    pg_agg_sigs.push(
      df_canonical_fields_str(row.group_keys) +
      "=>" +
      df_canonical_fields_str(mcopy),
    )
  }
  if sql_agg_sigs != pg_agg_sigs {
    fail(
      agg_ctx +
      " [decimal-aggregate-diverge]\n  SQLite=" +
      fuzz_join_strings(sql_agg_sigs) +
      "\n  PG=" +
      fuzz_join_strings(pg_agg_sigs),
    )
  }

  // 8. HierarchyMatch WITH RECURSIVE CTE parity across SQLite & PG (Descendants/Ancestors, include_self, max_depth)
  let e2_ids = df_sorted_ids(snap, "DfE2")
  if e2_ids.length() > 0 {
    for hi = 0; hi < 3; hi = hi + 1 {
      let hctx = base_ctx + " query=hierarchy#" + hi.to_string() + "]"
      let sql_root = rng.pick(e2_ids)
      let pg_root = bijection.entity_to_pg("DfE2", sql_root, hctx)
      let dir = if hi % 2 == 0 {
        @core.HierarchyDirection::Descendants
      } else {
        @core.HierarchyDirection::Ancestors
      }
      let inc_self = hi == 0 || rng.chance(1, 2)
      let depth = 1 + rng.next_int(5)
      let sql_hm = @storage.MatchExp::HierarchyMatch(
        parent_key="tree_parent",
        root_id=@driver.SqlValue::Text(sql_root),
        direction=dir,
        include_self=inc_self,
        max_depth=depth,
      )
      let pg_hm = @storage.MatchExp::HierarchyMatch(
        parent_key="tree_parent",
        root_id=@driver.SqlValue::Text(pg_root),
        direction=dir,
        include_self=inc_self,
        max_depth=depth,
      )
      let hmod = @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")])
      let sql_hrows = sql_storage.find(
        sql_drv,
        "DfE2",
        match_exp=sql_hm,
        query=@storage.AttributeQuery::All,
        modifier=Some(hmod),
      )
      let pg_hrows = pg_storage.find(
        pg_drv,
        "DfE2",
        match_exp=pg_hm,
        query=@storage.AttributeQuery::All,
        modifier=Some(hmod),
      )
      let s_sigs : Array[String] = []
      for r in sql_hrows {
        s_sigs.push(df_sqlite_record_signature(r))
      }
      let p_sigs : Array[String] = []
      for r in pg_hrows {
        p_sigs.push(
          df_pg_record_signature_normalized(bijection, "DfE2", r, hctx),
        )
      }
      if fault == DfFault::CorruptPgHierarchyResult && hi == 0 {
        if p_sigs.length() > 0 {
          let _ = p_sigs.pop()
        } else {
          p_sigs.push("PHANTOM_HIERARCHY_ROW")
        }
      }
      if s_sigs != p_sigs {
        fail(
          hctx +
          " [hierarchy-diverge] root=" +
          sql_root +
          " inc_self=" +
          inc_self.to_string() +
          " max_depth=" +
          depth.to_string() +
          "\n  SQLite=" +
          fuzz_join_strings(s_sigs) +
          "\n  PG(norm)=" +
          fuzz_join_strings(p_sigs),
        )
      }
    }
  }
}

///|
async fn run_df_fuzz_seed(
  seed : Int32,
  ops_count : Int32,
  sql_drv : &@driver.DatabaseDriver,
  pg_drv : &@driver.DatabaseDriver,
  fault : DfFault,
) -> Int32 {
  let rng = FuzzRng::new(seed)
  let cfg = build_df_fuzz_schema(rng)

  let sql_storage = @storage.ERStorage::new(cfg.schema, @driver.Dialect::Sqlite)
  sql_storage.setup(sql_drv)

  fuzz_reset_pg_public_schema(pg_drv)
  let pg_storage = @storage.ERStorage::new(
    cfg.schema,
    @driver.Dialect::Postgres,
  )
  pg_storage.setup(pg_drv)

  // Intentionally offset PG sequence so SQLite IDs (rec_1, rec_2, ...) and PG IDs
  // (rec_50101, rec_50102, ...) are strictly disjoint, proving IdBijection translates every ID!
  let pg_seq_offset = 50000L + seed.to_int64() * 100L
  let _ = pg_drv.query("SELECT setval('\"_axiom_id_seq\"', $1::bigint, true)", [
    @driver.SqlValue::Int(pg_seq_offset),
  ])

  let bijection = DfIdBijection::new(sql_storage.table_map(@kernel.Cap::mint()))
  let seq_ref : Ref[Int64] = { val: 1L, }
  let mut sql_snap = take_df_snapshot(
    sql_storage,
    sql_drv,
    cfg,
    "[driver_differential_fuzz seed=" + seed.to_string() + " step=0]",
  )
  let mut pg_snap = take_df_snapshot(
    pg_storage,
    pg_drv,
    cfg,
    "[driver_differential_fuzz seed=" + seed.to_string() + " step=0]",
  )
  let mut executed = 0
  let mid_step = ops_count / 2

  for step = 1; step <= ops_count; step = step + 1 {
    let sql_intent = df_decide_intent(rng, cfg, sql_snap, seq_ref, step)
    let op_desc = sql_intent.describe()
    let step_ctx = "[driver_differential_fuzz seed=" +
      seed.to_string() +
      " step=" +
      step.to_string() +
      " op=" +
      op_desc +
      "]"
    let pg_intent = sql_intent.translate_to_pg(bijection, cfg, step_ctx)

    let sql_events : Array[@storage.RecordMutationEvent] = []
    let pg_events : Array[@storage.RecordMutationEvent] = []
    let sql_err = execute_df_intent(
      sql_storage, sql_drv, sql_intent, sql_events,
    )
    let pg_err = execute_df_intent(pg_storage, pg_drv, pg_intent, pg_events)

    // 1. Error classification parity
    let eff_pg_err : @storage.StorageError? = if fault ==
      DfFault::DivergeErrorClassification &&
      sql_err is Some(_) &&
      pg_err is Some(_) {
      Some(@storage.StorageError::Unsupported("injected-error-class-drift"))
    } else if fault == DfFault::CorruptPgCheckClassification {
      match pg_err {
        Some(@storage.StorageError::CheckConstraintViolation(..)) =>
          Some(
            @storage.StorageError::Driver(
              @driver.DriverError::QueryFailed(
                sqlstate=None,
                message="injected-check-class-drift",
              ),
            ),
          )
        _ => pg_err
      }
    } else {
      pg_err
    }
    match (sql_err, eff_pg_err) {
      (None, None) => {
        executed = executed + 1
        // 2. Event stream multiset reconciliation + ID bijection registration
        reconcile_df_events(sql_events, pg_events, bijection, step_ctx, fault)
        // 3. Full logical snapshot reconciliation across all entities, relations & views
        let next_sql = take_df_snapshot(sql_storage, sql_drv, cfg, step_ctx)
        let next_pg = take_df_snapshot(pg_storage, pg_drv, cfg, step_ctx)
        reconcile_df_snapshots(
          next_sql, next_pg, bijection, cfg, step_ctx, fault,
        )
        sql_snap = next_sql
        pg_snap = next_pg
      }
      (Some(se), Some(pe)) => {
        let sc = df_classify_storage_error(se)
        let pc = df_classify_storage_error(pe)
        if sc != pc {
          fail(
            step_ctx +
            " [error-class-diverge] SQLite=" +
            sc +
            "(" +
            df_describe_storage_error(se) +
            ") vs PG=" +
            pc +
            "(" +
            df_describe_storage_error(pe) +
            ")",
          )
        }
        if sc == "DriverOther" {
          fail(
            step_ctx +
            " [unexpected-driver-error] both threw DriverOther: SQLite=" +
            df_describe_storage_error(se) +
            " PG=" +
            df_describe_storage_error(pe),
          )
        }
        // Rejected writes must emit 0 events and leave both DBs unchanged
        if sql_events.length() != 0 || pg_events.length() != 0 {
          fail(
            step_ctx +
            " [rejected-events] expected 0 events on rejection, got SQLite=" +
            sql_events.length().to_string() +
            " PG=" +
            pg_events.length().to_string(),
          )
        }
        let next_sql = take_df_snapshot(sql_storage, sql_drv, cfg, step_ctx)
        let next_pg = take_df_snapshot(pg_storage, pg_drv, cfg, step_ctx)
        assert_df_snapshots_identical_same_db(
          sql_snap,
          next_sql,
          step_ctx + "(SQLite)",
        )
        assert_df_snapshots_identical_same_db(
          pg_snap,
          next_pg,
          step_ctx + "(PG)",
        )
      }
      (Some(se), None) =>
        fail(
          step_ctx +
          " [error-parity-diverge] SQLite REJECTED (" +
          df_describe_storage_error(se) +
          ") but PG SUCCEEDED",
        )
      (None, Some(pe)) =>
        fail(
          step_ctx +
          " [error-parity-diverge] SQLite SUCCEEDED but PG REJECTED (" +
          df_describe_storage_error(pe) +
          ")",
        )
    }

    // 4. Interleaved complex query differential reconciliation (mid-seed & end-of-seed)
    if step == mid_step || step == ops_count {
      run_df_query_checks(
        rng, cfg, sql_storage, sql_drv, pg_storage, pg_drv, bijection, sql_snap,
        seed, step, fault,
      )
    }
  }

  executed
}

///|
async test "driver_differential_fuzz SQLite vs Postgres (Decimal arithmetic/sorting/CHECK, HierarchyMatch, ID bijection, errors, events, snapshots)" {
  let seeds = fuzz_seed_count()
  @driver.with_isolated_pg_db("diff_fuzz", async fn(pg) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let mut ran = 0
    for seed = 1; seed <= seeds; seed = seed + 1 {
      let sqlite_db = @driver.SqliteDriver::open_memory()
      let sql_drv : &@driver.DatabaseDriver = sqlite_db
      let executed = run_df_fuzz_seed(
        seed,
        36,
        sql_drv,
        pg_drv,
        DfFault::NoFault,
      )
      sql_drv.close()
      assert_true(
        executed >= 15,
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
      "[fuzz-seeds] suite=driver_differential_fuzz backend=sqlite-vs-postgres seeds=" +
      ran.to_string(),
    )
  })
}

///|
async test "driver_differential_fuzz bad-truth sensitivity (error class, events, snapshots, order, bijection, Decimal aggregate, CHECK class, HierarchyMatch)" {
  let faults : Array[(String, DfFault)] = [
    ("diverge_error_classification", DfFault::DivergeErrorClassification),
    ("drop_pg_event", DfFault::DropPgEvent),
    ("corrupt_pg_snapshot_field", DfFault::CorruptPgSnapshotField),
    ("corrupt_pg_query_order", DfFault::CorruptPgQueryOrder),
    ("corrupt_pg_bijection_id", DfFault::CorruptPgBijectionId),
    ("corrupt_pg_decimal_aggregate", DfFault::CorruptPgDecimalAggregate),
    ("corrupt_pg_check_classification", DfFault::CorruptPgCheckClassification),
    ("corrupt_pg_hierarchy_result", DfFault::CorruptPgHierarchyResult),
  ]
  @driver.with_isolated_pg_db("diff_fuzz_bad_truth", async fn(pg) {
    let pg_drv : &@driver.DatabaseDriver = pg
    for entry in faults {
      let (fault_name, fault) = entry
      let mut caught = false
      let mut err_msg = ""
      for seed = 1; seed <= 8 && !caught; seed = seed + 1 {
        let sqlite_db = @driver.SqliteDriver::open_memory()
        let sql_drv : &@driver.DatabaseDriver = sqlite_db
        try {
          let _ = run_df_fuzz_seed(seed, 34, sql_drv, pg_drv, fault)
        } catch {
          err => {
            caught = true
            err_msg = err.to_string()
          }
        }
        sql_drv.close()
      }
      assert_true(
        caught,
        msg="bad-truth fault '" +
          fault_name +
          "' was NOT caught by driver_differential_fuzz",
      )
      assert_true(
        err_msg.contains("seed=") && err_msg.contains("step="),
        msg="bad-truth fault '" +
          fault_name +
          "' error lacked seed=/step= context: " +
          err_msg,
      )
    }
  })
}
