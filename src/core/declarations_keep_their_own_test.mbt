///|
/// A declaration is written with arrays and JSON the application may keep, and answers questions
/// with arrays. Neither is the one it holds: every constructor that takes a container copies it,
/// and every function that gives an array gives one of its own.

///|
/// The containers a declaration is written with. `later` changes them all; the one numbered
/// `empty` is empty from the start.
priv struct Kept {
  later : Array[() -> Unit]
  empty : Int32
}

///|
fn[T] Kept::array(self : Kept, items : Array[T]) -> Array[T] {
  if self.later.length() == self.empty {
    items.clear()
  }
  self.later.push(() => items.clear())
  items
}

///|
fn Kept::names(self : Kept) -> Array[String] {
  self.array(["a", "b"])
}

///|
fn Kept::json(self : Kept) -> Json {
  Json::array(self.array([Json::string("a")]))
}

///|
/// `make` is called with containers that are changed afterwards: it has to be what it is when
/// nobody changes them. That each of them makes a difference is what the third part asks.
fn[T : Eq] row(
  name : String,
  make : (Kept) -> T raise,
) -> (String, () -> String raise) {
  let ask = () => {
    let kept : Kept = { later: [], empty: -1, }
    let given = make(kept)
    for change in kept.later {
      change()
    }
    let declared = make({ later: [], empty: -1, })
    if kept.later.is_empty() {
      return "\{name}: nothing was kept"
    }
    if given != declared {
      return "\{name}: follows"
    }
    for i in 0..<kept.later.length() {
      let missed = (make({ later: [], empty: i, }) == declared) catch {
        _ => false // without it the declaration is refused
      }
      if missed {
        return "\{name}: container \{i} makes no difference"
      }
    }
    ""
  }
  (name, ask)
}

///|
fn a_property() -> @core.Property {
  @core.Property::string("a")
}

///|
fn a_patch() -> @core.FieldPatchSpec {
  @core.FieldPatchSpec::new(property="a", expr=NowMs)
}

///|
fn a_pair() -> @core.KeyEquiJoinPair {
  @core.KeyEquiJoinPair::new(host_property="a", source_property="b")
}

///|
fn a_dep() -> @core.DataDepSpec {
  @core.DataDepSpec::new("d", DictionaryDep(dictionary_name="g"))
}

///|
fn a_lock() -> @core.AdmissionLockMode {
  RecordLock(record_name="A", id_path="id", attribute_query=[])
}

///|
fn an_interaction() -> @core.Interaction {
  @core.Interaction::internal(name="go", action=@core.Action::new("go"))
}

///|
fn a_host(name : String) -> @core.Entity {
  @core.Entity::new(name, properties=[a_property()])
}

///|
fn a_relation() -> @core.Relation {
  @core.Relation::new(
    source="A",
    source_property="bs",
    target="B",
    target_property="a_of",
    cardinality=OneToMany,
  )
}

///|
fn a_side_effect() -> @core.RecordMutationSideEffect {
  @core.RecordMutationSideEffect::new(
    name="s",
    record_name="A",
    handler_name="h",
  )
}

///|
let rows : Array[(String, () -> String raise)] = [
  row("JsonLiteral::new", k => @core.JsonLiteral::new(k.json())),
  row("MatchOp::eq", k => @core.MatchOp::eq(k.json())),
  row("MatchOp::ne", k => @core.MatchOp::ne(k.json())),
  row("MatchOp::gt", k => @core.MatchOp::gt(k.json())),
  row("MatchOp::gte", k => @core.MatchOp::gte(k.json())),
  row("MatchOp::lt", k => @core.MatchOp::lt(k.json())),
  row("MatchOp::lte", k => @core.MatchOp::lte(k.json())),
  row("MatchOp::in_", k => @core.MatchOp::in_(k.array([k.json()]))),
  row("MatchOp::not_in", k => @core.MatchOp::not_in(k.array([k.json()]))),
  row("DefaultValueSpec::literal", k => {
    @core.DefaultValueSpec::literal(k.json())
  }),
  row("FieldPatchExpr::literal", k => @core.FieldPatchExpr::literal(k.json())),
  row("BoolExp::hierarchy_match", k => {
    @core.BoolExp::hierarchy_match(parent_key="p", root_id=k.json())
  }),
  row("BoolExp::all", k => @core.BoolExp::all(k.array([@core.BoolExp::False]))),
  row("BoolExp::any", k => @core.BoolExp::any(k.array([@core.BoolExp::True]))),
  row("BoolExp::exists", k => {
    @core.BoolExp::exists(target_entity="A", join_pairs=k.array([a_pair()]))
  }),
  row("BoolExp::not_exists", k => {
    @core.BoolExp::not_exists(target_entity="A", join_pairs=k.array([a_pair()]))
  }),
  row("JoinKeySpec::equi_join", k => {
    @core.JoinKeySpec::equi_join(k.array([a_pair()]))
  }),
  row("AdmissionLockMode::hierarchy_lock", k => {
    @core.AdmissionLockMode::hierarchy_lock(
      record_name="A",
      parent_key="p",
      root_id_path="id",
      attribute_query=k.names(),
    )
  }),
  row("AdmissionLockMode::related_record_lock", k => {
    @core.AdmissionLockMode::related_record_lock(
      child_record_name="A",
      child_id_path="id",
      foreign_key_field="b",
      parent_record_name="B",
      child_attribute_query=k.names(),
      parent_attribute_query=k.names(),
    )
  }),
  row("AdmissionSnapshot::new", k => {
    @core.AdmissionSnapshot::new(k.array([a_lock()]))
  }),
  row("Condition::record_guard", k => {
    @core.Condition::record_guard(
      name="c",
      record_name="A",
      id_path="id",
      extra_locks=k.array([a_lock()]),
    )
  }),
  row("CountSpec::new", k => {
    @core.CountSpec::new(record_name="A", attribute_query=k.names())
  }),
  row("AnySpec::new", k => {
    @core.AnySpec::new(record_name="A", attribute_query=k.names())
  }),
  row("EverySpec::new", k => {
    @core.EverySpec::new(record_name="A", attribute_query=k.names())
  }),
  row("SummationSpec::new", k => {
    @core.SummationSpec::new(
      record_name="A",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("AverageSpec::new", k => {
    @core.AverageSpec::new(
      record_name="A",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("WeightedSummationSpec::new", k => {
    @core.WeightedSummationSpec::new(
      record_name="A",
      weight_field="w",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("MinSpec::new", k => {
    @core.MinSpec::new(
      record_name="A",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("MaxSpec::new", k => {
    @core.MaxSpec::new(
      record_name="A",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("LatestBySpec::new", k => {
    @core.LatestBySpec::new(
      record_name="A",
      order_field="o",
      value_field="v",
      attribute_query=k.names(),
    )
  }),
  row("CustomComputationSpec::new", k => {
    @core.CustomComputationSpec::new(
      name="c",
      data_deps=k.array([a_dep()]),
      event_deps=k.array([@core.EventDepSpec::new("e", "A")]),
      attribute_query=k.names(),
      config=Some(k.json()),
    )
  }),
  row("CustomPropertyTypeDesc::new", k => {
    @core.CustomPropertyTypeDesc::new(
      "t",
      sqlite_type="TEXT",
      postgres_type="text",
      args=Some(k.json()),
    )
  }),
  row("DataPolicy::new", k => {
    @core.DataPolicy::new(attribute_query=k.names(), modifier=Some(k.json()))
  }),
  row("DictionaryComputationSpec::new", k => {
    @core.DictionaryComputationSpec::new(
      dictionary_name="d",
      callback_name="c",
      data_deps=k.array([a_dep()]),
    )
  }),
  row("RealTimeSpec::new", k => {
    @core.RealTimeSpec::new(
      callback_name="c",
      data_deps=k.array([a_dep()]),
      attribute_query=k.names(),
    )
  }),
  row("EventDepSpec::new", k => {
    @core.EventDepSpec::new(
      "e",
      "A",
      keys=k.names(),
      interaction_names=k.names(),
    )
  }),
  row("EventDepSpec::for_interactions", k => {
    @core.EventDepSpec::for_interactions("e", k.names(), keys=k.names())
  }),
  row("KeyedProjectionSourceSpec::new", k => {
    @core.KeyedProjectionSourceSpec::new(
      alias_name="s",
      record_name="A",
      attribute_query=k.names(),
    )
  }),
  row("KeyedProjectionSpec::new", k => {
    @core.KeyedProjectionSpec::new(
      sources=k.array([
        @core.KeyedProjectionSourceSpec::new(alias_name="s", record_name="A"),
      ]),
      key_properties=k.names(),
      callback_name="c",
      data_deps=k.array([a_dep()]),
    )
  }),
  row("KeyedProjectionSpec::single_source", k => {
    @core.KeyedProjectionSpec::single_source(
      record_name="A",
      key_properties=k.names(),
      callback_name="c",
      attribute_query=k.names(),
      data_deps=k.array([a_dep()]),
    )
  }),
  row("LookupProjectionField::new", k => {
    @core.LookupProjectionField::new(
      host_property="a",
      target_property="b",
      default_value=Some(k.json()),
    )
  }),
  row("LookupSpec::new", k => {
    @core.LookupSpec::new(
      pointer_property="p",
      target_entity="A",
      projections=k.array([
        @core.LookupProjectionField::new(host_property="a", target_property="b"),
      ]),
    )
  }),
  row("ScopedSequenceInitializer::new", k => {
    @core.ScopedSequenceInitializer::new(
      record_name="A",
      value_path="v",
      scope_paths=k.array([("a", "b")]),
    )
  }),
  row("ScopedSequenceSpec::new", k => {
    @core.ScopedSequenceSpec::new(
      name="s",
      scope=k.array([
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="a",
          scalar_type=String,
          path="a",
        ),
      ]),
    )
  }),
  row("StateTransferSpec::new", k => {
    @core.StateTransferSpec::new(
      current="x",
      next="y",
      trigger_record="A",
      target_id_path="id",
      trigger_keys=k.names(),
    )
  }),
  row("StateMachineSpec::new", k => {
    @core.StateMachineSpec::new(
      states=k.array([@core.StateNodeSpec::new("x")]),
      initial_state="x",
      transfers=k.array([
        @core.StateTransferSpec::new(
          current="x",
          next="x",
          trigger_record="A",
          target_id_path="id",
        ),
      ]),
    )
  }),
  row("RecordStateTransferSpec::new", k => {
    @core.RecordStateTransferSpec::new(
      current="x",
      next="y",
      trigger_record="A",
      target_id_path="id",
      from_states=k.names(),
      trigger_keys=k.names(),
      patch_fields=k.array([a_patch()]),
    )
  }),
  row("RecordStateTransferSpec::from_many", k => {
    @core.RecordStateTransferSpec::from_many(
      from_states=k.names(),
      next="y",
      trigger_record="A",
      target_id_path="id",
      trigger_keys=k.names(),
      patch_fields=k.array([a_patch()]),
    )
  }),
  row("RecordStateMachineSpec::new", k => {
    @core.RecordStateMachineSpec::new(
      state_property="s",
      states=k.array([@core.StateNodeSpec::new("x")]),
      initial_state="x",
      transfers=k.array([
        @core.RecordStateTransferSpec::new(
          current="x",
          next="x",
          trigger_record="A",
          target_id_path="id",
        ),
      ]),
      initial_state_rules=k.array([(@core.BoolExp::True, "x")]),
      owned_properties=k.names(),
    )
  }),
  row("UniqueConstraint::new", k => @core.UniqueConstraint::new("u", k.names())),
  row("IndexSpec::new", k => @core.IndexSpec::new("i", k.names())),
  row("EntityIdentity::new", k => @core.EntityIdentity::new("i", k.names())),
  row("Entity::new", k => {
    @core.Entity::new(
      "A",
      properties=k.array([a_property()]),
      constraints=k.array([@core.UniqueConstraint::new("u", ["a"])]),
      non_null_constraints=k.array([@core.NonNullConstraint::new("n", "a")]),
      check_constraints=k.array([
        @core.CheckConstraint::new("c", @core.ScalarExpr::bool_(true)),
      ]),
      indexes=k.array([@core.IndexSpec::new("i", ["a"])]),
    )
  }),
  row("Entity::filtered", k => {
    @core.Entity::filtered(
      "A",
      base_entity="B",
      match_exp=True,
      properties=k.array([a_property()]),
    )
  }),
  row("Entity::merged", k => {
    @core.Entity::merged(
      "A",
      input_entities=k.names(),
      common_properties=k.array([a_property()]),
    )
  }),
  row("MergedEntitySpec::new", k => {
    @core.MergedEntitySpec::new(
      input_entities=k.names(),
      common_properties=k.array([a_property()]),
    )
  }),
  row("MergedRelationSpec::new", k => {
    @core.MergedRelationSpec::new(
      input_relations=k.names(),
      common_properties=k.array([a_property()]),
    )
  }),
  row("Relation::new", k => {
    @core.Relation::new(
      source="A",
      source_property="bs",
      target="B",
      target_property="a",
      cardinality=OneToMany,
      properties=k.array([a_property()]),
      constraints=k.array([@core.UniqueConstraint::new("u", ["a"])]),
      check_constraints=k.array([
        @core.CheckConstraint::new("c", @core.ScalarExpr::bool_(true)),
      ]),
      indexes=k.array([@core.IndexSpec::new("i", ["a"])]),
    )
  }),
  row("Relation::merged", k => {
    @core.Relation::merged(
      name="AB",
      input_relations=k.names(),
      source="A",
      source_property="bs",
      target="B",
      target_property="a",
      cardinality=OneToMany,
      common_properties=k.array([a_property()]),
    )
  }),
  row("Payload::new", k => {
    @core.Payload::new(
      k.array([@core.PayloadItem::new("p", Scalar(@core.ScalarType::String))]),
    )
  }),
  row("RecordMutationSideEffect::new", k => {
    @core.RecordMutationSideEffect::new(
      name="s",
      record_name="A",
      handler_name="h",
      mutation_types=k.array([@core.MutationEventKind::Delete]),
    )
  }),
  row("OutboxSpec::new", k => {
    @core.OutboxSpec::new(
      name="o",
      topic="t",
      source_record="A",
      mutation_types=k.array([@core.MutationEventKind::Delete]),
      interaction_names=k.names(),
      payload_fields=k.names(),
    )
  }),
  row("ScheduledTriggerSpec::new", k => {
    @core.ScheduledTriggerSpec::new(
      name="s",
      host_entity="A",
      due_at_property="d",
      on_due_patches=k.array([a_patch()]),
      payload_fields=k.names(),
    )
  }),
  row("ExternalProcessSpec::new", k => {
    @core.ExternalProcessSpec::new(
      name="p",
      host_entity="A",
      attempt_fence_property="f",
      outbox_topic="t",
      trigger_interaction_names=k.names(),
      input_projection=k.names(),
      on_started=k.array([a_patch()]),
      on_completed=k.array([a_patch()]),
      on_failed=k.array([a_patch()]),
      on_cancelled=k.array([a_patch()]),
      on_expired=k.array([a_patch()]),
      co_owned_properties=k.names(),
    )
  }),
  row("SchemaModule::new", k => {
    @core.SchemaModule::new(
      "m",
      entities=k.array([@core.Entity::new("A")]),
      relations=k.array([a_relation()]),
      dictionaries=k.array([
        @core.RealDictionary::new("d", @core.ScalarType::String),
      ]),
      event_sources=k.array([@core.EventSource::new("e", "A")]),
      interactions=k.array([an_interaction()]),
      side_effects=k.array([a_side_effect()]),
      custom_property_types=k.array([
        @core.CustomPropertyTypeDesc::new(
          "t",
          sqlite_type="TEXT",
          postgres_type="text",
        ),
      ]),
      computation_bindings=k.array([
        @core.ComputationBinding::new(
          target=Global("d"),
          spec=Count(@core.CountSpec::new(record_name="A")),
        ),
      ]),
      policy_bindings=k.array([
        @core.PolicyBinding::new(
          interaction_name="go",
          conditions=Single(@core.Condition::new("c")),
        ),
      ]),
      outboxes=k.array([
        @core.OutboxSpec::new(name="o", topic="t", source_record="A"),
      ]),
      scheduled_triggers=k.array([
        @core.ScheduledTriggerSpec::new(
          name="s",
          host_entity="A",
          due_at_property="d",
        ),
      ]),
      external_processes=k.array([
        @core.ExternalProcessSpec::new(
          name="p",
          host_entity="A",
          attempt_fence_property="f",
          outbox_topic="t",
        ),
      ]),
    )
  }),
  row("Schema::new", k => {
    @core.Schema::new(
      entities=k.array([a_host("A"), a_host("B")]),
      relations=k.array([a_relation()]),
      dictionaries=k.array([
        @core.RealDictionary::new("d", @core.ScalarType::String),
      ]),
      event_sources=k.array([@core.EventSource::new("e", "A")]),
      interactions=k.array([an_interaction()]),
      side_effects=k.array([a_side_effect()]),
      custom_property_types=k.array([
        @core.CustomPropertyTypeDesc::new(
          "t",
          sqlite_type="TEXT",
          postgres_type="text",
        ),
      ]),
    )
  }),
  row("Schema::compile", k => {
    @core.Schema::compile(
      k.array([
        @core.SchemaModule::new("m", interactions=k.array([an_interaction()])),
      ]),
    )
  }),
  // The payload of a case takes a `ReadOnlyArray`: this is how an array becomes one.
  row("ReadOnlyArray::from_array", k => {
    @core.BindingTarget::Properties(
      record="A",
      properties=ReadOnlyArray::from_array(k.names()),
    )
  }),
]

///|
test "a declaration does not follow the containers it was written with" {
  assert_eq(rows.map(asked => (asked.1)()).filter(told => told != ""), [])
}

///|
/// The answer is emptied, and the question asked again.
fn[T : Eq] answer(
  name : String,
  ask : () -> Array[T],
) -> (String, () -> String) {
  let again = () => {
    let first = ask()
    let told = first.copy()
    first.clear()
    if told.is_empty() {
      "\{name}: gives nothing"
    } else if ask() != told {
      "\{name}: gives its own"
    } else {
      ""
    }
  }
  (name, again)
}

///|
test "a declaration does not follow the arrays it gave out" {
  let machine = @core.RecordStateMachineSpec::new(
    state_property="state",
    states=[@core.StateNodeSpec::new("x"), @core.StateNodeSpec::new("y")],
    initial_state="x",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="x",
        next="y",
        trigger_record="_InteractionEvent_",
        target_id_path="payload.id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("go")),
          ),
        ),
      ),
    ],
  )
  let entity = @core.Entity::new("Doc", properties=[
    @core.Property::string("state"),
    @core.Property::int("size", nullable=true),
    @core.Property::string(
      "mail",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Doc",
        subject_key_path="id",
      ),
    ),
  ])
  let joined = @core.Relation::new(
    source="Doc",
    source_property="parts",
    target="Part",
    target_property="doc",
    cardinality=OneToMany,
    properties=[a_property()],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m",
      entities=[
        entity,
        @core.Entity::new("Part", properties=[
          @core.Property::int("a"),
          @core.Property::string("doc_id"),
        ]),
        @core.Entity::new("Made", properties=[@core.Property::string("a")]),
      ],
      relations=[
        joined,
        @core.Relation::new(
          name=Some("Linked"),
          source="Doc",
          source_property="linked",
          target="Part",
          target_property="linked_to",
          cardinality=ManyToMany,
        ),
      ],
      interactions=[an_interaction()],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("doc_state"),
          target=Property(record="Doc", property="state"),
          spec=RecordStateMachine(machine),
        ),
        @core.ComputationBinding::new(
          id=Some("doc_size"),
          target=Property(record="Doc", property="size"),
          spec=Max(
            @core.MaxSpec::new(
              record_name="Part",
              value_field="a",
              join_key=Some(
                @core.JoinKeySpec::equi_join([
                  @core.KeyEquiJoinPair::new(
                    host_property="id",
                    source_property="doc_id",
                  ),
                ]),
              ),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("made"),
          target=Entity("Made"),
          spec=Transform(
            @core.TransformSpec::new(
              track=EventTrack(event_deps=[
                @core.EventDepSpec::new("went", "_InteractionEvent_"),
              ]),
              callback_name="made",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("linked"),
          target=Relation("Linked"),
          spec=Transform(
            @core.TransformSpec::new(
              track=EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("went", ["go"]),
              ]),
              callback_name="linked",
            ),
          ),
        ),
      ],
    ),
  ])
  let lookup = @core.LookupSpec::new(pointer_property="p", target_entity="A", projections=[
    @core.LookupProjectionField::new(host_property="a", target_property="b"),
  ])
  let named = @core.BoolExp::atom(
    "interaction_name",
    @core.MatchOp::in_([Json::string("go")]),
  )
  let plan = schema.plan
  let answers = [
    answer("canonical_target_properties", () => {
      @core.canonical_target_properties(["a"])
    }),
    answer("extract_constrained_interaction_names", () => {
      @core.extract_constrained_interaction_names(Some(named)).unwrap_or([])
    }),
    answer("BoolExp::referenced_keys", () => named.referenced_keys()),
    answer("ScalarExpr::referenced_columns", () => {
      @core.ScalarExpr::col("a").referenced_columns()
    }),
    answer("Entity::declared_properties", () => entity.declared_properties()),
    answer("Relation::declared_properties", () => joined.declared_properties()),
    answer("LookupSpec::owned_properties", () => lookup.owned_properties()),
    answer("RecordStateMachineSpec::all_owned_properties", () => {
      machine.all_owned_properties()
    }),
    answer("RecordStateTransferSpec::source_states", () => {
      machine.transfers[0].source_states()
    }),
    answer("Schema::entity_names", () => schema.entity_names()),
    answer("Schema::relation_names", () => schema.relation_names()),
    answer("Schema::derived_entities", () => schema.derived_entities()),
    answer("Schema::derived_relations", () => schema.derived_relations()),
    answer("Schema::derived_fields", () => schema.derived_fields()),
    answer("Schema::data_based_derived_fields", () => {
      schema.data_based_derived_fields()
    }),
    answer("Schema::insert_materialized_rsm_fields", () => {
      schema.insert_materialized_rsm_fields()
    }),
    answer("Schema::merged_record_owners", () => {
      schema.merged_record_owners("Doc")
    }),
    answer("Schema::non_wildcard_subscribers_for_interaction", () => {
      schema.non_wildcard_subscribers_for_interaction("go")
    }),
    answer("CompiledSchemaPlan::subscribers_for_interaction", () => {
      plan.subscribers_for_interaction("go")
    }),
    answer("CompiledSchemaPlan::wildcard_interaction_listeners", () => {
      plan.wildcard_interaction_listeners()
    }),
    answer("CompiledSchemaPlan::live_old_columns_for", () => {
      plan.live_old_columns_for("Part")
    }),
    answer("CompiledSchemaPlan::inferred_indexes_for", () => {
      plan.inferred_indexes_for("Part")
    }),
    answer("CompiledSchemaPlan::pii_bindings_for_subject", () => {
      plan.pii_bindings_for_subject("Doc")
    }),
  ]
  assert_eq(answers.map(asked => (asked.1)()).filter(told => told != ""), [])
}
