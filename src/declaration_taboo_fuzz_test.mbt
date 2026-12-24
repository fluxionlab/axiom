// Declaration-surface taboo conformance & legal-twin fuzz suite.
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
    None => 40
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
        40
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
                  @axiom.DefaultValueSpec::literal(Json::number(0.0)),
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
fn surrounding_to_public_module(
  sur : SurroundingSchema,
  mod_name : String,
) -> @axiom.SchemaModule {
  let public_inters = sur.interactions.map(fn(inter) {
    @axiom.Interaction::public(
      name=inter.name,
      action=inter.action,
      payload=inter.payload,
      data=inter.data,
      conditions=inter.conditions,
      admission_snapshot=inter.admission_snapshot,
      idempotency=inter.idempotency,
      event_entity_name=inter.event_entity_name,
      persistence=inter.persistence,
      read_consistency=inter.read_consistency,
    )
  })
  @axiom.SchemaModule::new(
    mod_name,
    entities=sur.entities,
    relations=sur.relations,
    dictionaries=sur.dictionaries,
    event_sources=sur.event_sources,
    interactions=public_inters,
  )
}

///|
fn compile_modules_with(
  sur : SurroundingSchema,
  tag : String,
  extra_modules : Array[@axiom.SchemaModule],
) -> @axiom.Schema raise @axiom.SchemaError {
  let mods : Array[@axiom.SchemaModule] = [
    surrounding_to_public_module(sur, "sur_mod_" + tag),
  ]
  for m in extra_modules {
    mods.push(m)
  }
  @axiom.Schema::compile(mods)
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
            @axiom.MatchOp::eq(Json::string("hot")),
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
            @axiom.MatchOp::gt(Json::number(1.0)),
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
                @axiom.DefaultValueSpec::literal(Json::string("default")),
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
                @axiom.MatchOp::eq(Json::string("x")),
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
              @axiom.DefaultValueSpec::literal(Json::number(0.0)),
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
                    @axiom.MatchOp::gte(Json::number(2.0)),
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
                @axiom.MatchOp::eq(Json::string("approved")),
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
          let row = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              hname,
              Map([
                ("label", @axiom.SqlValue::Text("a")),
                ("score", @axiom.SqlValue::Int(1L)),
              ]),
            )
          let rid = row.id().unwrap()
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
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
    // ----- Category 6: Cardinality, Retention, Interaction/EventSource & Open Schema Security Theorems (14 cells) -----
    {
      name: "relation_symmetric_non_m2m",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "SymA")
        let r = @axiom.Relation::new(
          name=Some("Tb" + tag + "SymBad"),
          source=a.name,
          source_property="peers",
          target=a.name,
          target_property="peers",
          cardinality=@axiom.Cardinality::OneToMany,
          is_symmetric=true,
        )
        expect_schema_error(
          () => build_schema_with(sur, extra_entities=[a], extra_relations=[r]),
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidCardinality(..) =>
                Some("SchemaError::InvalidCardinality(symmetric-non-m2m)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "relation_target_reliance_m2m",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let a = mk_sample_entity("Tb" + tag + "RelA")
        let b = mk_sample_entity("Tb" + tag + "RelB")
        let r = @axiom.Relation::new(
          name=Some("Tb" + tag + "RelBad"),
          source=a.name,
          source_property="bs",
          target=b.name,
          target_property="as_",
          cardinality=@axiom.Cardinality::ManyToMany,
          is_target_reliance=true,
        )
        expect_schema_error(
          () => {
            build_schema_with(sur, extra_entities=[a, b], extra_relations=[r])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidCardinality(..) =>
                Some("SchemaError::InvalidCardinality(target-reliance-m2m)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "retention_cap_non_positive_limit",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let bad_limit = if rng.next_bool() { 0 } else { -3 }
        let e = @axiom.Entity::new(
          "Tb" + tag + "RetCap",
          properties=[@axiom.Property::int("seq")],
          retention=Some(
            @axiom.EntityRetention::Cap(
              partition_by=[],
              retain_latest=bad_limit,
              order_by=["seq"],
              ttl=None,
            ),
          ),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidRetention(..) =>
              Some("SchemaError::InvalidRetention(cap-non-positive)")
            _ => None
          }
        })
      }),
    },
    {
      name: "retention_ttl_non_timestamp_property",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "RetTtl",
          properties=[@axiom.Property::string("ts_text")],
          retention=Some(
            @axiom.EntityRetention::Ttl(
              partition_by=[],
              ttl=@axiom.RetentionTtl::new(
                timestamp_property="ts_text",
                max_age_ms=60000L,
              ),
            ),
          ),
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidRetention(..) =>
              Some("SchemaError::InvalidRetention(ttl-non-timestamp)")
            _ => None
          }
        })
      }),
    },
    {
      name: "interaction_invalid_idempotency_key_path",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let inter = @axiom.Interaction::public(
          name="tb" + tag + "bad_idem",
          action=@axiom.Action::new(
            "tb" + tag + "bad_idem",
            kind=@axiom.ActionKind::Custom("bad_idem"),
          ),
          idempotency=Some(@axiom.IdempotencySpec::new("payload..bad")),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idem_" + tag, interactions=[inter]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidInteraction(..) =>
                Some("SchemaError::InvalidInteraction(idempotency-path)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "interaction_negative_replica_staleness",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let bad_inter = if rng.next_bool() {
          @axiom.Interaction::public(
            name="tb" + tag + "bad_rep",
            action=@axiom.Action::new(
              "tb" + tag + "bad_rep",
              kind=@axiom.ActionKind::Get,
            ),
            read_consistency=@axiom.ReadConsistency::Replica(
              max_staleness_ms=Some(-5L),
            ),
          )
        } else {
          @axiom.Interaction::public(
            name="tb" + tag + "bad_audit",
            action=@axiom.Action::new(
              "tb" + tag + "bad_audit",
              kind=@axiom.ActionKind::Get,
            ),
            persistence=@axiom.EventPersistence::TransactionalAudit(
              capture_result_ids=false,
              retention_ttl_ms=Some(0L),
            ),
          )
        }
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_int_" + tag, interactions=[bad_inter]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidInteraction(..) =>
                Some("SchemaError::InvalidInteraction(annotation-range)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "event_source_invalid_idempotency_key_path",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let es = @axiom.EventSource::new(
          "tb" + tag + "bad_es",
          @axiom.interaction_event_entity_name,
          idempotency=Some(@axiom.IdempotencySpec::new("bad-path!")),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_es_" + tag, event_sources=[es]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidEventSource(..) =>
                Some("SchemaError::InvalidEventSource(idempotency-path)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "protected_interaction_missing_policy_fail_closed",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let iname = "tb" + tag + "prot_naked"
        let inter = @axiom.Interaction::new(
          name=iname,
          action=@axiom.Action::new(iname, kind=@axiom.ActionKind::Create),
          visibility=@axiom.InteractionVisibility::Protected,
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_prot_" + tag, interactions=[inter]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnprotectedInteraction(interaction~, ..) if interaction ==
                iname =>
                Some("SchemaError::UnprotectedInteraction(fail-closed)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_duplicate_owner_inline_vs_binding",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "DoSrc")
        let host = @axiom.Entity::new("Tb" + tag + "DoHost", properties=[
          @axiom.Property::int(
            "cnt",
            computation=Some(
              @axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(record_name=src.name),
              ),
            ),
          ),
        ])
        let mod_a = @axiom.SchemaModule::new("m_doa_" + tag, entities=[
          src, host,
        ])
        let mod_b = @axiom.SchemaModule::new("m_dob_" + tag, computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("dup_bind_" + tag),
            target=@axiom.BindingTarget::Property(
              record=host.name,
              property="cnt",
            ),
            spec=@axiom.ComputationSpec::Count(
              @axiom.CountSpec::new(record_name=src.name),
            ),
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateDerivedOwner(..) =>
                Some("SchemaError::DuplicateDerivedOwner(inline-vs-binding)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_duplicate_owner_lookup_vs_binding",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ver = @axiom.Entity::new("Tb" + tag + "LkVer", properties=[
          @axiom.Property::string("title"),
          @axiom.Property::int("size_bytes"),
        ])
        let node = @axiom.Entity::new("Tb" + tag + "LkNode", properties=[
          @axiom.Property::string("ver_id", nullable=true),
          @axiom.Property::string("disp_title", nullable=true),
          @axiom.Property::int("disp_size", nullable=true),
        ])
        let lk = @axiom.LookupSpec::new(
          pointer_property="ver_id",
          target_entity=ver.name,
          projections=[
            @axiom.LookupProjectionField::new(
              host_property="disp_title",
              target_property="title",
            ),
            @axiom.LookupProjectionField::new(
              host_property="disp_size",
              target_property="size_bytes",
            ),
          ],
        )
        let mod_a = @axiom.SchemaModule::new(
          "m_lka_" + tag,
          entities=[ver, node],
          computation_bindings=[
            @axiom.ComputationBinding::new(
              id=Some("lk_" + tag),
              target=@axiom.BindingTarget::Properties(record=node.name, properties=[
                "disp_title", "disp_size",
              ]),
              spec=@axiom.ComputationSpec::Lookup(lk),
            ),
          ],
        )
        let mod_b = @axiom.SchemaModule::new("m_lkb_" + tag, computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("lk_clash_" + tag),
            target=@axiom.BindingTarget::Property(
              record=node.name,
              property="disp_size",
            ),
            spec=@axiom.ComputationSpec::Count(
              @axiom.CountSpec::new(record_name=ver.name),
            ),
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateDerivedOwner(..) =>
                Some("SchemaError::DuplicateDerivedOwner(lookup-vs-binding)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_duplicate_owner_rsm_owned_properties",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "RsmSrc")
        let host = @axiom.Entity::new("Tb" + tag + "RsmHost", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::int("rev", nullable=true),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=["rev"],
          states=[@axiom.StateNodeSpec::new("open")],
          initial_state="open",
          transfers=[],
        )
        let mod_a = @axiom.SchemaModule::new(
          "m_rsma_" + tag,
          entities=[src, host],
          computation_bindings=[
            @axiom.ComputationBinding::new(
              id=Some("rsm_own_" + tag),
              target=@axiom.BindingTarget::Properties(
                record=host.name,
                properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
              ),
              spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
            ),
          ],
        )
        let mod_b = @axiom.SchemaModule::new("m_rsmb_" + tag, computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("rsm_clash_" + tag),
            target=@axiom.BindingTarget::Property(
              record=host.name,
              property="rev",
            ),
            spec=@axiom.ComputationSpec::Count(
              @axiom.CountSpec::new(record_name=src.name),
            ),
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateDerivedOwner(..) =>
                Some("SchemaError::DuplicateDerivedOwner(rsm-owned-properties)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_duplicate_owner_external_process_fence",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "EpFSrc")
        let host = @axiom.Entity::new("Tb" + tag + "EpFHost", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::int("attempt_fence"),
        ])
        let mod_a = @axiom.SchemaModule::new(
          "m_epfa_" + tag,
          entities=[src, host],
          computation_bindings=[
            @axiom.ComputationBinding::new(
              id=Some("fence_owner_" + tag),
              target=@axiom.BindingTarget::Property(
                record=host.name,
                property="attempt_fence",
              ),
              spec=@axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(record_name=src.name),
              ),
            ),
          ],
        )
        let mod_b = @axiom.SchemaModule::new("m_epfb_" + tag, external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="ep_fence_clash_" + tag,
            host_entity=host.name,
            attempt_fence_property="attempt_fence",
            outbox_topic="ep.fence.clash",
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateDerivedOwner(..) =>
                Some("SchemaError::DuplicateDerivedOwner(ep-attempt-fence)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_duplicate_owner_external_process_state_non_rsm",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpSHost", properties=[
          @axiom.Property::string(
            "status",
            computation=Some(
              @axiom.ComputationSpec::StateMachine(
                @axiom.StateMachineSpec::new(
                  states=[@axiom.StateNodeSpec::new("init")],
                  initial_state="init",
                  transfers=[],
                ),
              ),
            ),
          ),
          @axiom.Property::int("attempt_fence"),
        ])
        let mod_a = @axiom.SchemaModule::new("m_epsa_" + tag, entities=[host])
        let mod_b = @axiom.SchemaModule::new("m_epsb_" + tag, external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="ep_state_clash_" + tag,
            host_entity=host.name,
            attempt_fence_property="attempt_fence",
            outbox_topic="ep.state.clash",
            state_property=Some("status"),
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateDerivedOwner(..) =>
                Some("SchemaError::DuplicateDerivedOwner(ep-state-non-rsm)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "cross_module_cyclic_computation_dependency",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ea_name = "Tb" + tag + "CycA"
        let eb_name = "Tb" + tag + "CycB"
        let ea = @axiom.Entity::new(ea_name, properties=[
          @axiom.Property::float("b_sum"),
        ])
        let eb = @axiom.Entity::new(eb_name, properties=[
          @axiom.Property::string("a_id"),
          @axiom.Property::float("a_sum"),
        ])
        let mod_a = @axiom.SchemaModule::new("m_cyca_" + tag, entities=[ea], computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("cyc_a_" + tag),
            target=@axiom.BindingTarget::Property(
              record=ea_name,
              property="b_sum",
            ),
            spec=@axiom.ComputationSpec::Summation(
              @axiom.SummationSpec::new(
                record_name=eb_name,
                value_field="a_sum",
              ),
            ),
            join_key=Some(
              @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
                @axiom.KeyEquiJoinPair::new(
                  host_property="id",
                  source_property="a_id",
                ),
              ]),
            ),
          ),
        ])
        let mod_b = @axiom.SchemaModule::new("m_cycb_" + tag, entities=[eb], computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("cyc_b_" + tag),
            target=@axiom.BindingTarget::Property(
              record=eb_name,
              property="a_sum",
            ),
            spec=@axiom.ComputationSpec::Summation(
              @axiom.SummationSpec::new(
                record_name=ea_name,
                value_field="b_sum",
              ),
            ),
            join_key=Some(
              @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
                @axiom.KeyEquiJoinPair::new(
                  host_property="a_id",
                  source_property="id",
                ),
              ]),
            ),
          ),
        ])
        expect_schema_error(
          () => compile_modules_with(sur, tag, [mod_a, mod_b]),
          fn(err) {
            match err {
              @axiom.SchemaError::CyclicDependency(..) =>
                Some("SchemaError::CyclicDependency(cross-module)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 7: Annotations, Decimal, CheckConstraint & IndexSpec guards (14 cells) -----
    {
      name: "ephemeral_interaction_with_active_consumer",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let iname = "tb" + tag + "eph_hit"
        let inter = @axiom.Interaction::public(
          name=iname,
          action=@axiom.Action::new(iname, kind=@axiom.ActionKind::Get),
          persistence=@axiom.EventPersistence::Ephemeral,
        )
        let counter_dict = @axiom.RealDictionary::new(
          "tb" + tag + "eph_cnt",
          @axiom.ScalarType::Int,
        )
        let consumer = @axiom.ComputationBinding::new(
          id=Some("eph_sub_" + tag),
          target=@axiom.BindingTarget::Global(counter_dict.name),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(
              record_name=@axiom.interaction_event_entity_name,
              match_exp=Some(
                @axiom.BoolExp::atom(
                  "interaction_name",
                  @axiom.MatchOp::eq(Json::string(iname)),
                ),
              ),
            ),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_eph_" + tag,
                dictionaries=[counter_dict],
                interactions=[inter],
                computation_bindings=[consumer],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingPersistenceAnnotation(
                interaction~,
                ..
              ) if interaction == iname =>
                Some("SchemaError::ConflictingPersistenceAnnotation(Ephemeral)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "ephemeral_event_source_with_active_consumer",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ev_ent = mk_sample_entity("Tb" + tag + "EphEv")
        let es_name = "tb" + tag + "eph_es"
        let es = @axiom.EventSource::new(
          es_name,
          ev_ent.name,
          persistence=@axiom.EventPersistence::Ephemeral,
        )
        let ob = @axiom.OutboxSpec::new(
          name="tb" + tag + "eph_ob",
          topic="eph.events",
          source_record=ev_ent.name,
          mutation_types=[@axiom.MutationEventKind::Create],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_ephes_" + tag,
                entities=[ev_ent],
                event_sources=[es],
                outboxes=[ob],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingPersistenceAnnotation(
                interaction~,
                ..
              ) if interaction == es_name =>
                Some(
                  "SchemaError::ConflictingPersistenceAnnotation(EventSource)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "get_replica_with_admission_lock",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ent = mk_sample_entity("Tb" + tag + "RepLockE")
        let iname = "tb" + tag + "get_rep_lock"
        let inter = @axiom.Interaction::public(
          name=iname,
          action=@axiom.Action::new(iname, kind=@axiom.ActionKind::Get),
          admission_snapshot=Some(
            @axiom.AdmissionSnapshot::new([
              @axiom.AdmissionLockMode::RecordLock(
                record_name=ent.name,
                id_path="payload.id",
                attribute_query=["label"],
              ),
            ]),
          ),
          read_consistency=@axiom.ReadConsistency::Replica(
            max_staleness_ms=Some(500L),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_replock_" + tag, entities=[ent], interactions=[
                inter,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingReadConsistencyAnnotation(
                interaction~,
                ..
              ) if interaction == iname =>
                Some(
                  "SchemaError::ConflictingReadConsistencyAnnotation(Replica+Lock)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "get_replica_with_idempotency",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let iname = "tb" + tag + "get_rep_idem"
        let inter = @axiom.Interaction::public(
          name=iname,
          action=@axiom.Action::new(iname, kind=@axiom.ActionKind::Get),
          idempotency=Some(@axiom.IdempotencySpec::new("payload.req_id")),
          read_consistency=@axiom.ReadConsistency::Replica(
            max_staleness_ms=None,
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_repidem_" + tag, interactions=[inter]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::ConflictingReadConsistencyAnnotation(
                interaction~,
                ..
              ) if interaction == iname =>
                Some(
                  "SchemaError::ConflictingReadConsistencyAnnotation(Replica+Idem)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "decimal_invalid_precision_scale",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let (precision, scale) = match rng.next_int(4) {
          0 => (0, 0)
          1 => (39, 4)
          2 => (10, -1)
          _ => (6, 7)
        }
        let e = @axiom.Entity::new("Tb" + tag + "BadDec", properties=[
          @axiom.Property::new(
            "amount",
            @axiom.PropertyKind::Scalar(
              @axiom.ScalarType::Decimal(precision~, scale~),
            ),
          ),
        ])
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_dec_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidPropertyType(..) =>
                Some("SchemaError::InvalidPropertyType(Decimal)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "custom_property_type_reserved_name",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let bad_custom = @axiom.CustomPropertyTypeDesc::new(
          "int",
          sqlite_type="TEXT",
          postgres_type="TEXT",
        )
        let e = @axiom.Entity::new("Tb" + tag + "BadCust", properties=[
          @axiom.Property::custom("ext", bad_custom),
        ])
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidPropertyType(..) =>
              Some("SchemaError::InvalidPropertyType(CustomReserved)")
            _ => None
          }
        })
      }),
    },
    {
      name: "unique_constraint_empty_properties",
      phase: "declare",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "UqEmpty",
          properties=[@axiom.Property::string("k")],
          constraints=[@axiom.UniqueConstraint::new("uq_empty", [])],
        )
        expect_schema_error(() => build_schema_with(sur, extra_entities=[e]), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::InvalidConstraint(..) =>
              Some("SchemaError::InvalidConstraint(UniqueConstraint.empty)")
            _ => None
          }
        })
      }),
    },
    {
      name: "check_constraint_empty_coalesce",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "ChkCoal",
          properties=[@axiom.Property::int("balance")],
          check_constraints=[
            @axiom.CheckConstraint::new(
              "chk_bad_coal",
              @axiom.ScalarExpr::Coalesce([]),
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_chkc_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidConstraint(..) =>
                Some("SchemaError::InvalidConstraint(CheckConstraint.Coalesce)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "check_constraint_unknown_column",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "ChkUnk",
          properties=[@axiom.Property::int("balance")],
          check_constraints=[
            @axiom.CheckConstraint::new(
              "chk_ghost",
              @axiom.ScalarExpr::gte(
                @axiom.ScalarExpr::col("ghost_bal"),
                @axiom.ScalarExpr::int(0L),
              ),
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_chku_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="CheckConstraint",
                ref_kind="Property",
                ref_name="ghost_bal",
                ..
              ) => Some("SchemaError::UnknownReference(CheckConstraint)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "index_spec_empty_columns",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let bad_idx = if rng.next_bool() {
          @axiom.IndexSpec::new("idx_empty", [])
        } else {
          @axiom.IndexSpec::new("idx_dup", ["label", "label"])
        }
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdxCol",
          properties=[@axiom.Property::string("label")],
          indexes=[bad_idx],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idx1_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIndex(..) =>
                Some("SchemaError::InvalidIndex(columns)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "index_spec_unique_gin",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdxGin",
          properties=[@axiom.Property::json("meta")],
          indexes=[
            @axiom.IndexSpec::new(
              "idx_gin_uq",
              ["meta"],
              unique=true,
              index_method=@axiom.IndexMethod::Gin,
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idx2_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIndex(..) =>
                Some("SchemaError::InvalidIndex(unique-gin)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "index_spec_invalid_hnsw_params",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let bad_idx = if rng.next_bool() {
          @axiom.IndexSpec::new(
            "idx_hnsw_bad_m",
            ["vec"],
            index_method=@axiom.IndexMethod::Hnsw(
              metric=@axiom.VectorMetric::Cosine,
              m=0,
              ef_construction=64,
            ),
          )
        } else {
          @axiom.IndexSpec::new(
            "idx_hnsw_two_cols",
            ["vec", "label"],
            index_method=@axiom.IndexMethod::Hnsw(
              metric=@axiom.VectorMetric::L2,
              m=16,
              ef_construction=64,
            ),
          )
        }
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdxHnsw",
          properties=[
            @axiom.Property::json("vec"),
            @axiom.Property::string("label"),
          ],
          indexes=[bad_idx],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idx3_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIndex(..) =>
                Some("SchemaError::InvalidIndex(hnsw)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "index_spec_partial_hierarchy_match",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdxHier",
          properties=[@axiom.Property::string("parent_id", nullable=true)],
          indexes=[
            @axiom.IndexSpec::new(
              "idx_bad_hier",
              ["parent_id"],
              where_clause=Some(
                @axiom.BoolExp::hierarchy_match(
                  parent_key="parent_id",
                  root_id=Json::string("root"),
                ),
              ),
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idx4_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidIndex(..) =>
                Some("SchemaError::InvalidIndex(partial-hierarchy)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "index_spec_unknown_column",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let e = @axiom.Entity::new(
          "Tb" + tag + "IdxUnk",
          properties=[@axiom.Property::string("label")],
          indexes=[@axiom.IndexSpec::new("idx_ghost", ["missing_col"])],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_idx5_" + tag, entities=[e]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="IndexSpec",
                ref_kind="Property",
                ref_name="missing_col",
                ..
              ) => Some("SchemaError::UnknownReference(IndexSpec)")
              _ => None
            }
          },
        )
      }),
    },
    // ----- Category 8: v2 IVM operators, RecordStateMachine, Outbox, ScheduledTrigger & ExternalProcess guards (23 cells) -----
    {
      name: "key_equi_join_unknown_source_column",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ws = @axiom.Entity::new("Tb" + tag + "KjWs", properties=[
          @axiom.Property::int("cnt"),
        ])
        let item = @axiom.Entity::new("Tb" + tag + "KjItem", properties=[
          @axiom.Property::string("ws_id"),
        ])
        let bind = @axiom.ComputationBinding::new(
          id=Some("kj_bad_" + tag),
          target=@axiom.BindingTarget::Property(record=ws.name, property="cnt"),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name=item.name),
          ),
          join_key=Some(
            @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
              @axiom.KeyEquiJoinPair::new(
                host_property="id",
                source_property="ghost_ws_id",
              ),
            ]),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_kj1_" + tag, entities=[ws, item], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="JoinKeySpec",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(JoinKeySpec)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "key_equi_join_empty_pairs",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ws = @axiom.Entity::new("Tb" + tag + "KjEmpWs", properties=[
          @axiom.Property::int("cnt"),
        ])
        let item = @axiom.Entity::new("Tb" + tag + "KjEmpItem", properties=[
          @axiom.Property::string("ws_id"),
        ])
        let bind = @axiom.ComputationBinding::new(
          id=Some("kj_emp_" + tag),
          target=@axiom.BindingTarget::Property(record=ws.name, property="cnt"),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name=item.name),
          ),
          join_key=Some(@axiom.JoinKeySpec::KeyEquiJoin(pairs=[])),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_kj2_" + tag, entities=[ws, item], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some("SchemaError::InvalidComputation(KeyEquiJoin.empty)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "lookup_unknown_pointer_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ver = @axiom.Entity::new("Tb" + tag + "LkPtrV", properties=[
          @axiom.Property::string("title"),
        ])
        let doc = @axiom.Entity::new("Tb" + tag + "LkPtrD", properties=[
          @axiom.Property::string("disp_title", nullable=true),
        ])
        let bind = @axiom.ComputationBinding::new(
          id=Some("lk_ptr_" + tag),
          target=@axiom.BindingTarget::Property(
            record=doc.name,
            property="disp_title",
          ),
          spec=@axiom.ComputationSpec::Lookup(
            @axiom.LookupSpec::new(
              pointer_property="ghost_ver_id",
              target_entity=ver.name,
              projections=[
                @axiom.LookupProjectionField::new(
                  host_property="disp_title",
                  target_property="title",
                ),
              ],
            ),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_lkp_" + tag, entities=[ver, doc], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="Lookup",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(Lookup.pointer)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "lookup_target_properties_mismatch",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let ver = @axiom.Entity::new("Tb" + tag + "LkMisV", properties=[
          @axiom.Property::string("title"),
          @axiom.Property::string("mime"),
        ])
        let doc = @axiom.Entity::new("Tb" + tag + "LkMisD", properties=[
          @axiom.Property::string("ver_id", nullable=true),
          @axiom.Property::string("disp_title", nullable=true),
          @axiom.Property::string("disp_mime", nullable=true),
        ])
        let bind = @axiom.ComputationBinding::new(
          id=Some("lk_mis_" + tag),
          target=@axiom.BindingTarget::Properties(record=doc.name, properties=[
            "disp_title",
          ]),
          spec=@axiom.ComputationSpec::Lookup(
            @axiom.LookupSpec::new(
              pointer_property="ver_id",
              target_entity=ver.name,
              projections=[
                @axiom.LookupProjectionField::new(
                  host_property="disp_title",
                  target_property="title",
                ),
                @axiom.LookupProjectionField::new(
                  host_property="disp_mime",
                  target_property="mime",
                ),
              ],
            ),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_lkm_" + tag, entities=[ver, doc], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some("SchemaError::InvalidComputation(Lookup.mismatch)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "keyed_projection_unknown_key_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let clip = mk_sample_entity("Tb" + tag + "KpClip")
        let idx_ent = @axiom.Entity::new("Tb" + tag + "KpIdx", properties=[
          @axiom.Property::string("node_id"),
        ])
        let kp = @axiom.KeyedProjectionSpec::single_source(
          record_name=clip.name,
          key_properties=["ghost_key"],
          callback_name="kp_proj",
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("kp_unk_" + tag),
          target=@axiom.BindingTarget::Entity(idx_ent.name),
          spec=@axiom.ComputationSpec::KeyedProjection(kp),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_kp1_" + tag,
                entities=[clip, idx_ent],
                computation_bindings=[bind],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="KeyedProjection",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(KeyedProjection.key)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "keyed_projection_duplicate_source_alias",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let clip1 = mk_sample_entity("Tb" + tag + "KpC1")
        let clip2 = mk_sample_entity("Tb" + tag + "KpC2")
        let idx_ent = @axiom.Entity::new("Tb" + tag + "KpDupIdx", properties=[
          @axiom.Property::string("node_id"),
        ])
        let kp = @axiom.KeyedProjectionSpec::new(
          sources=[
            @axiom.KeyedProjectionSourceSpec::new(
              alias_name="clips",
              record_name=clip1.name,
            ),
            @axiom.KeyedProjectionSourceSpec::new(
              alias_name="clips",
              record_name=clip2.name,
            ),
          ],
          key_properties=["node_id"],
          callback_name="kp_dup_proj",
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("kp_dup_" + tag),
          target=@axiom.BindingTarget::Entity(idx_ent.name),
          spec=@axiom.ComputationSpec::KeyedProjection(kp),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_kp2_" + tag,
                entities=[clip1, clip2, idx_ent],
                computation_bindings=[bind],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::DuplicateName(
                kind="KeyedProjectionSource",
                ..
              ) => Some("SchemaError::DuplicateName(KeyedProjectionSource)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "keyed_projection_invalid_property_target",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let clip = mk_sample_entity("Tb" + tag + "KpTgtC")
        let host = @axiom.Entity::new("Tb" + tag + "KpTgtH", properties=[
          @axiom.Property::string("node_id"),
        ])
        let kp = @axiom.KeyedProjectionSpec::single_source(
          record_name=clip.name,
          key_properties=["node_id"],
          callback_name="kp_bad_tgt",
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("kp_tgt_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="node_id",
          ),
          spec=@axiom.ComputationSpec::KeyedProjection(kp),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_kp3_" + tag, entities=[clip, host], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some("SchemaError::InvalidComputation(KeyedProjection.target)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "record_state_machine_unknown_owned_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "RsmUnkO", properties=[
          @axiom.Property::string("status", nullable=true),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=["ghost_owned"],
          states=[@axiom.StateNodeSpec::new("init")],
          initial_state="init",
          transfers=[],
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("rsm_uo_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="status",
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_rsm1_" + tag, entities=[host], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="RecordStateMachine",
                ref_kind="Property",
                ..
              ) =>
                Some(
                  "SchemaError::UnknownReference(RecordStateMachine.owned_properties)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "record_state_machine_unowned_patch_field",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "RsmUnp", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::string("unowned_col", nullable=true),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=[],
          states=[
            @axiom.StateNodeSpec::new("s0"),
            @axiom.StateNodeSpec::new("s1"),
          ],
          initial_state="s0",
          transfers=[
            @axiom.RecordStateTransferSpec::new(
              current="s0",
              next="s1",
              trigger_record=@axiom.interaction_event_entity_name,
              target_id_path="payload.id",
              patch_fields=[
                @axiom.FieldPatchSpec::new(
                  property="unowned_col",
                  expr=@axiom.FieldPatchExpr::literal(Json::string("hack")),
                ),
              ],
            ),
          ],
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("rsm_unp_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="status",
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_rsm2_" + tag, entities=[host], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some(
                  "SchemaError::InvalidComputation(RecordStateMachine.unowned-patch)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "record_state_machine_non_int_version_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "RsmVer", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::string("ver_str", nullable=true),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=[],
          states=[@axiom.StateNodeSpec::new("s0")],
          initial_state="s0",
          transfers=[],
          version_property=Some("ver_str"),
        )
        let bind = @axiom.ComputationBinding::new(
          id=Some("rsm_ver_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="status",
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_rsm3_" + tag, entities=[host], computation_bindings=[
                bind,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidComputation(..) =>
                Some(
                  "SchemaError::InvalidComputation(RecordStateMachine.version_type)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "outbox_empty_topic",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "ObTop")
        let ob = @axiom.OutboxSpec::new(
          name="ob_empty_topic_" + tag,
          topic="",
          source_record=src.name,
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ob1_" + tag, entities=[src], outboxes=[
                ob,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidOutbox(..) =>
                Some("SchemaError::InvalidOutbox(empty-topic)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "outbox_empty_mutation_types",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "ObMut")
        let ob = @axiom.OutboxSpec::new(
          name="ob_empty_mut_" + tag,
          topic="orders.events",
          source_record=src.name,
          mutation_types=[],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ob2_" + tag, entities=[src], outboxes=[
                ob,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidOutbox(..) =>
                Some("SchemaError::InvalidOutbox(empty-mutations)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "outbox_invalid_retry_or_lease",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "ObCfg")
        let ob = match rng.next_int(3) {
          0 =>
            @axiom.OutboxSpec::new(
              name="ob_bad_ret_" + tag,
              topic="orders.events",
              source_record=src.name,
              max_retries=-1,
            )
          1 =>
            @axiom.OutboxSpec::new(
              name="ob_bad_bo_" + tag,
              topic="orders.events",
              source_record=src.name,
              retry_backoff_ms=0L,
            )
          _ =>
            @axiom.OutboxSpec::new(
              name="ob_bad_ls_" + tag,
              topic="orders.events",
              source_record=src.name,
              lease_timeout_ms=0L,
            )
        }
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ob3_" + tag, entities=[src], outboxes=[
                ob,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidOutbox(..) =>
                Some("SchemaError::InvalidOutbox(retry-backoff-lease)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "outbox_unknown_payload_field",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let src = mk_sample_entity("Tb" + tag + "ObFld")
        let ob = @axiom.OutboxSpec::new(
          name="ob_ghost_fld_" + tag,
          topic="orders.events",
          source_record=src.name,
          payload_fields=["nonexistent_field"],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ob4_" + tag, entities=[src], outboxes=[
                ob,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="OutboxSpec",
                ref_kind="Property",
                ..
              ) => Some("SchemaError::UnknownReference(OutboxSpec.payload)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "scheduled_trigger_invalid_due_at_type",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "StDue", properties=[
          @axiom.Property::string("due_str"),
        ])
        let st = @axiom.ScheduledTriggerSpec::new(
          name="st_bad_due_" + tag,
          host_entity=host.name,
          due_at_property="due_str",
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_st1_" + tag, entities=[host], scheduled_triggers=[
                st,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidScheduledTrigger(..) =>
                Some("SchemaError::InvalidScheduledTrigger(due_at_type)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "scheduled_trigger_non_int_fence",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "StFnc", properties=[
          @axiom.Property::timestamp("due_at"),
          @axiom.Property::string("fence_str"),
        ])
        let st = @axiom.ScheduledTriggerSpec::new(
          name="st_bad_fence_" + tag,
          host_entity=host.name,
          due_at_property="due_at",
          fence_property=Some("fence_str"),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_st2_" + tag, entities=[host], scheduled_triggers=[
                st,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidScheduledTrigger(..) =>
                Some("SchemaError::InvalidScheduledTrigger(fence_type)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "scheduled_trigger_unknown_patch_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "StPat", properties=[
          @axiom.Property::timestamp("due_at"),
        ])
        let st = @axiom.ScheduledTriggerSpec::new(
          name="st_bad_patch_" + tag,
          host_entity=host.name,
          due_at_property="due_at",
          on_due_patches=[
            @axiom.FieldPatchSpec::new(
              property="ghost_status",
              expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_st3_" + tag, entities=[host], scheduled_triggers=[
                st,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="ScheduledTriggerSpec",
                ref_kind="Property",
                ..
              ) =>
                Some(
                  "SchemaError::UnknownReference(ScheduledTriggerSpec.patch)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_non_int_attempt_fence",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpFType", properties=[
          @axiom.Property::string("attempt_fence"),
        ])
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_bad_ftype_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ep1_" + tag, entities=[host], external_processes=[
                ep,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some("SchemaError::InvalidExternalProcess(fence_type)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_trigger_state_without_state_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpNoSp", properties=[
          @axiom.Property::int("attempt_fence"),
        ])
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_no_sp_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
          trigger_state=Some("running"),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ep2_" + tag, entities=[host], external_processes=[
                ep,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some("SchemaError::InvalidExternalProcess(missing_state_prop)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_non_positive_timeout",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpTo", properties=[
          @axiom.Property::int("attempt_fence"),
        ])
        let ep = if rng.next_bool() {
          @axiom.ExternalProcessSpec::new(
            name="ep_bad_to_" + tag,
            host_entity=host.name,
            attempt_fence_property="attempt_fence",
            outbox_topic="ep.jobs",
            timeout_ms=Some(0L),
          )
        } else {
          @axiom.ExternalProcessSpec::new(
            name="ep_bad_top_" + tag,
            host_entity=host.name,
            attempt_fence_property="attempt_fence",
            outbox_topic="",
          )
        }
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ep3_" + tag, entities=[host], external_processes=[
                ep,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some("SchemaError::InvalidExternalProcess(timeout-or-topic)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_coowned_undeclared_trigger_state",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpCoTr", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::int("attempt_fence"),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=[],
          states=[
            @axiom.StateNodeSpec::new("draft"),
            @axiom.StateNodeSpec::new("running"),
            @axiom.StateNodeSpec::new("done"),
          ],
          initial_state="draft",
          transfers=[],
        )
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_co_tr_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
          state_property=Some("status"),
          trigger_state=Some("phantom_state"),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_ep4_" + tag,
                entities=[host],
                computation_bindings=[
                  @axiom.ComputationBinding::new(
                    id=Some("rsm_co_tr_" + tag),
                    target=@axiom.BindingTarget::Property(
                      record=host.name,
                      property="status",
                    ),
                    spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
                  ),
                ],
                external_processes=[ep],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some("SchemaError::InvalidExternalProcess(coowned-trigger)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_coowned_invalid_settlement_state",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpCoSt", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::int("attempt_fence"),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=[],
          states=[
            @axiom.StateNodeSpec::new("draft"),
            @axiom.StateNodeSpec::new("running"),
            @axiom.StateNodeSpec::new("done"),
          ],
          initial_state="draft",
          transfers=[],
        )
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_co_st_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
          state_property=Some("status"),
          trigger_state=Some("running"),
          on_completed=[
            @axiom.FieldPatchSpec::new(
              property="status",
              expr=if rng.next_bool() {
                @axiom.FieldPatchExpr::literal(Json::string("undeclared_fin"))
              } else {
                @axiom.FieldPatchExpr::Null
              },
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_ep5_" + tag,
                entities=[host],
                computation_bindings=[
                  @axiom.ComputationBinding::new(
                    id=Some("rsm_co_st_" + tag),
                    target=@axiom.BindingTarget::Property(
                      record=host.name,
                      property="status",
                    ),
                    spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
                  ),
                ],
                external_processes=[ep],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some("SchemaError::InvalidExternalProcess(coowned-settlement)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_coowned_state_dynamic_outcome_path",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpDynSt", properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::string("hint", nullable=true),
          @axiom.Property::int("attempt_fence"),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=[],
          states=[
            @axiom.StateNodeSpec::new("draft"),
            @axiom.StateNodeSpec::new("running"),
            @axiom.StateNodeSpec::new("done"),
          ],
          initial_state="draft",
          transfers=[],
        )
        let bad_state_expr = match rng.next_int(3) {
          0 => @axiom.FieldPatchExpr::OutcomePath("next_state")
          1 =>
            @axiom.FieldPatchExpr::If(
              cond=@axiom.ScalarExpr::eq(
                @axiom.ScalarExpr::col("hint"),
                @axiom.ScalarExpr::str("fast"),
              ),
              then_expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
              else_expr=@axiom.FieldPatchExpr::OutcomePath("fallback_state"),
            )
          _ =>
            @axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::If(
                cond=@axiom.ScalarExpr::eq(
                  @axiom.ScalarExpr::col("hint"),
                  @axiom.ScalarExpr::str("fast"),
                ),
                then_expr=@axiom.ScalarExpr::StringLit("done"),
                else_expr=@axiom.ScalarExpr::StringLit("undeclared_branch"),
              ),
            )
        }
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_dyn_st_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
          state_property=Some("status"),
          trigger_state=Some("running"),
          on_completed=[
            @axiom.FieldPatchSpec::new(property="status", expr=bad_state_expr),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new(
                "m_ep_dyn_" + tag,
                entities=[host],
                computation_bindings=[
                  @axiom.ComputationBinding::new(
                    id=Some("rsm_dyn_st_" + tag),
                    target=@axiom.BindingTarget::Property(
                      record=host.name,
                      property="status",
                    ),
                    spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
                  ),
                ],
                external_processes=[ep],
              ),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::InvalidExternalProcess(..) =>
                Some(
                  "SchemaError::InvalidExternalProcess(coowned-dynamic-state)",
                )
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "external_process_non_state_patch_duplicate_owner",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpOwn", properties=[
          @axiom.Property::int("attempt_fence"),
          @axiom.Property::int("result_metric", nullable=true),
        ])
        let src = @axiom.Entity::new("Tb" + tag + "EpOwnSrc", properties=[
          @axiom.Property::string("host_id"),
        ])
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_own_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.own",
          on_completed=[
            @axiom.FieldPatchSpec::new(
              property="result_metric",
              expr=@axiom.FieldPatchExpr::literal(Json::number(1.0)),
            ),
          ],
        )
        let competing = @axiom.ComputationBinding::new(
          id=Some("cnt_conflict_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="result_metric",
          ),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name=src.name),
          ),
          join_key=Some(
            @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
              @axiom.KeyEquiJoinPair::new(
                host_property="id",
                source_property="host_id",
              ),
            ]),
          ),
        )
        let mods = if rng.next_bool() {
          [
            @axiom.SchemaModule::new(
              "m_ep_own1_" + tag,
              entities=[host, src],
              computation_bindings=[competing],
              external_processes=[ep],
            ),
          ]
        } else {
          [
            @axiom.SchemaModule::new("m_ep_own_e_" + tag, entities=[host, src]),
            @axiom.SchemaModule::new("m_ep_own_p_" + tag, external_processes=[
              ep,
            ]),
            @axiom.SchemaModule::new("m_ep_own_c_" + tag, computation_bindings=[
              competing,
            ]),
          ]
        }
        expect_schema_error(() => compile_modules_with(sur, tag, mods), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::DuplicateDerivedOwner(..) =>
              Some("SchemaError::DuplicateDerivedOwner(ep-non-state-patch)")
            _ => None
          }
        })
      }),
    },
    {
      name: "scheduled_trigger_on_due_patch_duplicate_owner",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "StOwn", properties=[
          @axiom.Property::timestamp("due_at"),
          @axiom.Property::int("due_counter", nullable=true),
        ])
        let src = @axiom.Entity::new("Tb" + tag + "StOwnSrc", properties=[
          @axiom.Property::string("host_id"),
        ])
        let st = @axiom.ScheduledTriggerSpec::new(
          name="st_own_" + tag,
          host_entity=host.name,
          due_at_property="due_at",
          on_due_patches=[
            @axiom.FieldPatchSpec::new(
              property="due_counter",
              expr=@axiom.FieldPatchExpr::IncrementInt(
                field="due_counter",
                delta=1L,
              ),
            ),
          ],
        )
        let competing = @axiom.ComputationBinding::new(
          id=Some("st_cnt_conflict_" + tag),
          target=@axiom.BindingTarget::Property(
            record=host.name,
            property="due_counter",
          ),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name=src.name),
          ),
          join_key=Some(
            @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
              @axiom.KeyEquiJoinPair::new(
                host_property="id",
                source_property="host_id",
              ),
            ]),
          ),
        )
        let mods = if rng.next_bool() {
          [
            @axiom.SchemaModule::new(
              "m_st_own1_" + tag,
              entities=[host, src],
              computation_bindings=[competing],
              scheduled_triggers=[st],
            ),
          ]
        } else {
          [
            @axiom.SchemaModule::new("m_st_own_e_" + tag, entities=[host, src]),
            @axiom.SchemaModule::new("m_st_own_t_" + tag, scheduled_triggers=[
              st,
            ]),
            @axiom.SchemaModule::new("m_st_own_c_" + tag, computation_bindings=[
              competing,
            ]),
          ]
        }
        expect_schema_error(() => compile_modules_with(sur, tag, mods), fn(
          err,
        ) {
          match err {
            @axiom.SchemaError::DuplicateDerivedOwner(..) =>
              Some("SchemaError::DuplicateDerivedOwner(st-on-due-patch)")
            _ => None
          }
        })
      }),
    },
    {
      name: "external_process_unknown_patch_property",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let host = @axiom.Entity::new("Tb" + tag + "EpUnkP", properties=[
          @axiom.Property::int("attempt_fence"),
        ])
        let ep = @axiom.ExternalProcessSpec::new(
          name="ep_unk_p_" + tag,
          host_entity=host.name,
          attempt_fence_property="attempt_fence",
          outbox_topic="ep.jobs",
          on_completed=[
            @axiom.FieldPatchSpec::new(
              property="ghost_output",
              expr=@axiom.FieldPatchExpr::OutcomePath("val"),
            ),
          ],
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_ep6_" + tag, entities=[host], external_processes=[
                ep,
              ]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="ExternalProcessSpec",
                ref_kind="Property",
                ..
              ) =>
                Some("SchemaError::UnknownReference(ExternalProcessSpec.patch)")
              _ => None
            }
          },
        )
      }),
    },
    {
      name: "policy_binding_unknown_interaction",
      phase: "compile",
      run: TabooRunner::Sync(fn(sur, _rng, tag) {
        let pb = @axiom.PolicyBinding::new(
          interaction_name="ghost_inter_" + tag,
          conditions=@axiom.Conditions::single(
            @axiom.Condition::new("c_" + tag, handler_name=Some("always_ok")),
          ),
        )
        expect_schema_error(
          () => {
            compile_modules_with(sur, tag, [
              @axiom.SchemaModule::new("m_pb_" + tag, policy_bindings=[pb]),
            ])
          },
          fn(err) {
            match err {
              @axiom.SchemaError::UnknownReference(
                owner_kind="PolicyBinding",
                ref_kind="Interaction",
                ..
              ) =>
                Some("SchemaError::UnknownReference(PolicyBinding.Interaction)")
              _ => None
            }
          },
        )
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
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              x.name,
              Map([
                ("label", @axiom.SqlValue::Text("x")),
                ("score", @axiom.SqlValue::Int(10L)),
                ("shade", @axiom.SqlValue::Text("dark")),
              ]),
            )
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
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
          let created = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              hname,
              Map([
                ("label", @axiom.SqlValue::Text("a")),
                ("score", @axiom.SqlValue::Int(1L)),
              ]),
            )
          let rid = created.id().unwrap()
          // Updating an unrelated key (`score`) must NOT fire transition
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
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
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .update_fact(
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
    // 3. Well-formed RecordStateMachine + ExternalProcess co-owning state_property dispatches & settles end-to-end
    {
      name: "legal_twin_record_state_machine_and_external_process",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let job_name = "Lg" + tag + "EpJob"
        let start_name = "lg" + tag + "start"
        let proc_name = "lg" + tag + "proc"
        let job_ent = @axiom.Entity::new(job_name, properties=[
          @axiom.Property::string("status", nullable=true),
          @axiom.Property::int(
            "attempt_fence",
            default_value=Some(
              @axiom.DefaultValueSpec::literal(Json::number(0.0)),
            ),
          ),
          @axiom.Property::string("result_note", nullable=true),
        ])
        let rsm = @axiom.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=["result_note"],
          states=[
            @axiom.StateNodeSpec::new("draft"),
            @axiom.StateNodeSpec::new("running"),
            @axiom.StateNodeSpec::new("done"),
          ],
          initial_state="draft",
          transfers=[
            @axiom.RecordStateTransferSpec::new(
              current="draft",
              next="running",
              trigger_record=@axiom.interaction_event_entity_name,
              target_id_path="payload.job_id",
              trigger_mutation=@axiom.MutationEventKind::Create,
              trigger_match=Some(
                @axiom.BoolExp::atom(
                  "interaction_name",
                  @axiom.MatchOp::eq(Json::string(start_name)),
                ),
              ),
            ),
          ],
        )
        let ep = @axiom.ExternalProcessSpec::new(
          name=proc_name,
          host_entity=job_name,
          attempt_fence_property="attempt_fence",
          outbox_topic="lg." + tag + ".jobs",
          state_property=Some("status"),
          trigger_state=Some("running"),
          on_completed=[
            @axiom.FieldPatchSpec::new(
              property="status",
              expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
            ),
            @axiom.FieldPatchSpec::new(
              property="result_note",
              expr=@axiom.FieldPatchExpr::OutcomePath("note"),
            ),
          ],
        )
        let start_inter = @axiom.Interaction::public(
          name=start_name,
          action=@axiom.Action::new(
            start_name,
            kind=@axiom.ActionKind::Custom(start_name),
          ),
        )
        let public_sur_inters = sur.interactions.map(fn(inter) {
          @axiom.Interaction::public(
            name=inter.name,
            action=inter.action,
            payload=inter.payload,
            data=inter.data,
            conditions=inter.conditions,
          )
        })
        let schema = @axiom.Schema::compile([
          @axiom.SchemaModule::new(
            "lg_sur_" + tag,
            entities=merge_entities(sur.entities, [job_ent]),
            relations=sur.relations,
            dictionaries=sur.dictionaries,
            event_sources=sur.event_sources,
            interactions=merge_interactions(public_sur_inters, [start_inter]),
            computation_bindings=[
              @axiom.ComputationBinding::new(
                id=Some("rsm_" + tag),
                target=@axiom.BindingTarget::Properties(
                  record=job_name,
                  properties=ReadOnlyArray::from_array(
                    rsm.all_owned_properties(),
                  ),
                ),
                spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
              ),
            ],
            external_processes=[ep],
          ),
        ]) catch {
          err => return Err("Schema::compile failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        let outbox = @axiom.OutboxEngine::new(schema)
        let ep_engine = @axiom.ExternalProcessEngine::new(schema)
        outbox.attach(ctrl)
        ep_engine.attach(ctrl)
        ctrl.register_action(start_name, fn(_w, _i) { () })
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let rec = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(job_name, Map([]))
          let jid = rec.id().unwrap()
          let _ = ctrl.dispatch(
            start_name,
            @axiom.InteractionContext::new(
              payload=Map([("job_id", @axiom.SqlValue::Text(jid))]),
            ),
          )
          let outcome = @axiom.settle_external_process(
            ctrl,
            proc_name,
            jid,
            1L,
            @axiom.ExternalProcessOutcome::Completed(
              Map([("note", Json::string("ok"))]),
            ),
          )
          match outcome {
            @axiom.SettleOutcome::Applied(..) => {
              let after = ctrl
                .find_one(
                  job_name,
                  @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(jid)),
                )
                .unwrap()
              if after.get("status") == Some(@axiom.SqlValue::Text("done")) &&
                after.get("result_note") == Some(@axiom.SqlValue::Text("ok")) {
                Ok(())
              } else {
                Err("external process settlement did not converge status/note")
              }
            }
            other =>
              Err("unexpected settle outcome: " + @debug.to_string(other))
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
                  @axiom.MatchOp::ne(Json::string("archived")),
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
          let first = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              ename,
              Map([
                ("ns", @axiom.SqlValue::Text("prod")),
                ("k", @axiom.SqlValue::Text("one")),
                ("alias", @axiom.SqlValue::Text("a1")),
                ("payload", @axiom.SqlValue::Text("kept")),
              ]),
            )
          // Duplicate natural key converges to original record id & payload
          let second = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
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
              let _ = ctrl
                .test_writer(@test_support.TestCap::mint())
                .create_fact(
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
            @axiom.MatchOp::gte(Json::number(50.0)),
          ),
        )
        let vip_active = @axiom.Entity::filtered(
          "Lg" + tag + "VipActiveItem",
          base_entity=active.name,
          match_exp=@axiom.BoolExp::atom(
            "label",
            @axiom.MatchOp::eq(Json::string("vip")),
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
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              base.name,
              Map([
                ("label", @axiom.SqlValue::Text("vip")),
                ("score", @axiom.SqlValue::Int(10L)),
              ]),
            )
          let r2 = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              base.name,
              Map([
                ("label", @axiom.SqlValue::Text("reg")),
                ("score", @axiom.SqlValue::Int(80L)),
              ]),
            )
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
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
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .update_fact(
                base.name,
                @axiom.MatchExp::Eq(
                  "id",
                  @axiom.SqlValue::Text(r2.id().unwrap()),
                ),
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
                    @axiom.MatchOp::gte(Json::number(2.0)),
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
          let p = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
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
    // 7. Multi-module Open Schema with Protected + PolicyBinding, Decimal + CheckConstraint + IndexSpec,
    //    KeyEquiJoin Count, ReadConsistency::Replica Get, Ephemeral without consumers, OutboxSpec & ScheduledTriggerSpec
    {
      name: "legal_twin_open_schema_protected_policy_and_cross_module_bindings",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let ws_name = "Lg" + tag + "Ws"
        let asset_name = "Lg" + tag + "Asset"
        let get_ws_name = "lg" + tag + "get_ws"
        let ping_eph_name = "lg" + tag + "ping_eph"
        let ws = @axiom.Entity::new(
          ws_name,
          properties=[
            @axiom.Property::string("name"),
            @axiom.Property::decimal("balance", precision=18, scale=4),
            @axiom.Property::int("asset_count"),
          ],
          check_constraints=[
            @axiom.CheckConstraint::new(
              "chk_balance_non_neg",
              @axiom.ScalarExpr::gte(
                @axiom.ScalarExpr::col("balance"),
                @axiom.ScalarExpr::int(0L),
              ),
            ),
          ],
          indexes=[@axiom.IndexSpec::new("idx_ws_name", ["name"])],
        )
        let asset = @axiom.Entity::new(asset_name, properties=[
          @axiom.Property::string("ws_id"),
          @axiom.Property::timestamp("due_at"),
          @axiom.Property::int("fence"),
          @axiom.Property::string(
            "state",
            default_value=Some(
              @axiom.DefaultValueSpec::literal(Json::string("active")),
            ),
          ),
        ])
        let get_ws_inter = @axiom.Interaction::new(
          name=get_ws_name,
          action=@axiom.Action::new(get_ws_name, kind=@axiom.ActionKind::Get),
          visibility=@axiom.InteractionVisibility::Protected,
          read_consistency=@axiom.ReadConsistency::Replica(
            max_staleness_ms=Some(1000L),
          ),
          data=Some(@axiom.Data::new(ws_name)),
        )
        let ping_eph_inter = @axiom.Interaction::public(
          name=ping_eph_name,
          action=@axiom.Action::new(ping_eph_name, kind=@axiom.ActionKind::Get),
          persistence=@axiom.EventPersistence::Ephemeral,
        )
        let mod_core = @axiom.SchemaModule::new(
          "lg_v2_core_" + tag,
          entities=[ws, asset],
          interactions=[get_ws_inter, ping_eph_inter],
        )
        let mod_rules = @axiom.SchemaModule::new(
          "lg_v2_rules_" + tag,
          policy_bindings=[
            @axiom.PolicyBinding::new(
              interaction_name=get_ws_name,
              conditions=@axiom.Conditions::single(
                @axiom.Condition::new(
                  "allow_member_" + tag,
                  handler_name=Some("allow_member"),
                ),
              ),
            ),
          ],
          computation_bindings=[
            @axiom.ComputationBinding::new(
              id=Some("ws_asset_cnt_" + tag),
              target=@axiom.BindingTarget::Property(
                record=ws_name,
                property="asset_count",
              ),
              spec=@axiom.ComputationSpec::Count(
                @axiom.CountSpec::new(record_name=asset_name),
              ),
              join_key=Some(
                @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
                  @axiom.KeyEquiJoinPair::new(
                    host_property="id",
                    source_property="ws_id",
                  ),
                ]),
              ),
            ),
          ],
          outboxes=[
            @axiom.OutboxSpec::new(
              name="lg_ob_" + tag,
              topic="lg.asset.created",
              source_record=asset_name,
              mutation_types=[@axiom.MutationEventKind::Create],
              payload_fields=["ws_id", "state"],
            ),
          ],
          scheduled_triggers=[
            @axiom.ScheduledTriggerSpec::new(
              name="lg_st_" + tag,
              host_entity=asset_name,
              due_at_property="due_at",
              fence_property=Some("fence"),
              on_due_patches=[
                @axiom.FieldPatchSpec::new(
                  property="state",
                  expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
                ),
              ],
            ),
          ],
        )
        let mod_tenant_policy = @axiom.SchemaModule::new(
          "lg_v2_tenant_" + tag,
          policy_bindings=[
            @axiom.PolicyBinding::new(
              interaction_name=get_ws_name,
              conditions=@axiom.Conditions::single(
                @axiom.Condition::new(
                  "allow_tenant_" + tag,
                  handler_name=Some("allow_tenant"),
                ),
              ),
            ),
          ],
        )
        let schema = compile_modules_with(sur, tag, [
          mod_core, mod_rules, mod_tenant_policy,
        ]) catch {
          err => return Err("Schema::compile failed: " + @debug.to_string(err))
        }
        match schema.plan().find_interaction_plan(get_ws_name) {
          Some(ip) =>
            if ip.execution_mode != @axiom.ExecutionMode::ReadOnlyQuery ||
              !ip.route_to_read_replica {
              return Err("GetWorkspace did not infer ReadOnlyQuery + replica")
            }
          None => return Err("missing plan for GetWorkspace")
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(schema),
        )
        ctrl.register_condition("allow_member", fn(ctx) {
          ctx.interaction_ctx.payload.get("role") ==
          Some(@axiom.SqlValue::Text("member"))
        })
        ctrl.register_condition("allow_tenant", fn(ctx) {
          ctx.interaction_ctx.payload.get("tenant") ==
          Some(@axiom.SqlValue::Text("acme"))
        })
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let bal_ok = @axiom.DecimalValue::from_string("100.2500") catch {
            err => return Err("decimal parse failed: " + @debug.to_string(err))
          }
          let ws_row = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              ws_name,
              Map([
                ("name", @axiom.SqlValue::Text("alpha")),
                ("balance", @axiom.SqlValue::Decimal(bal_ok)),
              ]),
            )
          let wid = ws_row.id().unwrap()
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              asset_name,
              Map([
                ("ws_id", @axiom.SqlValue::Text(wid)),
                ("due_at", @axiom.SqlValue::Int(1700000000000L)),
                ("fence", @axiom.SqlValue::Int(1L)),
              ]),
            )
          let ws_after = ctrl
            .find_one(
              ws_name,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(wid)),
            )
            .unwrap()
          if ws_after.get("asset_count") != Some(@axiom.SqlValue::Int(1L)) {
            return Err("KeyEquiJoin Count did not converge to 1")
          }
          // CheckConstraint must reject negative Decimal balance
          let bal_neg = @axiom.DecimalValue::from_string("-1.0000") catch {
            err => return Err("decimal parse failed: " + @debug.to_string(err))
          }
          let mut saw_chk = false
          try {
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .create_fact(
                ws_name,
                Map([
                  ("name", @axiom.SqlValue::Text("neg")),
                  ("balance", @axiom.SqlValue::Decimal(bal_neg)),
                ]),
              )
          } catch {
            @axiom.RuntimeError::Storage(
              @axiom.StorageError::CheckConstraintViolation(..),
            ) => saw_chk = true
            _ => ()
          }
          if !saw_chk {
            return Err("CheckConstraint did not reject negative Decimal")
          }
          // PolicyBinding AND conjunction must deny partial credentials and allow full credentials
          let mut denied_guest = false
          try {
            let _ = ctrl.dispatch(
              get_ws_name,
              @axiom.InteractionContext::new(
                payload=Map([
                  ("role", @axiom.SqlValue::Text("guest")),
                  ("tenant", @axiom.SqlValue::Text("acme")),
                ]),
              ),
            )
          } catch {
            @axiom.RuntimeError::AdmissionDenied(..) => denied_guest = true
            _ => ()
          }
          let mut denied_wrong_tenant = false
          try {
            let _ = ctrl.dispatch(
              get_ws_name,
              @axiom.InteractionContext::new(
                payload=Map([
                  ("role", @axiom.SqlValue::Text("member")),
                  ("tenant", @axiom.SqlValue::Text("other")),
                ]),
              ),
            )
          } catch {
            @axiom.RuntimeError::AdmissionDenied(..) =>
              denied_wrong_tenant = true
            _ => ()
          }
          if !denied_guest || !denied_wrong_tenant {
            return Err(
              "PolicyBinding AND conjunction failed to deny unauthorized caller",
            )
          }
          let ok_res = ctrl.dispatch(
            get_ws_name,
            @axiom.InteractionContext::new(
              payload=Map([
                ("role", @axiom.SqlValue::Text("member")),
                ("tenant", @axiom.SqlValue::Text("acme")),
              ]),
            ),
          )
          if ok_res.data.length() == 1 {
            Ok(())
          } else {
            Err("expected 1 workspace row from ReadOnlyQuery Get")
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
    // 8. Multi-module Lookup (multi-column projection) + KeyedProjection end-to-end
    {
      name: "legal_twin_keyed_projection_and_lookup_open_schema",
      run: LegalTwinRunner::Async(async fn(sur, _rng, tag) {
        let ver_name = "Lg" + tag + "DocVer"
        let doc_name = "Lg" + tag + "Doc"
        let idx_name = "Lg" + tag + "DocIdx"
        let ver_ent = @axiom.Entity::new(ver_name, properties=[
          @axiom.Property::string("title"),
          @axiom.Property::string("mime"),
        ])
        let doc_ent = @axiom.Entity::new(doc_name, properties=[
          @axiom.Property::string("ver_id", nullable=true),
          @axiom.Property::string("disp_title", nullable=true),
          @axiom.Property::string("disp_mime", nullable=true),
        ])
        let idx_ent = @axiom.Entity::new(idx_name, properties=[
          @axiom.Property::string("doc_id"),
          @axiom.Property::string("disp_title", nullable=true),
        ])
        let mod_a = @axiom.SchemaModule::new("lg_kp_a_" + tag, entities=[
          ver_ent, doc_ent, idx_ent,
        ])
        let mod_b = @axiom.SchemaModule::new("lg_kp_b_" + tag, computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("lg_lk_" + tag),
            target=@axiom.BindingTarget::Properties(record=doc_name, properties=[
              "disp_title", "disp_mime",
            ]),
            spec=@axiom.ComputationSpec::Lookup(
              @axiom.LookupSpec::new(
                pointer_property="ver_id",
                target_entity=ver_name,
                projections=[
                  @axiom.LookupProjectionField::new(
                    host_property="disp_title",
                    target_property="title",
                  ),
                  @axiom.LookupProjectionField::new(
                    host_property="disp_mime",
                    target_property="mime",
                  ),
                ],
              ),
            ),
          ),
          @axiom.ComputationBinding::new(
            id=Some("lg_kp_" + tag),
            target=@axiom.BindingTarget::Entity(idx_name),
            spec=@axiom.ComputationSpec::KeyedProjection(
              @axiom.KeyedProjectionSpec::single_source(
                record_name=doc_name,
                key_properties=["doc_id"],
                callback_name="lg_doc_idx_cb",
                attribute_query=["disp_title"],
              ),
            ),
          ),
        ])
        let schema = compile_modules_with(sur, tag, [mod_a, mod_b]) catch {
          err => return Err("Schema::compile failed: " + @debug.to_string(err))
        }
        let db = @axiom.SqliteDriver::open_memory() catch {
          err => return Err("open_memory failed: " + @debug.to_string(err))
        }
        let cbs = @axiom.ComputationCallbacks::new()
        cbs.register_keyed_projection("lg_doc_idx_cb", fn(
          _ctx,
          _alias,
          rec,
          _deps,
        ) {
          let did = rec.id().unwrap()
          let dt = rec.get("disp_title").unwrap_or(@axiom.SqlValue::Null)
          [
            @axiom.TransformRowOutput::entity(
              Map([("doc_id", @axiom.SqlValue::Text(did)), ("disp_title", dt)]),
            ),
          ]
        })
        let ctrl = @axiom.Controller::new(
          schema,
          db,
          registry=@axiom.builtin_computation_registry(
            schema,
            callbacks=Some(cbs),
          ),
        )
        let res : Result[Unit, String] = try {
          ctrl.setup()
          let v1 = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              ver_name,
              Map([
                ("title", @axiom.SqlValue::Text("v1_title")),
                ("mime", @axiom.SqlValue::Text("video/mp4")),
              ]),
            )
          let vid = v1.id().unwrap()
          let d = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              doc_name,
              Map([("ver_id", @axiom.SqlValue::Text(vid))]),
            )
          let did = d.id().unwrap()
          let d_after = ctrl
            .find_one(
              doc_name,
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(did)),
            )
            .unwrap()
          let idx_rows = ctrl.find_records(idx_name)
          if d_after.get("disp_title") !=
            Some(@axiom.SqlValue::Text("v1_title")) ||
            d_after.get("disp_mime") != Some(@axiom.SqlValue::Text("video/mp4")) {
            Err("Lookup multi-column projection did not populate Doc")
          } else if idx_rows.length() != 1 ||
            idx_rows[0].get("disp_title") !=
            Some(@axiom.SqlValue::Text("v1_title")) {
            Err("KeyedProjection did not project Doc -> DocIdx")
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
/// Declaration taboo conformance & legal-twin fuzz matrix across
/// deterministic `mulberry32` random surrounding schemas (`AXIOM_TABOO_SEEDS`, default 40).
async test "declaration_taboo_fuzz random surrounding-schema taboo matrix and legal twins" {
  let seeds = parse_taboo_seeds()
  let report = run_declaration_taboo_matrix(seeds)
  assert_true(report.taboo_cells >= 80)
  assert_true(report.legal_twin_cells >= 8)
  let min_scenarios = if seeds >= 40 { 3500 } else { 80 }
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
/// Bad-truth sensitivity self-check proving the declaration taboo
/// oracle immediately fails whenever a taboo guard is bypassed, raises the wrong
/// error family, or over-tightens against a legal twin.
async test "declaration_taboo_fuzz bad-truth sensitivity self-check" {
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
    fault=EvalFaultInjection::WrongErrorFamily("cyclic_computation_dependency"),
    filter_cell=Some("cyclic_computation_dependency"),
  )
  assert_eq(r3.failures.length(), 1)
  assert_eq(r3.failures[0].cell_name, "cyclic_computation_dependency")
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

  // 6. Axiom v2 fault injections: swallowing / mismatching v2 guards and breaking v2 legal twins MUST fail
  let rv1 = run_declaration_taboo_matrix(
    2,
    fault=EvalFaultInjection::SwallowTabooGuard(
      "protected_interaction_missing_policy_fail_closed",
    ),
    filter_cell=Some("protected_interaction_missing_policy_fail_closed"),
  )
  assert_eq(rv1.total_scenarios, 2)
  assert_eq(rv1.passed_scenarios, 0)
  assert_eq(rv1.failures.length(), 2)
  assert_true(rv1.failures[0].detail.contains("silently accepted"))

  let rv2 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::SwallowTabooGuard(
      "cross_module_duplicate_owner_inline_vs_binding",
    ),
    filter_cell=Some("cross_module_duplicate_owner_inline_vs_binding"),
  )
  assert_eq(rv2.failures.length(), 1)
  assert_true(rv2.failures[0].detail.contains("silently accepted"))

  let rv3 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::WrongErrorFamily(
      "ephemeral_interaction_with_active_consumer",
    ),
    filter_cell=Some("ephemeral_interaction_with_active_consumer"),
  )
  assert_eq(rv3.failures.length(), 1)
  assert_true(rv3.failures[0].detail.contains("unexpected error variant"))

  let rv4 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::WrongErrorFamily(
      "external_process_coowned_invalid_settlement_state",
    ),
    filter_cell=Some("external_process_coowned_invalid_settlement_state"),
  )
  assert_eq(rv4.failures.length(), 1)
  assert_true(rv4.failures[0].detail.contains("unexpected error variant"))

  let rv5 = run_declaration_taboo_matrix(
    1,
    fault=EvalFaultInjection::BreakLegalTwin(
      "legal_twin_open_schema_protected_policy_and_cross_module_bindings",
    ),
    filter_cell=Some(
      "legal_twin_open_schema_protected_policy_and_cross_module_bindings",
    ),
  )
  assert_eq(rv5.failures.length(), 1)
  assert_eq(rv5.failures[0].cell_kind, "legal_twin")

  // 7. Live un-injected Schema::compile probes verifying v2 oracle sensitivity
  // 7a. Valid Public interaction passed to a taboo expecting UnprotectedInteraction -> SilentlyAccepted -> Err
  let bad_v2_public_taboo : TabooCell = {
    name: "probe_v2_public_silently_accepted",
    phase: "compile",
    run: TabooRunner::Sync(fn(s, _r, t) {
      let ok_inter = @axiom.Interaction::public(
        name="probe_pub_" + t,
        action=@axiom.Action::new("probe_pub_" + t, kind=@axiom.ActionKind::Get),
      )
      expect_schema_error(
        () => {
          compile_modules_with(s, t, [
            @axiom.SchemaModule::new("m_pr1_" + t, interactions=[ok_inter]),
          ])
        },
        fn(err) {
          match err {
            @axiom.SchemaError::UnprotectedInteraction(..) =>
              Some("UnprotectedInteraction")
            _ => None
          }
        },
      )
    }),
  }
  let pv1 = evaluate_taboo_cell(
    bad_v2_public_taboo,
    sur,
    rng,
    "pv1",
    201,
    EvalFaultInjection::None,
  )
  assert_true(pv1 is Err(_))
  match pv1 {
    Err(f) => {
      assert_eq(f.seed, 201)
      assert_true(f.detail.contains("silently accepted"))
    }
    Ok(_) => fail("expected Err for silently accepted v2 compile probe")
  }

  // 7b. Protected fail-closed error passed to a taboo expecting CyclicDependency -> RejectedUnexpected -> Err
  let bad_v2_variant_taboo : TabooCell = {
    name: "probe_v2_wrong_error_variant",
    phase: "compile",
    run: TabooRunner::Sync(fn(s, _r, t) {
      let naked = @axiom.Interaction::new(
        name="probe_prot_" + t,
        action=@axiom.Action::new(
          "probe_prot_" + t,
          kind=@axiom.ActionKind::Create,
        ),
        visibility=@axiom.InteractionVisibility::Protected,
      )
      expect_schema_error(
        () => {
          compile_modules_with(s, t, [
            @axiom.SchemaModule::new("m_pr2_" + t, interactions=[naked]),
          ])
        },
        fn(err) {
          match err {
            @axiom.SchemaError::CyclicDependency(..) => Some("CyclicDependency")
            _ => None
          }
        },
      )
    }),
  }
  let pv2 = evaluate_taboo_cell(
    bad_v2_variant_taboo,
    sur,
    rng,
    "pv2",
    202,
    EvalFaultInjection::None,
  )
  assert_true(pv2 is Err(_))
  match pv2 {
    Err(f) => {
      assert_eq(f.seed, 202)
      assert_true(f.detail.contains("unexpected error variant"))
    }
    Ok(_) => fail("expected Err for wrong v2 error variant probe")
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
/// Registry and typed signature audit for declaration taboos that
/// exist in dynamically-typed TypeScript `interaqt` but are eliminated at compile
/// time by MoonBit's strong static type system and closed ADTs.
test "compile-time unrepresentable taboo registry and static type-signature audit" {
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
    @axiom.DefaultValueSpec::literal(Json::string("user")),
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
    @axiom.MatchOp::eq(Json::string("published")),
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
