// Declaration-surface taboo conformance & legal-twin fuzz suite (`D-04`).
//
// Verifies that every registered declaration/build/first-use taboo guard fires
// deterministically with its exact structured error variant inside any randomly
// generated valid surrounding schema (`mulberry32`), while every legal twin
// executes end-to-end without over-tightened false rejections.

///|
/// Deterministic 32-bit `mulberry32` PRNG for reproducible surrounding-schema fuzzing.
priv struct Mulberry32 {
  mut state : UInt32
}

///|
fn Mulberry32::new(seed : Int32) -> Mulberry32 {
  { state: seed.reinterpret_as_uint(), }
}

///|
fn Mulberry32::next_u32(self : Mulberry32) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn Mulberry32::next_int(self : Mulberry32, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn Mulberry32::next_bool(self : Mulberry32) -> Bool {
  (self.next_u32() & 1U) == 1U
}

///|
fn parse_taboo_seeds() -> Int32 {
  match @axiom.get_env("AXIOM_TABOO_SEEDS") {
    None => 3
    Some(raw) => {
      let mut acc = 0
      let mut valid = raw.length() > 0
      for c in raw {
        if c >= '0' && c <= '9' {
          acc = acc * 10 + (c.to_int() - '0'.to_int())
        } else {
          valid = false
          break
        }
      }
      if valid && acc > 0 {
        acc
      } else {
        3
      }
    }
  }
}

///|
priv struct SurroundingSchema {
  entities : Array[@axiom.Entity]
  relations : Array[@axiom.Relation]
  dictionaries : Array[@axiom.RealDictionary]
  event_sources : Array[@axiom.EventSource]
  interactions : Array[@axiom.Interaction]
}

///|
fn gen_surrounding_schema(
  rng : Mulberry32,
  prefix : String,
) -> SurroundingSchema {
  let entities : Array[@axiom.Entity] = []
  let relations : Array[@axiom.Relation] = []
  let dictionaries : Array[@axiom.RealDictionary] = []
  let event_sources : Array[@axiom.EventSource] = []
  let interactions : Array[@axiom.Interaction] = []

  let base_count = 2 + rng.next_int(3) // 2..4 concrete entities
  let base_names : Array[String] = []
  let first_str_prop : Array[String] = []
  for i = 0; i < base_count; i = i + 1 {
    let ename = prefix + "E" + i.to_string()
    base_names.push(ename)
    let props : Array[@axiom.Property] = []
    let p_code = "code_" + i.to_string()
    first_str_prop.push(p_code)
    props.push(@axiom.Property::string(p_code))
    let extra_props = 1 + rng.next_int(3)
    for j = 0; j < extra_props; j = j + 1 {
      let pname = "f_" + i.to_string() + "_" + j.to_string()
      match rng.next_int(5) {
        0 => props.push(@axiom.Property::string(pname))
        1 =>
          if rng.next_bool() {
            props.push(
              @axiom.Property::int(
                pname,
                default_value=Some(
                  @axiom.DefaultValueSpec::Literal(Json::number(0.0)),
                ),
              ),
            )
          } else {
            props.push(@axiom.Property::int(pname))
          }
        2 => props.push(@axiom.Property::float(pname))
        3 => props.push(@axiom.Property::boolean(pname))
        _ => props.push(@axiom.Property::json(pname, nullable=true))
      }
    }
    let constraints : Array[@axiom.UniqueConstraint] = []
    if rng.next_bool() {
      constraints.push(
        @axiom.UniqueConstraint::new(prefix + "uq_" + i.to_string(), [p_code]),
      )
    }
    entities.push(@axiom.Entity::new(ename, properties=props, constraints~))
  }

  // Optionally add a valid FilteredEntity on the first surrounding entity
  if rng.next_bool() {
    entities.push(
      @axiom.Entity::filtered(
        prefix + "Filt0",
        base_entity=base_names[0],
        match_exp=@axiom.BoolExp::atom(
          first_str_prop[0],
          @axiom.MatchOp::IsNotNull,
        ),
      ),
    )
  }

  // Generate 1..3 valid relations with distinct property names and varied cardinalities
  let rel_count = 1 + rng.next_int(3)
  for r = 0; r < rel_count; r = r + 1 {
    let src_idx = rng.next_int(base_count)
    let mut tgt_idx = rng.next_int(base_count)
    let card_choice = rng.next_int(5)
    let rel_name = prefix + "Rel" + r.to_string()
    let sp = "sr_" + r.to_string()
    let tp = "tr_" + r.to_string()
    let rel_props : Array[@axiom.Property] = if rng.next_bool() {
      [@axiom.Property::int("weight")]
    } else {
      []
    }
    if card_choice == 4 {
      // Self-symmetric ManyToMany relation
      relations.push(
        @axiom.Relation::new(
          name=Some(rel_name),
          source=base_names[src_idx],
          source_property=sp,
          target=base_names[src_idx],
          target_property=sp,
          cardinality=@axiom.Cardinality::ManyToMany,
          is_symmetric=true,
          properties=rel_props,
        ),
      )
    } else {
      if tgt_idx == src_idx {
        tgt_idx = (src_idx + 1) % base_count
      }
      let card = match card_choice {
        0 => @axiom.Cardinality::OneToOne
        1 => @axiom.Cardinality::OneToMany
        2 => @axiom.Cardinality::ManyToOne
        _ => @axiom.Cardinality::ManyToMany
      }
      relations.push(
        @axiom.Relation::new(
          name=Some(rel_name),
          source=base_names[src_idx],
          source_property=sp,
          target=base_names[tgt_idx],
          target_property=tp,
          cardinality=card,
          properties=rel_props,
        ),
      )
    }
  }

  // Generate 1..2 surrounding dictionaries
  let dict_count = 1 + rng.next_int(2)
  for d = 0; d < dict_count; d = d + 1 {
    let dname = prefix + "dict_" + d.to_string()
    if d == 0 && rng.next_bool() {
      dictionaries.push(
        @axiom.RealDictionary::new(
          dname,
          @axiom.ScalarType::Int,
          computation=Some(
            @axiom.ComputationSpec::Count(
              @axiom.CountSpec::new(record_name=base_names[0]),
            ),
          ),
        ),
      )
    } else {
      let st = match rng.next_int(3) {
        0 => @axiom.ScalarType::Int
        1 => @axiom.ScalarType::String
        _ => @axiom.ScalarType::Boolean
      }
      dictionaries.push(@axiom.RealDictionary::new(dname, st))
    }
  }

  // Generate 1 surrounding interaction and optional event source
  interactions.push(
    @axiom.Interaction::new(
      name=prefix + "ping",
      action=@axiom.Action::new(
        prefix + "ping_act",
        kind=@axiom.ActionKind::Custom("ping"),
      ),
    ),
  )
  if rng.next_bool() {
    event_sources.push(
      @axiom.EventSource::new(
        prefix + "ev",
        @axiom.interaction_event_entity_name,
      ),
    )
  }

  { entities, relations, dictionaries, event_sources, interactions, }
}

///|
fn merge_entities(
  base : Array[@axiom.Entity],
  extra : Array[@axiom.Entity],
) -> Array[@axiom.Entity] {
  let out : Array[@axiom.Entity] = []
  for x in base {
    out.push(x)
  }
  for x in extra {
    out.push(x)
  }
  out
}

///|
fn merge_relations(
  base : Array[@axiom.Relation],
  extra : Array[@axiom.Relation],
) -> Array[@axiom.Relation] {
  let out : Array[@axiom.Relation] = []
  for x in base {
    out.push(x)
  }
  for x in extra {
    out.push(x)
  }
  out
}

///|
fn merge_dictionaries(
  base : Array[@axiom.RealDictionary],
  extra : Array[@axiom.RealDictionary],
) -> Array[@axiom.RealDictionary] {
  let out : Array[@axiom.RealDictionary] = []
  for x in base {
    out.push(x)
  }
  for x in extra {
    out.push(x)
  }
  out
}

///|
fn merge_event_sources(
  base : Array[@axiom.EventSource],
  extra : Array[@axiom.EventSource],
) -> Array[@axiom.EventSource] {
  let out : Array[@axiom.EventSource] = []
  for x in base {
    out.push(x)
  }
  for x in extra {
    out.push(x)
  }
  out
}

///|
fn merge_interactions(
  base : Array[@axiom.Interaction],
  extra : Array[@axiom.Interaction],
) -> Array[@axiom.Interaction] {
  let out : Array[@axiom.Interaction] = []
  for x in base {
    out.push(x)
  }
  for x in extra {
    out.push(x)
  }
  out
}

///|
fn build_schema_with(
  sur : SurroundingSchema,
  extra_entities~ : Array[@axiom.Entity] = [],
  extra_relations~ : Array[@axiom.Relation] = [],
  extra_dictionaries~ : Array[@axiom.RealDictionary] = [],
  extra_event_sources~ : Array[@axiom.EventSource] = [],
  extra_interactions~ : Array[@axiom.Interaction] = [],
) -> @axiom.Schema raise @axiom.SchemaError {
  @axiom.Schema::new(
    entities=merge_entities(sur.entities, extra_entities),
    relations=merge_relations(sur.relations, extra_relations),
    dictionaries=merge_dictionaries(sur.dictionaries, extra_dictionaries),
    event_sources=merge_event_sources(sur.event_sources, extra_event_sources),
    interactions=merge_interactions(sur.interactions, extra_interactions),
  )
}

///|
fn mk_sample_entity(
  name : String,
  extra_props~ : Array[@axiom.Property] = [],
) -> @axiom.Entity {
  let props : Array[@axiom.Property] = [
    @axiom.Property::string("label"),
    @axiom.Property::int("score"),
  ]
  for p in extra_props {
    props.push(p)
  }
  @axiom.Entity::new(name, properties=props)
}

///|
fn mk_simple_interaction(name : String) -> @axiom.Interaction {
  @axiom.Interaction::new(
    name~,
    action=@axiom.Action::new(name, kind=@axiom.ActionKind::Custom(name)),
  )
}

///|
priv enum TabooOutcome {
  RejectedExpected(String)
  RejectedUnexpected(String)
  SilentlyAccepted
}

///|
fn expect_schema_error(
  build : () -> @axiom.Schema raise @axiom.SchemaError,
  predicate : (@axiom.SchemaError) -> String?,
) -> TabooOutcome {
  try {
    let _ = build()
    TabooOutcome::SilentlyAccepted
  } catch {
    err =>
      match predicate(err) {
        Some(tag) => TabooOutcome::RejectedExpected(tag)
        None => TabooOutcome::RejectedUnexpected(@debug.to_string(err))
      }
  }
}

///|
fn expect_activity_error(
  build : () -> @axiom.ActivityManager raise @axiom.ActivityError,
  predicate : (@axiom.ActivityError) -> String?,
) -> TabooOutcome {
  try {
    let _ = build()
    TabooOutcome::SilentlyAccepted
  } catch {
    err =>
      match predicate(err) {
        Some(tag) => TabooOutcome::RejectedExpected(tag)
        None => TabooOutcome::RejectedUnexpected(@debug.to_string(err))
      }
  }
}

///|
priv enum TabooRunner {
  Sync((SurroundingSchema, Mulberry32, String) -> TabooOutcome)
  Async(async (SurroundingSchema, Mulberry32, String) -> TabooOutcome)
}

///|
priv struct TabooCell {
  name : String
  phase : String
  run : TabooRunner
}

///|
priv enum LegalTwinRunner {
  Sync((SurroundingSchema, Mulberry32, String) -> Result[Unit, String])
  Async(async (SurroundingSchema, Mulberry32, String) -> Result[Unit, String])
}

///|
priv struct LegalTwinCell {
  name : String
  run : LegalTwinRunner
}

///|
priv enum EvalFaultInjection {
  None
  SwallowTabooGuard(String)
  WrongErrorFamily(String)
  BreakLegalTwin(String)
}

///|
priv struct CellEvalFailure {
  cell_kind : String
  cell_name : String
  seed : Int32
  detail : String
}

///|
priv struct MatrixEvalReport {
  seeds_per_cell : Int32
  taboo_cells : Int32
  legal_twin_cells : Int32
  total_scenarios : Int32
  passed_scenarios : Int32
  failures : Array[CellEvalFailure]
}

///|
fn format_failures(failures : Array[CellEvalFailure]) -> String {
  let buf = StringBuilder()
  for i = 0; i < failures.length(); i = i + 1 {
    if i > 0 {
      buf.write_string("\n")
    }
    let f = failures[i]
    buf.write_string(
      "[\{f.cell_kind}] cell='\{f.cell_name}' seed=\{f.seed}: \{f.detail}",
    )
  }
  buf.to_string()
}

///|
fn registered_taboo_cells() -> Array[TabooCell] {
  [
    // ----- Category 1: Reserved field name conflicts (5 cells) -----
    {
      name: "reserved_entity_prop_id",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new("Tb" + tag + "ResId", properties=[
          @axiom.Property::string("id"),
        ])
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentifier(
              kind="Property",
              name="id",
              ..
            ) => Some("SchemaError::InvalidIdentifier(Property.id)")
            _ => None
          }
        })
      }),
    },
    {
      name: "reserved_entity_prop_rowid",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new("Tb" + tag + "ResRowId", properties=[
          @axiom.Property::int("_rowId"),
        ])
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentifier(
              kind="Property",
              name="_rowId",
              ..
            ) => Some("SchemaError::InvalidIdentifier(Property._rowId)")
            _ => None
          }
        })
      }),
    },
    {
      name: "reserved_relation_prop_source",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "RsA")
        let b = mk_sample_entity("Tb" + tag + "RsB")
        let r = @axiom.Relation::new(
          name=Some("Tb" + tag + "RsRel"),
          source=a.name,
          source_property="bs",
          target=b.name,
          target_property="as_",
          cardinality=@axiom.Cardinality::ManyToMany,
          properties=[@axiom.Property::string("source")],
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[a, b], extra_relations=[r])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentifier(
                kind="Property",
                name="source",
                ..
              ) => Some("SchemaError::InvalidIdentifier(Relation.source)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "reserved_relation_prop_target",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "RtA")
        let b = mk_sample_entity("Tb" + tag + "RtB")
        let r = @axiom.Relation::new(
          name=Some("Tb" + tag + "RtRel"),
          source=a.name,
          source_property="bs",
          target=b.name,
          target_property="as_",
          cardinality=@axiom.Cardinality::ManyToMany,
          properties=[@axiom.Property::string("target")],
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[a, b], extra_relations=[r])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentifier(
                kind="Property",
                name="target",
                ..
              ) => Some("SchemaError::InvalidIdentifier(Relation.target)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "reserved_merged_prop_discriminator",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let x = mk_sample_entity("Tb" + tag + "DiscX", extra_props=[
          @axiom.Property::string("__type"),
        ])
        let y = mk_sample_entity("Tb" + tag + "DiscY")
        let m = @axiom.Entity::merged("Tb" + tag + "DiscM", input_entities=[
          x.name,
          y.name,
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[x, y, m]),
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(
                kind="MergedEntity",
                ..
              ) =>
                Some("SchemaError::ConflictingDeclaration(MergedEntity.__type)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 2: Duplicate names across all declaration namespaces (6 cells) -----
    {
      name: "duplicate_entity_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let name = "Tb" + tag + "DupE"
        let e1 = mk_sample_entity(name)
        let e2 = mk_sample_entity(name)
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[e1, e2]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(kind="Entity", name=n) if n ==
                name => Some("SchemaError::DuplicateName(Entity)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "duplicate_relation_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "DrA")
        let b = mk_sample_entity("Tb" + tag + "DrB")
        let rname = "Tb" + tag + "DupRel"
        let r1 = @axiom.Relation::new(
          name=Some(rname),
          source=a.name,
          source_property="b1",
          target=b.name,
          target_property="a1",
          cardinality=@axiom.Cardinality::ManyToMany,
        )
        let r2 = @axiom.Relation::new(
          name=Some(rname),
          source=a.name,
          source_property="b2",
          target=b.name,
          target_property="a2",
          cardinality=@axiom.Cardinality::ManyToMany,
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[a, b], extra_relations=[
              r1, r2,
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(kind="Relation", name=n) if n ==
                rname => Some("SchemaError::DuplicateName(Relation)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "duplicate_property_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new("Tb" + tag + "DupProp", properties=[
          @axiom.Property::string("dup_col"),
          @axiom.Property::int("dup_col"),
        ])
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::DuplicateName(kind="Property", ..) =>
              Some("SchemaError::DuplicateName(Property)")
            _ => None
          }
        })
      }),
    },
    {
      name: "duplicate_dictionary_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let dname = "tb" + tag + "dup_dict"
        let d1 = @axiom.RealDictionary::new(dname, @axiom.ScalarType::String)
        let d2 = @axiom.RealDictionary::new(dname, @axiom.ScalarType::Int)
        expect_schema_error(
          () => build_schema_with(sur, extra_dictionaries=[d1, d2]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(kind="RealDictionary", name=n) if n ==
                dname => Some("SchemaError::DuplicateName(RealDictionary)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "duplicate_event_source_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ename = "tb" + tag + "dup_es"
        let es1 = @axiom.EventSource::new(
          ename, @axiom.interaction_event_entity_name,
        )
        let es2 = @axiom.EventSource::new(
          ename, @axiom.interaction_event_entity_name,
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_event_sources=[es1, es2]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(kind="EventSource", name=n) if n ==
                ename => Some("SchemaError::DuplicateName(EventSource)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "duplicate_interaction_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let iname = "tb" + tag + "dup_inter"
        let i1 = mk_simple_interaction(iname)
        let i2 = mk_simple_interaction(iname)
        expect_schema_error(
          () => build_schema_with(sur, extra_interactions=[i1, i2]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(kind="Interaction", name=n) if n ==
                iname => Some("SchemaError::DuplicateName(Interaction)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 3: Filtered / Merged entity & relation taboos (6 cells) -----
    {
      name: "merged_entity_same_name_different_type",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let x = mk_sample_entity("Tb" + tag + "Mx", extra_props=[
          @axiom.Property::int("shade"),
        ])
        let y = mk_sample_entity("Tb" + tag + "My", extra_props=[
          @axiom.Property::string("shade"),
        ])
        let m = @axiom.Entity::merged("Tb" + tag + "Mm", input_entities=[
          x.name,
          y.name,
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[x, y, m]),
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(
                kind="MergedEntity",
                ..
              ) =>
                Some("SchemaError::ConflictingDeclaration(MergedEntity.type)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "merged_entity_two_top_level_trees",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let shared = mk_sample_entity("Tb" + tag + "MShared")
        let other1 = mk_sample_entity("Tb" + tag + "MO1")
        let other2 = mk_sample_entity("Tb" + tag + "MO2")
        let top1 = @axiom.Entity::merged("Tb" + tag + "MTop1", input_entities=[
          shared.name,
          other1.name,
        ])
        let top2 = @axiom.Entity::merged("Tb" + tag + "MTop2", input_entities=[
          shared.name,
          other2.name,
        ])
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[
              shared, other1, other2, top1, top2,
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(
                kind="MergedEntity",
                ..
              ) =>
                Some("SchemaError::ConflictingDeclaration(MergedEntity.trees)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "filtered_entity_undeclared_predicate_prop",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let base = mk_sample_entity("Tb" + tag + "Fb")
        let filt = @axiom.Entity::filtered(
          "Tb" + tag + "Ff",
          base_entity=base.name,
          match_exp=@axiom.BoolExp::atom(
            "nonexistent_col",
            @axiom.MatchOp::Eq(Json::string("hot")),
          ),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[base, filt]),
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="FilteredEntity",
                ref_kind="Property",
                ..
              ) =>
                Some("SchemaError::UnknownReference(FilteredEntity.Property)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "filtered_relation_undeclared_predicate_prop",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "FrA")
        let b = mk_sample_entity("Tb" + tag + "FrB")
        let base_rel = @axiom.Relation::new(
          name=Some("Tb" + tag + "FrBase"),
          source=a.name,
          source_property="bs",
          target=b.name,
          target_property="as_",
          cardinality=@axiom.Cardinality::ManyToMany,
          properties=[@axiom.Property::int("rank")],
        )
        let filt_rel = @axiom.Relation::filtered(
          name="Tb" + tag + "FrSub",
          base_relation=base_rel.name,
          source=a.name,
          source_property="sub_bs",
          target=b.name,
          target_property="sub_as",
          cardinality=@axiom.Cardinality::ManyToMany,
          match_exp=@axiom.BoolExp::atom(
            "ghost_rel_prop",
            @axiom.MatchOp::Gt(Json::number(1.0)),
          ),
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[a, b], extra_relations=[
              base_rel, filt_rel,
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="FilteredRelation",
                ref_kind="Property",
                ..
              ) =>
                Some("SchemaError::UnknownReference(FilteredRelation.Property)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "filtered_entity_derivation_cycle",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a_name = "Tb" + tag + "FcA"
        let b_name = "Tb" + tag + "FcB"
        let fa = @axiom.Entity::filtered(
          a_name,
          base_entity=b_name,
          match_exp=@axiom.BoolExp::True,
        )
        let fb = @axiom.Entity::filtered(
          b_name,
          base_entity=a_name,
          match_exp=@axiom.BoolExp::True,
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[fa, fb]),
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(
                kind="FilteredEntity",
                ..
              ) => Some("SchemaError::ConflictingDeclaration(FilteredEntity)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "filtered_relation_derivation_cycle",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let u = mk_sample_entity("Tb" + tag + "FrcU")
        let r1_name = "Tb" + tag + "FrcR1"
        let r2_name = "Tb" + tag + "FrcR2"
        let r1 = @axiom.Relation::filtered(
          name=r1_name,
          base_relation=r2_name,
          source=u.name,
          source_property="r1_s",
          target=u.name,
          target_property="r1_t",
          cardinality=@axiom.Cardinality::ManyToMany,
          match_exp=@axiom.BoolExp::True,
        )
        let r2 = @axiom.Relation::filtered(
          name=r2_name,
          base_relation=r1_name,
          source=u.name,
          source_property="r2_s",
          target=u.name,
          target_property="r2_t",
          cardinality=@axiom.Cardinality::ManyToMany,
          match_exp=@axiom.BoolExp::True,
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[u], extra_relations=[r1, r2])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(
                kind="FilteredRelation",
                ..
              ) => Some("SchemaError::ConflictingDeclaration(FilteredRelation)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 4: Entity.identity complete taboo suite (10 cells) -----
    {
      name: "identity_unknown_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdUnk",
          properties=[@axiom.Property::string("ns")],
          identity=Some(@axiom.EntityIdentity::new("by_key", ["missing"])),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::UnknownReference(
              owner_kind="EntityIdentity",
              ref_kind="Property",
              ref_name="missing",
              ..
            ) => Some("SchemaError::UnknownReference(EntityIdentity.Property)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_non_scalar_json_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdJson",
          properties=[@axiom.Property::json("meta")],
          identity=Some(@axiom.EntityIdentity::new("by_meta", ["meta"])),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentity(..) =>
              Some("SchemaError::InvalidIdentity(non-scalar)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_collection_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdColl",
          properties=[
            @axiom.Property::new(
              "tags",
              @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
              collection=true,
            ),
          ],
          identity=Some(@axiom.EntityIdentity::new("by_tags", ["tags"])),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentity(..) =>
              Some("SchemaError::InvalidIdentity(collection)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_computed_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let other = mk_sample_entity("Tb" + tag + "IdCompSrc")
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdComp",
          properties=[
            @axiom.Property::int(
              "cnt",
              computation=Some(
                @axiom.ComputationSpec::Count(
                  @axiom.CountSpec::new(record_name=other.name),
                ),
              ),
            ),
          ],
          identity=Some(@axiom.EntityIdentity::new("by_cnt", ["cnt"])),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[other, e]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentity(..) =>
                Some("SchemaError::InvalidIdentity(computed)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "identity_property_with_default_value",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdDef",
          properties=[
            @axiom.Property::string(
              "ns",
              default_value=Some(
                @axiom.DefaultValueSpec::Literal(Json::string("default")),
              ),
            ),
          ],
          identity=Some(@axiom.EntityIdentity::new("by_ns", ["ns"])),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentity(..) =>
              Some("SchemaError::InvalidIdentity(default_value)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_invalid_identifier",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdBadName",
          properties=[@axiom.Property::string("ns")],
          identity=Some(@axiom.EntityIdentity::new("by-key", ["ns"])),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentifier(
              kind="EntityIdentity",
              name="by-key",
              ..
            ) => Some("SchemaError::InvalidIdentifier(EntityIdentity)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_on_filtered_entity",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let base = mk_sample_entity("Tb" + tag + "IdFb")
        let filt = @axiom.Entity::new(
          "Tb" + tag + "IdFf",
          properties=[@axiom.Property::string("label")],
          identity=Some(@axiom.EntityIdentity::new("by_label", ["label"])),
          filtered=Some(
            @axiom.FilteredEntitySpec::new(
              base_entity=base.name,
              match_exp=@axiom.BoolExp::atom(
                "label",
                @axiom.MatchOp::Eq(Json::string("x")),
              ),
            ),
          ),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[base, filt]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentity(..) =>
                Some("SchemaError::InvalidIdentity(filtered)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "identity_on_merged_entity",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "IdMa")
        let b = mk_sample_entity("Tb" + tag + "IdMb")
        let merged = @axiom.Entity::new(
          "Tb" + tag + "IdMm",
          properties=[@axiom.Property::string("label")],
          identity=Some(@axiom.EntityIdentity::new("by_label", ["label"])),
          merged=Some(
            @axiom.MergedEntitySpec::new(input_entities=[a.name, b.name]),
          ),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[a, b, merged]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentity(..) =>
                Some("SchemaError::InvalidIdentity(merged)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "identity_conflicts_unconditional_unique_constraint",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        // Reversed column order ["b", "a"] vs ["a", "b"] must still collide
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdUq",
          properties=[
            @axiom.Property::string("a"),
            @axiom.Property::string("b"),
          ],
          identity=Some(@axiom.EntityIdentity::new("by_ab", ["a", "b"])),
          constraints=[@axiom.UniqueConstraint::new("uq_ba", ["b", "a"])],
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidIdentity(..) =>
              Some("SchemaError::InvalidIdentity(same-set-unique)")
            _ => None
          }
        })
      }),
    },
    {
      name: "identity_entity_as_merged_input",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let tok = @axiom.Entity::new(
          "Tb" + tag + "IdTok",
          properties=[@axiom.Property::string("k")],
          identity=Some(@axiom.EntityIdentity::new("by_k", ["k"])),
        )
        // Route through a FilteredEntity to verify transitive physical-table sharing rejection
        let tok_filt = @axiom.Entity::filtered(
          "Tb" + tag + "IdTokFilt",
          base_entity=tok.name,
          match_exp=@axiom.BoolExp::atom("k", @axiom.MatchOp::IsNotNull),
        )
        let plain = @axiom.Entity::new("Tb" + tag + "IdPlain", properties=[
          @axiom.Property::string("k"),
        ])
        let merged = @axiom.Entity::merged("Tb" + tag + "IdSharedMerged", input_entities=[
          tok_filt.name,
          plain.name,
        ])
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[tok, tok_filt, plain, merged])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIdentity(..) =>
                Some("SchemaError::InvalidIdentity(merged-input)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 5: Computation ownership, StateMachine, Transform & dependency graph (9 cells) -----
    {
      name: "conflicting_property_computation_and_default",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "CdSrc")
        let host = @axiom.Entity::new("Tb" + tag + "CdHost", properties=[
          @axiom.Property::int(
            "n",
            default_value=Some(
              @axiom.DefaultValueSpec::Literal(Json::number(0.0)),
            ),
            computation=Some(
              @axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(record_name=src.name),
              ),
            ),
          ),
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[src, host]),
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingDeclaration(kind="Property", ..) =>
                Some("SchemaError::ConflictingDeclaration(Property)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "state_machine_unknown_initial_state",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "SmInit", properties=[
          @axiom.Property::string(
            "phase",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[@axiom.StateNodeSpec::new("s0")],
                  initial_state="missing_state",
                  transfers=[],
                ),
              ),
            ),
          ),
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[host]),
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(ref_kind="StateNode", ..) =>
                Some("SchemaError::UnknownReference(StateNode)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "state_machine_trigger_keys_on_create",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let hname = "Tb" + tag + "SmKc"
        let host = mk_sample_entity(hname, extra_props=[
          @axiom.Property::string(
            "flag",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[
                    @axiom.StateNodeSpec::new("s0"),
                    @axiom.StateNodeSpec::new("s1"),
                  ],
                  initial_state="s0",
                  transfers=[
                    @axiom.StateTransferSpec::new(
                      current="s0",
                      next="s1",
                      trigger_record=hname,
                      target_id_path="id",
                      trigger_mutation=@axiom.MutationEventKind::Create,
                      trigger_keys=["label"],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[host]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some(
                  "SchemaError::InvalidComputation(StateMachine.keys-create)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "state_machine_trigger_keys_unknown_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let hname = "Tb" + tag + "SmKu"
        let host = mk_sample_entity(hname, extra_props=[
          @axiom.Property::string(
            "flag",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[
                    @axiom.StateNodeSpec::new("s0"),
                    @axiom.StateNodeSpec::new("s1"),
                  ],
                  initial_state="s0",
                  transfers=[
                    @axiom.StateTransferSpec::new(
                      current="s0",
                      next="s1",
                      trigger_record=hname,
                      target_id_path="id",
                      trigger_mutation=@axiom.MutationEventKind::Update,
                      trigger_keys=["labell_typo"],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[host]),
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="StateTransfer",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(StateTransfer.Property)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "transform_event_dep_keys_non_update",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "TfKc")
        let derived = @axiom.Entity::new(
          "Tb" + tag + "TfKcd",
          properties=[@axiom.Property::string("note")],
          computation=Some(
            @axiom.ComputationSpec::Transform({
              track: @axiom.TransformTrack::EventTrack(event_deps=[
                @axiom.EventDepSpec::new(
                  "dep",
                  src.name,
                  mutation_type=@axiom.MutationEventKind::Delete,
                  keys=["label"],
                ),
              ]),
              callback_name: "on_dep",
              async_config: None,
            }),
          ),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[src, derived]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some("SchemaError::InvalidComputation(Transform.keys-delete)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "transform_event_dep_keys_unknown_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "TfKy")
        let derived = @axiom.Entity::new(
          "Tb" + tag + "TfKyd",
          properties=[@axiom.Property::string("note")],
          computation=Some(
            @axiom.ComputationSpec::Transform({
              track: @axiom.TransformTrack::EventTrack(event_deps=[
                @axiom.EventDepSpec::new(
                  "dep",
                  src.name,
                  mutation_type=@axiom.MutationEventKind::Update,
                  keys=["missing_field"],
                ),
              ]),
              callback_name: "on_dep",
              async_config: None,
            }),
          ),
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[src, derived]),
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="EventDepSpec",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(EventDepSpec.Property)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "dangling_computation_dependency",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "Dang", properties=[
          @axiom.Property::int(
            "bad_count",
            computation=Some(
              @axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(record_name="NonExistentTargetEntity"),
              ),
            ),
          ),
        ])
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[host]),
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                ref_name="NonExistentTargetEntity",
                ..
              ) => Some("SchemaError::UnknownReference(DanglingComputationDep)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cyclic_computation_dependency",
      phase: "build",
      run: TabooRunner::Async(async fn(sur, _rng, tag) {
        let post_name = "Tb" + tag + "CycPost"
        let appr_name = "Tb" + tag + "CycAppr"
        let status_sm = @axiom.ComputationSpec::StateMachine(
          @axiom.StateMachineSpec::new(
            states=[
              @axiom.StateNodeSpec::new("draft"),
              @axiom.StateNodeSpec::new("approved"),
            ],
            initial_state="draft",
            transfers=[
              @axiom.StateTransferSpec::new(
                current="draft",
                next="approved",
                trigger_record=post_name,
                target_id_path="id",
                trigger_mutation=@axiom.MutationEventKind::Update,
                trigger_keys=["approval_count"],
                trigger_match=Some(
                  @axiom.BoolExp::atom(
                    "approval_count",
                    @axiom.MatchOp::Gte(Json::number(2.0)),
                  ),
                ),
              ),
            ],
          ),
        )
        let cyclic_cnt = @axiom.ComputationSpec::Count(
          @axiom.CountSpec::new(
            record_name=appr_name,
            property_name=Some("approvals"),
            match_exp=Some(
              @axiom.BoolExp::atom(
                "post.status",
                @axiom.MatchOp::Eq(Json::string("approved")),
              ),
            ),
          ),
        )
        let post = @axiom.Entity::new(post_name, properties=[
          @axiom.Property::string("title"),
          @axiom.Property::string("status", computation=Some(status_sm)),
          @axiom.Property::int("approval_count", computation=Some(cyclic_cnt)),
        ])
        let appr = @axiom.Entity::new(appr_name, properties=[
          @axiom.Property::string("reviewer"),
        ])
        let rel = @axiom.Relation::new(
          name=Some("Tb" + tag + "CycRel"),
          source=post_name,
          source_property="approvals",
          target=appr_name,
          target_property="post",
          cardinality=@axiom.Cardinality::OneToMany,
        )
        let schema = build_schema_with(sur, extra_entities=[post, appr], extra_relations=[
          rel,
        ]) catch {
          err => return TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        let reg = @axiom.builtin_computation_registry(schema)
        let ctrl = @axiom.Controller::new(schema, db, registry=reg)
        let outcome = try {
          let _ = ctrl.build_source_map()
          TabooOutcome::SilentlyAccepted
        } catch {
          @axiom.RuntimeError::CyclicComputationDependency(_) =>
            TabooOutcome::RejectedExpected(
              "RuntimeError::CyclicComputationDependency",
            )
          err => TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        outcome
      }),
    },
    {
      name: "state_machine_ambiguous_runtime_transition",
      phase: "firstUse",
      run: TabooRunner::Async(async fn(sur, _rng, tag) {
        let hname = "Tb" + tag + "AmHost"
        let host = mk_sample_entity(hname, extra_props=[
          @axiom.Property::string(
            "flag",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[
                    @axiom.StateNodeSpec::new("s0"),
                    @axiom.StateNodeSpec::new("s1"),
                    @axiom.StateNodeSpec::new("s2"),
                  ],
                  initial_state="s0",
                  transfers=[
                    @axiom.StateTransferSpec::new(
                      current="s0",
                      next="s1",
                      trigger_record=hname,
                      target_id_path="id",
                      trigger_mutation=@axiom.MutationEventKind::Update,
                      trigger_keys=["label"],
                    ),
                    @axiom.StateTransferSpec::new(
                      current="s0",
                      next="s2",
                      trigger_record=hname,
                      target_id_path="id",
                      trigger_mutation=@axiom.MutationEventKind::Update,
                      trigger_keys=["label"],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ])
        let schema = build_schema_with(sur, extra_entities=[host]) catch {
          err => return TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        let reg = @axiom.builtin_computation_registry(schema)
        let ctrl = @axiom.Controller::new(schema, db, registry=reg)
        let outcome = try {
          ctrl.setup()
          let row = ctrl.create_fact(
            hname,
            Map([
              ("label", @axiom.SqlValue::Text("a")),
              ("score", @axiom.SqlValue::Int(1L)),
            ]),
          )
          let rid = row.id().unwrap()
          let _ = ctrl.update_fact(
            hname,
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
            Map([("label", @axiom.SqlValue::Text("b"))]),
          )
          TabooOutcome::SilentlyAccepted
        } catch {
          @axiom.RuntimeError::ComputationFailed(message~, ..) =>
            if message.contains("ambiguous") {
              TabooOutcome::RejectedExpected(
                "RuntimeError::ComputationFailed(ambiguous)",
              )
            } else {
              TabooOutcome::RejectedUnexpected(
                "ComputationFailed without 'ambiguous': " + message,
              )
            }
          err => TabooOutcome::RejectedUnexpected(@debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        outcome
      }),
    },
    // ----- Category 6: Activity workflow graph taboos (6 cells) -----
    {
      name: "activity_empty_group",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let head = mk_simple_interaction("tb" + tag + "head")
        let empty_group = @axiom.ActivityGroup::every("tb" + tag + "eg", [])
        let act = @axiom.Activity::new(
          "tb" + tag + "empty_act",
          interactions=[head],
          groups=[empty_group],
          transfers=[
            @axiom.Transfer::new(
              "t_empty",
              source=head.name,
              target=empty_group.name,
            ),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::EmptyGroup(..) =>
              Some("ActivityError::EmptyGroup")
            _ => None
          }
        })
      }),
    },
    {
      name: "activity_cross_level_transfer",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let head = mk_simple_interaction("tb" + tag + "chead")
        let a1 = mk_simple_interaction("tb" + tag + "ca1")
        let b1 = mk_simple_interaction("tb" + tag + "cb1")
        let grp = @axiom.ActivityGroup::any("tb" + tag + "cgrp", [
          @axiom.Activity::new("tb" + tag + "cbrA", interactions=[a1]),
          @axiom.Activity::new("tb" + tag + "cbrB", interactions=[b1]),
        ])
        let act = @axiom.Activity::new(
          "tb" + tag + "cross_act",
          interactions=[head],
          groups=[grp],
          transfers=[
            @axiom.Transfer::new("t1", source=head.name, target=grp.name),
            @axiom.Transfer::new("t2", source=a1.name, target=b1.name),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::CrossLevelTransfer(..) =>
              Some("ActivityError::CrossLevelTransfer")
            _ => None
          }
        })
      }),
    },
    {
      name: "activity_duplicate_interaction",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let one = mk_simple_interaction("tb" + tag + "dup1")
        let other = mk_simple_interaction("tb" + tag + "dup2")
        let act = @axiom.Activity::new(
          "tb" + tag + "dup_act",
          interactions=[one, other, one],
          transfers=[
            @axiom.Transfer::new("t_dup", source=one.name, target=other.name),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::DuplicateInteractionName(..) =>
              Some("ActivityError::DuplicateInteractionName")
            _ => None
          }
        })
      }),
    },
    {
      name: "activity_multiple_outgoing_transfers",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let a = mk_simple_interaction("tb" + tag + "m1")
        let b = mk_simple_interaction("tb" + tag + "m2")
        let c = mk_simple_interaction("tb" + tag + "m3")
        let act = @axiom.Activity::new(
          "tb" + tag + "multi_act",
          interactions=[a, b, c],
          transfers=[
            @axiom.Transfer::new("t1", source=a.name, target=b.name),
            @axiom.Transfer::new("t2", source=a.name, target=c.name),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::MultipleOutgoingTransfers(..) =>
              Some("ActivityError::MultipleOutgoingTransfers")
            _ => None
          }
        })
      }),
    },
    {
      name: "activity_cyclic_graph",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let a = mk_simple_interaction("tb" + tag + "cy1")
        let b = mk_simple_interaction("tb" + tag + "cy2")
        let act = @axiom.Activity::new(
          "tb" + tag + "cyc_act",
          interactions=[a, b],
          transfers=[
            @axiom.Transfer::new("t1", source=a.name, target=b.name),
            @axiom.Transfer::new("t2", source=b.name, target=a.name),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::CyclicGraph(..) =>
              Some("ActivityError::CyclicGraph")
            _ => None
          }
        })
      }),
    },
    {
      name: "activity_invalid_gateway",
      phase: "construct",
      run: TabooRunner::Sync(fn(_sur, _rng, tag) {
        let a = mk_simple_interaction("tb" + tag + "gw1")
        let b = mk_simple_interaction("tb" + tag + "gw2")
        let bad_gw = @axiom.Gateway::unconfigured("tb" + tag + "bad_gw")
        let act = @axiom.Activity::new(
          "tb" + tag + "gw_act",
          interactions=[a, b],
          gateways=[bad_gw],
          transfers=[
            @axiom.Transfer::new("t1", source=a.name, target=bad_gw.name),
            @axiom.Transfer::new("t2", source=bad_gw.name, target=b.name),
          ],
        )
        expect_activity_error(() => @axiom.ActivityManager::new([act]), fn(
          err,
        ) {
          match err {
            @axiom.ActivityError::InvalidGateway(..) =>
              Some("ActivityError::InvalidGateway")
            _ => None
          }
        })
      }),
    },
  ]
}

///|
fn registered_legal_twin_cells() -> Array[LegalTwinCell] {
  [
    // 1. Merged inputs with same-name SAME-type property work end-to-end
    {
      name: "legal_twin_merged_same_name_same_type",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let x = mk_sample_entity("Lg" + tag + "Mx", extra_props=[
          @axiom.Property::string("shade"),
        ])
        let y = mk_sample_entity("Lg" + tag + "My", extra_props=[
          @axiom.Property::string("shade"),
        ])
        let m = @axiom.Entity::merged("Lg" + tag + "Mm", input_entities=[
          x.name,
          y.name,
        ])
        let schema = build_schema_with(sur, extra_entities=[x, y, m]) catch {
          err => return Err("Schema::new failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let _ = ctrl.create_fact(
            x.name,
            Map([
              ("label", @axiom.SqlValue::Text("x")),
              ("score", @axiom.SqlValue::Int(10L)),
              ("shade", @axiom.SqlValue::Text("dark")),
            ]),
          )
          let _ = ctrl.create_fact(
            y.name,
            Map([
              ("label", @axiom.SqlValue::Text("y")),
              ("score", @axiom.SqlValue::Int(20L)),
              ("shade", @axiom.SqlValue::Text("light")),
            ]),
          )
          let rows = ctrl.find_records(m.name)
          if rows.length() != 2 {
            Err("expected 2 merged rows, got " + rows.length().to_string())
          } else {
            let mut saw_dark = false
            let mut saw_light = false
            for r in rows {
              match r.get("shade") {
                Some(@axiom.SqlValue::Text("dark")) => saw_dark = true
                Some(@axiom.SqlValue::Text("light")) => saw_light = true
                _ => ()
              }
            }
            if saw_dark && saw_light {
              Ok(())
            } else {
              Err("merged rows missing expected 'dark'/'light' shade values")
            }
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
    // 2. StateMachine Update trigger with legal trigger_keys fires end-to-end
    {
      name: "legal_twin_state_machine_update_trigger_keys",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let hname = "Lg" + tag + "SmHost"
        let host = mk_sample_entity(hname, extra_props=[
          @axiom.Property::string(
            "flag",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[
                    @axiom.StateNodeSpec::new("s0"),
                    @axiom.StateNodeSpec::new("s1"),
                  ],
                  initial_state="s0",
                  transfers=[
                    @axiom.StateTransferSpec::new(
                      current="s0",
                      next="s1",
                      trigger_record=hname,
                      target_id_path="id",
                      trigger_mutation=@axiom.MutationEventKind::Update,
                      trigger_keys=["label"],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ])
        let schema = build_schema_with(sur, extra_entities=[host]) catch {
          err => return Err("Schema::new failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let created = ctrl.create_fact(
            hname,
            Map([
              ("label", @axiom.SqlValue::Text("a")),
              ("score", @axiom.SqlValue::Int(1L)),
            ]),
          )
          let rid = created.id().unwrap()
          // Updating an unrelated key (`score`) must NOT fire transition
          let _ = ctrl.update_fact(
            hname,
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
            Map([("score", @axiom.SqlValue::Int(2L))]),
          )
          let mid = ctrl
            .find_one(
              hname,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
            )
            .unwrap()
          if mid.get("flag") != Some(@axiom.SqlValue::Text("s0")) {
            Err("unrelated key update unexpectedly changed state")
          } else {
            // Updating `label` MUST fire transition s0 -> s1
            let _ = ctrl.update_fact(
              hname,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
              Map([("label", @axiom.SqlValue::Text("b"))]),
            )
            let after = ctrl
              .find_one(
                hname,
                @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
              )
              .unwrap()
            if after.get("flag") == Some(@axiom.SqlValue::Text("s1")) {
              Ok(())
            } else {
              Err("expected state 's1' after updating trigger_key 'label'")
            }
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
    // 3. Well-formed Activity with group builds and dispatches end-to-end
    {
      name: "legal_twin_activity_with_group_dispatch",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let head = mk_simple_interaction("lg" + tag + "head")
        let a1 = mk_simple_interaction("lg" + tag + "a1")
        let b1 = mk_simple_interaction("lg" + tag + "b1")
        let grp = @axiom.ActivityGroup::any("lg" + tag + "grp", [
          @axiom.Activity::new("lg" + tag + "brA", interactions=[a1]),
          @axiom.Activity::new("lg" + tag + "brB", interactions=[b1]),
        ])
        let act_name = "lg" + tag + "act"
        let act = @axiom.Activity::new(
          act_name,
          interactions=[head],
          groups=[grp],
          transfers=[
            @axiom.Transfer::new("t", source=head.name, target=grp.name),
          ],
        )
        let mgr = @axiom.ActivityManager::new([act]) catch {
          err =>
            return Err("ActivityManager::new failed: " + @debug.to_string(err))
        }
        let schema = mgr.build_schema(
          entities=sur.entities,
          relations=sur.relations,
          dictionaries=sur.dictionaries,
          event_sources=sur.event_sources,
          interactions=sur.interactions,
        ) catch {
          err => return Err("build_schema failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        mgr.bind_controller(ctrl)
        mgr.register_step_action(act_name, head.name, fn(_w, _i, _a) { () })
        mgr.register_step_action(act_name, a1.name, fn(_w, _i, _a) { () })
        mgr.register_step_action(act_name, b1.name, fn(_w, _i, _a) { () })
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let r1 = mgr.dispatch(
            ctrl,
            act_name,
            head.name,
            @axiom.InteractionContext::new(),
          )
          let mut act_id = ""
          for m in r1.mutations {
            if m.record_name == @axiom.activity_entity_name {
              act_id = m.record_id
              break
            }
          }
          if act_id.length() == 0 {
            Err("activity dispatch did not emit _Activity_ record")
          } else {
            let _ = mgr.dispatch(
              ctrl,
              act_name,
              a1.name,
              @axiom.InteractionContext::new(),
              activity_id=Some(act_id),
            )
            let (st, _ver) = mgr.get_state(ctrl, act_name, act_id) catch {
              err => return Err("get_state failed: " + @debug.to_string(err))
            }
            if st.is_completed() {
              Ok(())
            } else {
              Err("expected activity to complete after any-group branch")
            }
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
    // 4. Entity.identity + separate UniqueConstraint + partial UniqueConstraint
    {
      name: "legal_twin_entity_identity_and_separate_unique_constraint",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let ename = "Lg" + tag + "IdTok"
        let tok = @axiom.Entity::new(
          ename,
          properties=[
            @axiom.Property::string("ns"),
            @axiom.Property::string("k"),
            @axiom.Property::string("alias"),
            @axiom.Property::string("payload"),
          ],
          identity=Some(@axiom.EntityIdentity::new("by_ns_k", ["ns", "k"])),
          constraints=[
            @axiom.UniqueConstraint::new("uq_alias", ["alias"]),
            @axiom.UniqueConstraint::new(
              "uq_partial_ns_k",
              ["ns", "k"],
              where_clause=Some(
                @axiom.BoolExp::atom(
                  "payload",
                  @axiom.MatchOp::Ne(Json::string("archived")),
                ),
              ),
            ),
          ],
        )
        let schema = build_schema_with(sur, extra_entities=[tok]) catch {
          err => return Err("Schema::new failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let first = ctrl.create_fact(
            ename,
            Map([
              ("ns", @axiom.SqlValue::Text("prod")),
              ("k", @axiom.SqlValue::Text("one")),
              ("alias", @axiom.SqlValue::Text("a1")),
              ("payload", @axiom.SqlValue::Text("kept")),
            ]),
          )
          // Duplicate natural key converges to original record id & payload
          let second = ctrl.create_fact(
            ename,
            Map([
              ("ns", @axiom.SqlValue::Text("prod")),
              ("k", @axiom.SqlValue::Text("one")),
              ("alias", @axiom.SqlValue::Text("a2")),
              ("payload", @axiom.SqlValue::Text("discarded")),
            ]),
          )
          if second.id() != first.id() ||
            second.get("payload") != Some(@axiom.SqlValue::Text("kept")) {
            Err("Entity.identity duplicate did not converge to first record")
          } else {
            // Distinct identity key violating separate UniqueConstraint on `alias` MUST raise typed violation
            let mut saw_uq = false
            try {
              let _ = ctrl.create_fact(
                ename,
                Map([
                  ("ns", @axiom.SqlValue::Text("prod")),
                  ("k", @axiom.SqlValue::Text("two")),
                  ("alias", @axiom.SqlValue::Text("a1")),
                  ("payload", @axiom.SqlValue::Text("other")),
                ]),
              )
            } catch {
              @axiom.RuntimeError::Storage(
                @axiom.StorageError::UniqueConstraintViolation(..),
              ) => saw_uq = true
              _ => ()
            }
            if saw_uq {
              Ok(())
            } else {
              Err("separate UniqueConstraint did not reject duplicate alias")
            }
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
    // 5. Two-level FilteredEntity cascade updates membership end-to-end
    {
      name: "legal_twin_filtered_entity_cascade",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let base = mk_sample_entity("Lg" + tag + "Item")
        let active = @axiom.Entity::filtered(
          "Lg" + tag + "ActiveItem",
          base_entity=base.name,
          match_exp=@axiom.BoolExp::atom(
            "score",
            @axiom.MatchOp::Gte(Json::number(50.0)),
          ),
        )
        let vip_active = @axiom.Entity::filtered(
          "Lg" + tag + "VipActiveItem",
          base_entity=active.name,
          match_exp=@axiom.BoolExp::atom(
            "label",
            @axiom.MatchOp::Eq(Json::string("vip")),
          ),
        )
        let schema = build_schema_with(sur, extra_entities=[
          base, active, vip_active,
        ]) catch {
          err => return Err("Schema::new failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let _ = ctrl.create_fact(
            base.name,
            Map([
              ("label", @axiom.SqlValue::Text("vip")),
              ("score", @axiom.SqlValue::Int(10L)),
            ]),
          )
          let r2 = ctrl.create_fact(
            base.name,
            Map([
              ("label", @axiom.SqlValue::Text("reg")),
              ("score", @axiom.SqlValue::Int(80L)),
            ]),
          )
          let _ = ctrl.create_fact(
            base.name,
            Map([
              ("label", @axiom.SqlValue::Text("vip")),
              ("score", @axiom.SqlValue::Int(95L)),
            ]),
          )
          let act_rows = ctrl.find_records(active.name)
          let vip_rows1 = ctrl.find_records(vip_active.name)
          if act_rows.length() != 2 || vip_rows1.length() != 1 {
            Err("unexpected initial filtered cascade counts")
          } else {
            let _ = ctrl.update_fact(
              base.name,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(r2.id().unwrap())),
              Map([("label", @axiom.SqlValue::Text("vip"))]),
            )
            let vip_rows2 = ctrl.find_records(vip_active.name)
            if vip_rows2.length() == 2 {
              Ok(())
            } else {
              Err("cascaded FilteredEntity did not reflect base update")
            }
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
    // 6. Multi-level acyclic computations (Count + Summation + StateMachine + global RealDictionary)
    {
      name: "legal_twin_multi_level_acyclic_computations",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let parent_name = "Lg" + tag + "Parent"
        let child_name = "Lg" + tag + "Child"
        let rel_name = "Lg" + tag + "PChildren"
        let dict_name = "lg" + tag + "total_parents"
        let status_sm = @axiom.ComputationSpec::StateMachine(
          @axiom.StateMachineSpec::new(
            states=[
              @axiom.StateNodeSpec::new("pending"),
              @axiom.StateNodeSpec::new("ready"),
            ],
            initial_state="pending",
            transfers=[
              @axiom.StateTransferSpec::new(
                current="pending",
                next="ready",
                trigger_record=parent_name,
                target_id_path="id",
                trigger_mutation=@axiom.MutationEventKind::Update,
                trigger_keys=["child_count"],
                trigger_match=Some(
                  @axiom.BoolExp::atom(
                    "child_count",
                    @axiom.MatchOp::Gte(Json::number(2.0)),
                  ),
                ),
              ),
            ],
          ),
        )
        let parent = @axiom.Entity::new(parent_name, properties=[
          @axiom.Property::string("title"),
          @axiom.Property::int(
            "child_count",
            computation=Some(
              @axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(
                  record_name=child_name,
                  property_name=Some("children"),
                ),
              ),
            ),
          ),
          @axiom.Property::float(
            "total_score",
            computation=Some(
              @axiom.ComputationSpec::Summation({
                record_name: child_name,
                property_name: Some("children"),
                value_field: "score",
                match_exp: None,
                attribute_query: [],
                callback_name: None,
              }),
            ),
          ),
          @axiom.Property::string("status", computation=Some(status_sm)),
        ])
        let child = @axiom.Entity::new(child_name, properties=[
          @axiom.Property::int("score"),
        ])
        let rel = @axiom.Relation::new(
          name=Some(rel_name),
          source=parent_name,
          source_property="children",
          target=child_name,
          target_property="parent",
          cardinality=@axiom.Cardinality::OneToMany,
        )
        let dict = @axiom.RealDictionary::new(
          dict_name,
          @axiom.ScalarType::Int,
          computation=Some(
            @axiom.ComputationSpec::Count(
              @axiom.CountSpec::new(record_name=parent_name),
            ),
          ),
        )
        let add_inter = @axiom.Interaction::new(
          name="lg" + tag + "addChild",
          action=@axiom.Action::new("addChild", kind=@axiom.ActionKind::Create),
        )
        let schema = build_schema_with(
          sur,
          extra_entities=[parent, child],
          extra_relations=[rel],
          extra_dictionaries=[dict],
          extra_interactions=[add_inter],
        ) catch {
          err => return Err("Schema::new failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        ctrl.register_action(add_inter.name, async fn(wctx, ictx) {
          let pid = ictx.payload.get("pid").unwrap().as_text().unwrap()
          let sc = ictx.payload.get("score").unwrap().as_int().unwrap()
          let c = wctx.create_fact(
            child_name,
            Map([("score", @axiom.SqlValue::Int(sc))]),
          )
          let _ = wctx.create_relation(rel_name, pid, c.id().unwrap())
        })
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let p = ctrl.create_fact(
            parent_name,
            Map([("title", @axiom.SqlValue::Text("root"))]),
          )
          let pid = p.id().unwrap()
          let _ = ctrl.dispatch(
            add_inter.name,
            @axiom.InteractionContext::new(
              payload=Map([
                ("pid", @axiom.SqlValue::Text(pid)),
                ("score", @axiom.SqlValue::Int(15L)),
              ]),
            ),
          )
          let _ = ctrl.dispatch(
            add_inter.name,
            @axiom.InteractionContext::new(
              payload=Map([
                ("pid", @axiom.SqlValue::Text(pid)),
                ("score", @axiom.SqlValue::Int(25L)),
              ]),
            ),
          )
          let p_after = ctrl
            .find_one(
              parent_name,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(pid)),
            )
            .unwrap()
          let gcnt = ctrl.get_global_value(dict_name)
          if p_after.get("child_count") != Some(@axiom.SqlValue::Int(2L)) {
            Err("expected child_count=2")
          } else if p_after.get("total_score") !=
            Some(@axiom.SqlValue::Float(40.0)) {
            Err("expected total_score=40.0")
          } else if p_after.get("status") !=
            Some(@axiom.SqlValue::Text("ready")) {
            Err("expected multi-level StateMachine status='ready'")
          } else if gcnt != Some(@axiom.SqlValue::Int(1L)) {
            Err("expected global dictionary count=1")
          } else {
            Ok(())
          }
        } catch {
          err => Err("runtime error: " + @debug.to_string(err))
        }
        @axiom.close_driver(db) catch {
          _ => ()
        }
        res
      }),
    },
  ]
}

///|
async fn evaluate_taboo_cell(
  cell : TabooCell,
  sur : SurroundingSchema,
  rng : Mulberry32,
  tag : String,
  seed : Int32,
  fault : EvalFaultInjection,
) -> Result[Unit, CellEvalFailure] {
  let raw_outcome = match cell.run {
    TabooRunner::Sync(f) => f(sur, rng, tag)
    TabooRunner::Async(f) => f(sur, rng, tag)
  }
  let outcome = match fault {
    EvalFaultInjection::SwallowTabooGuard(target) if target == cell.name =>
      TabooOutcome::SilentlyAccepted
    EvalFaultInjection::WrongErrorFamily(target) if target == cell.name =>
      TabooOutcome::RejectedUnexpected(
        "InjectedWrongErrorFamily(not matching expected variant)",
      )
    _ => raw_outcome
  }
  match outcome {
    TabooOutcome::RejectedExpected(matched_tag) =>
      if matched_tag.length() > 0 {
        Ok(())
      } else {
        Err({
          cell_kind: "taboo",
          cell_name: cell.name,
          seed,
          detail: "taboo guard returned empty error variant tag",
        })
      }
    TabooOutcome::SilentlyAccepted =>
      Err({
        cell_kind: "taboo",
        cell_name: cell.name,
        seed,
        detail: "taboo guard failed to fire in phase '\{cell.phase}': declaration was silently accepted",
      })
    TabooOutcome::RejectedUnexpected(actual) =>
      Err({
        cell_kind: "taboo",
        cell_name: cell.name,
        seed,
        detail: "taboo guard raised unexpected error variant in phase '\{cell.phase}': \{actual}",
      })
  }
}

///|
async fn evaluate_legal_twin_cell(
  cell : LegalTwinCell,
  sur : SurroundingSchema,
  rng : Mulberry32,
  tag : String,
  seed : Int32,
  fault : EvalFaultInjection,
) -> Result[Unit, CellEvalFailure] {
  match fault {
    EvalFaultInjection::BreakLegalTwin(target) if target == cell.name =>
      return Err({
        cell_kind: "legal_twin",
        cell_name: cell.name,
        seed,
        detail: "injected over-tightened guard rejected valid legal twin",
      })
    _ => ()
  }
  let res = match cell.run {
    LegalTwinRunner::Sync(f) => f(sur, rng, tag)
    LegalTwinRunner::Async(f) => f(sur, rng, tag)
  }
  match res {
    Ok(_) => Ok(())
    Err(msg) =>
      Err({ cell_kind: "legal_twin", cell_name: cell.name, seed, detail: msg, })
  }
}

///|
async fn run_declaration_taboo_matrix(
  seeds_per_cell : Int32,
  fault~ : EvalFaultInjection = EvalFaultInjection::None,
  filter_cell~ : String? = None,
) -> MatrixEvalReport {
  let taboos = registered_taboo_cells()
  let twins = registered_legal_twin_cells()
  let mut total = 0
  let mut passed = 0
  let failures : Array[CellEvalFailure] = []

  for idx = 0; idx < taboos.length(); idx = idx + 1 {
    let cell = taboos[idx]
    match filter_cell {
      Some(want) if want != cell.name => continue
      _ => ()
    }
    for seed = 1; seed <= seeds_per_cell; seed = seed + 1 {
      total = total + 1
      let rng = Mulberry32::new(seed * 7919 + idx * 997)
      let prefix = "Ts" + seed.to_string() + "_" + idx.to_string() + "_"
      let sur = gen_surrounding_schema(rng, prefix)
      // Verify surrounding schema itself is valid before overlaying the taboo cell
      let sur_ok = try {
        let _ = build_schema_with(sur)
        true
      } catch {
        err => {
          failures.push({
            cell_kind: "surrounding",
            cell_name: cell.name,
            seed,
            detail: "surrounding schema generator produced invalid base schema: " +
            @debug.to_string(err),
          })
          false
        }
      }
      if !sur_ok {
        continue
      }
      let tag = seed.to_string() + "t" + idx.to_string()
      match evaluate_taboo_cell(cell, sur, rng, tag, seed, fault) {
        Ok(_) => passed = passed + 1
        Err(f) => failures.push(f)
      }
    }
  }

  for idx = 0; idx < twins.length(); idx = idx + 1 {
    let cell = twins[idx]
    match filter_cell {
      Some(want) if want != cell.name => continue
      _ => ()
    }
    for seed = 1; seed <= seeds_per_cell; seed = seed + 1 {
      total = total + 1
      let rng = Mulberry32::new(seed * 104729 + idx * 997)
      let prefix = "Ls" + seed.to_string() + "_" + idx.to_string() + "_"
      let sur = gen_surrounding_schema(rng, prefix)
      let sur_ok = try {
        let _ = build_schema_with(sur)
        true
      } catch {
        err => {
          failures.push({
            cell_kind: "surrounding",
            cell_name: cell.name,
            seed,
            detail: "surrounding schema generator produced invalid base schema: " +
            @debug.to_string(err),
          })
          false
        }
      }
      if !sur_ok {
        continue
      }
      let tag = seed.to_string() + "l" + idx.to_string()
      match evaluate_legal_twin_cell(cell, sur, rng, tag, seed, fault) {
        Ok(_) => passed = passed + 1
        Err(f) => failures.push(f)
      }
    }
  }

  {
    seeds_per_cell,
    taboo_cells: taboos.length(),
    legal_twin_cells: twins.length(),
    total_scenarios: total,
    passed_scenarios: passed,
    failures,
  }
}

///|
/// `[Q08-C2-T2]` Declaration taboo conformance & legal-twin fuzz matrix across
/// deterministic `mulberry32` random surrounding schemas (`AXIOM_TABOO_SEEDS`, default 3).
async test "[Q08-C2-T2] declaration_taboo_fuzz random surrounding-schema taboo matrix and legal twins" {
  let seeds = parse_taboo_seeds()
  let report = run_declaration_taboo_matrix(seeds)
  assert_true(report.taboo_cells >= 20)
  assert_true(report.legal_twin_cells >= 6)
  let min_scenarios = if seeds >= 8 { 150 } else { 40 }
  assert_true(report.total_scenarios >= min_scenarios)
  if report.failures.length() > 0 {
    fail(
      "declaration_taboo_fuzz failed (\{report.failures.length()}/\{report.total_scenarios} scenarios):\n" +
      format_failures(report.failures),
    )
  }
  assert_eq(report.passed_scenarios, report.total_scenarios)
  println(
    "AXIOM_Q08_TABOO_FUZZ:seeds=\{report.seeds_per_cell},taboo_cells=\{report.taboo_cells},legal_twins=\{report.legal_twin_cells},scenarios=\{report.total_scenarios},passed=\{report.passed_scenarios}",
  )
}

///|
/// `[Q08-C2-T3]` Bad-truth sensitivity self-check proving the declaration taboo
/// oracle immediately fails whenever a taboo guard is bypassed, raises the wrong
/// error family, or over-tightens against a legal twin.
async test "[Q08-C2-T3] declaration_taboo_fuzz bad-truth sensitivity self-check" {
  // 1. Fault injection: swallowing an identity guard MUST fail the oracle with exact cell & seed
  let r1 = run_declaration_taboo_matrix(
    2,
    fault=EvalFaultInjection::SwallowTabooGuard(
      "identity_property_with_default_value",
    ),
    filter_cell=Some("identity_property_with_default_value"),
  )
  assert_eq(r1.total_scenarios, 2)
  assert_eq(r1.passed_scenarios, 0)
  assert_eq(r1.failures.length(), 2)
  assert_eq(r1.failures[0].cell_kind, "taboo")
  assert_eq(r1.failures[0].cell_name, "identity_property_with_default_value")
  assert_eq(r1.failures[0].seed, 1)
  assert_true(r1.failures[0].detail.contains("silently accepted"))
  assert_eq(r1.failures[1].seed, 2)

  // 2. Fault injection: swallowing a trigger_keys guard MUST fail immediately
  let r2 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::SwallowTabooGuard(
      "state_machine_trigger_keys_on_create",
    ),
    filter_cell=Some("state_machine_trigger_keys_on_create"),
  )
  assert_eq(r2.failures.length(), 1)
  assert_eq(r2.failures[0].cell_name, "state_machine_trigger_keys_on_create")

  // 3. Fault injection: wrong error family MUST fail immediately (never treated as pass)
  let r3 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::WrongErrorFamily("activity_cross_level_transfer"),
    filter_cell=Some("activity_cross_level_transfer"),
  )
  assert_eq(r3.failures.length(), 1)
  assert_eq(r3.failures[0].cell_name, "activity_cross_level_transfer")
  assert_true(r3.failures[0].detail.contains("unexpected error variant"))

  // 4. Fault injection: breaking a legal twin MUST fail immediately
  let r4 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::BreakLegalTwin(
      "legal_twin_entity_identity_and_separate_unique_constraint",
    ),
    filter_cell=Some(
      "legal_twin_entity_identity_and_separate_unique_constraint",
    ),
  )
  assert_eq(r4.failures.length(), 1)
  assert_eq(r4.failures[0].cell_kind, "legal_twin")
  assert_eq(
    r4.failures[0].cell_name,
    "legal_twin_entity_identity_and_separate_unique_constraint",
  )

  // 5. Live un-injected probes through the real evaluator helpers:
  let rng = Mulberry32::new(4242)
  let sur = gen_surrounding_schema(rng, "Probe_")
  // 5a. Valid schema passed to a taboo cell expecting InvalidIdentity -> SilentlyAccepted -> Err
  let bad_valid_taboo : TabooCell = {
    name: "probe_silently_accepted_valid_schema",
    phase: "declare",
    run: TabooRunner::Sync(fn(s, _r, _t) {
      let ok_ent = @axiom.Entity::new("ProbeValid", properties=[
        @axiom.Property::string("k"),
      ])
      expect_schema_error(() => build_schema_with(s, extra_entities=[ok_ent]), fn(
        err,
      ) {
        match err {
          @axiom.SchemaError::InvalidIdentity(..) => Some("InvalidIdentity")
          _ => None
        }
      })
    }),
  }
  let p1 = evaluate_taboo_cell(
    bad_valid_taboo,
    sur,
    rng,
    "p1",
    99,
    EvalFaultInjection::None,
  )
  assert_true(p1 is Err(_))
  match p1 {
    Err(f) => {
      assert_eq(f.seed, 99)
      assert_eq(f.cell_name, "probe_silently_accepted_valid_schema")
      assert_true(f.detail.contains("silently accepted"))
    }
    Ok(_) => fail("expected Err for silently accepted taboo probe")
  }

  // 5b. Schema raising DuplicateName passed to a taboo cell expecting InvalidIdentity -> RejectedUnexpected -> Err
  let wrong_variant_taboo : TabooCell = {
    name: "probe_wrong_error_variant",
    phase: "declare",
    run: TabooRunner::Sync(fn(s, _r, _t) {
      let dup = @axiom.Entity::new("ProbeDup")
      expect_schema_error(
        () => build_schema_with(s, extra_entities=[dup, dup]),
        fn(err) {
          match err {
            @axiom.SchemaError::InvalidIdentity(..) => Some("InvalidIdentity")
            _ => None
          }
        },
      )
    }),
  }
  let p2 = evaluate_taboo_cell(
    wrong_variant_taboo,
    sur,
    rng,
    "p2",
    100,
    EvalFaultInjection::None,
  )
  assert_true(p2 is Err(_))
  match p2 {
    Err(f) => {
      assert_eq(f.seed, 100)
      assert_true(f.detail.contains("unexpected error variant"))
    }
    Ok(_) => fail("expected Err for wrong error variant probe")
  }

  // 5c. Invalid duplicate schema passed to a legal twin evaluator -> Err
  let broken_twin : LegalTwinCell = {
    name: "probe_broken_legal_twin",
    run: LegalTwinRunner::Sync(fn(s, _r, _t) {
      let dup = @axiom.Entity::new("ProbeBrokenTwin")
      try {
        let _ = build_schema_with(s, extra_entities=[dup, dup])
        Ok(())
      } catch {
        err => Err(@debug.to_string(err))
      }
    }),
  }
  let p3 = evaluate_legal_twin_cell(
    broken_twin,
    sur,
    rng,
    "p3",
    101,
    EvalFaultInjection::None,
  )
  assert_true(p3 is Err(_))
  match p3 {
    Err(f) => {
      assert_eq(f.seed, 101)
      assert_eq(f.cell_kind, "legal_twin")
    }
    Ok(_) => fail("expected Err for broken legal twin probe")
  }
}

///|
priv struct CompileTimeTabooEntry {
  id : String
  reference_taboo : String
  moonbit_mechanism : String
  verified_signature : String
}

///|
/// `[Q08-C2-T4]` Registry and typed signature audit for declaration taboos that
/// exist in dynamically-typed TypeScript `interaqt` but are eliminated at compile
/// time by MoonBit's strong static type system and closed ADTs.
test "[Q08-C2-T4] compile-time unrepresentable taboo registry and static type-signature audit" {
  let registry : Array[CompileTimeTabooEntry] = [
    {
      id: "ct_non_function_default_value_literal",
      reference_taboo: "Property with a non-function defaultValue literal (TypeScript runtime ignored raw literals)",
      moonbit_mechanism: "Closed ADT DefaultValueSpec (Literal(Json) | NowMs | NamedGenerator(String)); raw unboxed literals or arbitrary values cannot bypass Property.default_value",
      verified_signature: "Property::string(name, default_value~ : DefaultValueSpec?)",
    },
    {
      id: "ct_async_callback_on_sync_surface",
      reference_taboo: "async function passed to synchronously-consumed callback surface (Count/Every/Any/Summation/Average/WeightedSummation/StateValue/planIncremental)",
      moonbit_mechanism: "MoonBit distinguishes `async fn` from synchronous `fn` at the type level; synchronous callback slots reject `async` functions at compile time",
      verified_signature: "ComputationCallbacks::register_count_predicate(String, (Record) -> Bool) & register_state_value(String, (SqlValue?, RecordMutationEvent?) -> SqlValue raise RuntimeError)",
    },
    {
      id: "ct_event_pattern_outer_field_typo",
      reference_taboo: "StateMachine trigger or EventDep with misspelled outer pattern field (e.g. `recrod` instead of `record`)",
      moonbit_mechanism: "Nominal structs StateTransferSpec and EventDepSpec enforce exact compiler-checked field labels and constructor parameter names",
      verified_signature: "StateTransferSpec::new(current~, next~, trigger_record~, target_id_path~, trigger_mutation~, trigger_keys~, trigger_match~) & EventDepSpec::new(...)",
    },
    {
      id: "ct_non_object_record_pattern",
      reference_taboo: "Transform eventDep or trigger with a primitive string/number instead of a structured record match pattern",
      moonbit_mechanism: "Typed ADT BoolExp on StateTransferSpec.trigger_match, DataDepKind::RecordDep.match_exp, and FilteredEntitySpec.match_exp forbids raw scalar primitives at compile time",
      verified_signature: "trigger_match : BoolExp?, DataDepKind::RecordDep(match_exp~ : BoolExp?), FilteredEntitySpec.match_exp : BoolExp",
    },
    {
      id: "ct_unsupported_mysql_dialect_identity",
      reference_taboo: "Entity.identity setup on unsupported MySQL dialect",
      moonbit_mechanism: "Closed 2-variant enum Dialect { Sqlite | Postgres }; MySQL dialect is unrepresentable by construction",
      verified_signature: "enum Dialect { Sqlite; Postgres } (exhaustive match without wildcard)",
    },
    {
      id: "ct_untyped_mutation_event_kind_string",
      reference_taboo: "Misspelled mutation type string literal (e.g. 'updat' instead of 'update') in event pattern",
      moonbit_mechanism: "Closed 4-variant enum MutationEventKind { Create | Update | Delete | Any }",
      verified_signature: "enum MutationEventKind { Create; Update; Delete; Any } (exhaustive match without wildcard)",
    },
  ]

  assert_eq(registry.length(), 6)
  for entry in registry {
    assert_true(entry.id.length() > 0)
    assert_true(entry.reference_taboo.length() > 0)
    assert_true(entry.moonbit_mechanism.length() > 0)
    assert_true(entry.verified_signature.length() > 0)
  }

  // 1. Verify DefaultValueSpec closed ADT & exhaustive match
  let defs : Array[@axiom.DefaultValueSpec] = [
    @axiom.DefaultValueSpec::Literal(Json::string("user")),
    @axiom.DefaultValueSpec::NowMs,
    @axiom.DefaultValueSpec::NamedGenerator("gen_code"),
  ]
  let mut def_kinds = 0
  for d in defs {
    match d {
      @axiom.DefaultValueSpec::Literal(_) => def_kinds = def_kinds + 1
      @axiom.DefaultValueSpec::NowMs => def_kinds = def_kinds + 1
      @axiom.DefaultValueSpec::NamedGenerator(_) => def_kinds = def_kinds + 1
    }
  }
  assert_eq(def_kinds, 3)
  let prop_with_typed_default = @axiom.Property::string(
    "role",
    default_value=Some(defs[0]),
  )
  assert_true(prop_with_typed_default.default_value is Some(_))

  // 2. Verify strictly synchronous function types on ComputationCallbacks & CustomComputationHandlers
  let cbs = @axiom.ComputationCallbacks::new()
  let sync_count_pred : (@axiom.Record) -> Bool = fn(rec) {
    rec.get("label") == Some(@axiom.SqlValue::Text("x"))
  }
  let sync_every_pred : (@axiom.Record) -> Bool = fn(_rec) { true }
  let sync_any_pred : (@axiom.Record) -> Bool = fn(_rec) { false }
  let sync_sum_val : (@axiom.Record) -> Double = fn(_rec) { 1.0 }
  let sync_avg_val : (@axiom.Record) -> Double = fn(_rec) { 2.0 }
  let sync_weighted_val : (@axiom.Record) -> (Double, Double) = fn(_rec) {
    (1.0, 1.0)
  }
  let sync_state_val : (@axiom.SqlValue?, @axiom.RecordMutationEvent?) -> @axiom.SqlValue raise @axiom.RuntimeError = fn(
    _prev,
    _ev,
  ) {
    @axiom.SqlValue::Text("ok")
  }
  let sync_plan : (@axiom.RecordMutationEvent) -> @axiom.IncrementalPlan = fn(
    _ev,
  ) {
    @axiom.IncrementalPlan::Skip("audit")
  }
  cbs.register_count_predicate("audit_count", sync_count_pred)
  cbs.register_every_predicate("audit_every", sync_every_pred)
  cbs.register_any_predicate("audit_any", sync_any_pred)
  cbs.register_summation_callback("audit_sum", sync_sum_val)
  cbs.register_average_callback("audit_avg", sync_avg_val)
  cbs.register_weighted_summation_callback("audit_wsum", sync_weighted_val)
  cbs.register_state_value("audit_sm_val", sync_state_val)
  let _custom_handlers = @axiom.CustomComputationHandlers::new(
    plan_incremental=Some(sync_plan),
  )

  // 3 & 4. Verify nominal event pattern structs and typed BoolExp fields
  let typed_match : @axiom.BoolExp = @axiom.BoolExp::atom(
    "label",
    @axiom.MatchOp::Eq(Json::string("published")),
  )
  let tr = @axiom.StateTransferSpec::new(
    current="s0",
    next="s1",
    trigger_record="Article",
    target_id_path="id",
    trigger_mutation=@axiom.MutationEventKind::Update,
    trigger_keys=["label"],
    trigger_match=Some(typed_match),
  )
  assert_eq(tr.trigger_record, "Article")
  assert_true(tr.trigger_match is Some(_))
  let ev_dep = @axiom.EventDepSpec::new(
    "on_pub",
    "Article",
    mutation_type=@axiom.MutationEventKind::Update,
    keys=["label"],
  )
  assert_eq(ev_dep.record_name, "Article")
  let data_dep = @axiom.DataDepSpec::new(
    "published_articles",
    @axiom.DataDepKind::RecordDep(
      record_name="Article",
      attribute_query=["label"],
      match_exp=Some(typed_match),
    ),
  )
  assert_eq(data_dep.alias_name, "published_articles")

  // 5. Exhaustive match over Dialect (proving MySQL is unrepresentable)
  let dialects : Array[@axiom.Dialect] = [
    @axiom.Dialect::Sqlite,
    @axiom.Dialect::Postgres,
  ]
  let dialect_names : Array[String] = []
  for d in dialects {
    let label = match d {
      @axiom.Dialect::Sqlite => "sqlite"
      @axiom.Dialect::Postgres => "postgres"
    }
    dialect_names.push(label)
  }
  assert_eq(dialect_names, ["sqlite", "postgres"])

  // 6. Exhaustive match over MutationEventKind (proving typo strings are unrepresentable)
  let mut_kinds : Array[@axiom.MutationEventKind] = [
    @axiom.MutationEventKind::Create,
    @axiom.MutationEventKind::Update,
    @axiom.MutationEventKind::Delete,
    @axiom.MutationEventKind::Any,
  ]
  let mut kind_count = 0
  for k in mut_kinds {
    match k {
      @axiom.MutationEventKind::Create => kind_count = kind_count + 1
      @axiom.MutationEventKind::Update => kind_count = kind_count + 1
      @axiom.MutationEventKind::Delete => kind_count = kind_count + 1
      @axiom.MutationEventKind::Any => kind_count = kind_count + 1
    }
  }
  assert_eq(kind_count, 4)
}
