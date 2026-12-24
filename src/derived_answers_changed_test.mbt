///|
/// What the kernel worked out from the declarations it also tells the application: a computation
/// says what it depends on, the guard of the controller which columns guard a shared one. Each
/// answer is an array of its own: emptied, the next answer is what it was.

///|
fn dac_schema() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "answers",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("name", nullable=true),
          @core.Property::string("item_id", nullable=true),
          @core.Property::int("n", nullable=true),
          @core.Property::string("state", nullable=true),
          @core.Property::timestamp("at", nullable=true),
        ]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("host_id", nullable=true),
          @core.Property::int("v"),
          @core.Property::int("w"),
          @core.Property::boolean("ok"),
        ]),
        @core.Entity::new("Made", properties=[@core.Property::string("name")]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("state"),
          @core.Property::int("fence"),
          @core.Property::string("url", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("HostItems"),
          source="Host",
          source_property="items",
          target="Item",
          target_property="host",
          cardinality=OneToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("all", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::public(
          name="go",
          action=@core.Action::new("go", kind=@core.ActionKind::Create),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="render",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="render",
          trigger_match=Some(
            @core.BoolExp::atom(
              "state",
              @core.MatchOp::eq(Json::string("queued")),
            ),
          ),
          on_completed=[
            @core.FieldPatchSpec::new(property="url", expr=OutcomePath("url")),
          ],
          co_owned_properties=["url"],
        ),
      ],
    ),
  ])
}

///|
/// One computation of every kind, two of those that follow data or events.
fn dac_handles(
  schema : @core.Schema,
) -> Array[&@runtime.ComputationHandle] raise {
  let big = Some(@core.BoolExp::atom("v", @core.MatchOp::gt(Json::number(1.0))))
  let items = Some("items")
  let by_host = Some(
    @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(host_property="id", source_property="host_id"),
    ]),
  )
  let of_items = [
    @core.DataDepSpec::new(
      "items",
      RecordDep(record_name="Item", attribute_query=["v", "w"], match_exp=None),
    ),
  ]
  let went = [@core.EventDepSpec::for_interactions("went", ["go"])]
  let to_state = (next : String) => {
    @core.BoolExp::atom(
      "interaction_name",
      @core.MatchOp::eq(Json::string(next)),
    )
  }
  let states = [@core.StateNodeSpec::new("x"), @core.StateNodeSpec::new("y")]
  let n : @runtime.ComputationTarget = Property(entity="Host", property="n")
  let state : @runtime.ComputationTarget = Property(
    entity="Host",
    property="state",
  )
  let specs : Array[(@runtime.ComputationTarget, @core.ComputationSpec)] = [
    (
      n,
      Count(
        @core.CountSpec::new(
          record_name="Item",
          property_name=items,
          match_exp=big,
        ),
      ),
    ),
    (
      n,
      Summation(
        @core.SummationSpec::new(
          record_name="Item",
          value_field="v",
          property_name=items,
          match_exp=big,
        ),
      ),
    ),
    (
      n,
      WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="Item",
          weight_field="w",
          value_field="v",
          property_name=items,
        ),
      ),
    ),
    (
      n,
      Average(
        @core.AverageSpec::new(
          record_name="Item",
          value_field="v",
          property_name=items,
        ),
      ),
    ),
    (
      n,
      Every(
        @core.EverySpec::new(
          record_name="Item",
          property_name=items,
          match_exp=big,
        ),
      ),
    ),
    (
      n,
      Any(
        @core.AnySpec::new(
          record_name="Item",
          property_name=items,
          match_exp=big,
        ),
      ),
    ),
    (
      n,
      Min(
        @core.MinSpec::new(
          record_name="Item",
          value_field="v",
          join_key=by_host,
        ),
      ),
    ),
    (
      n,
      Max(
        @core.MaxSpec::new(
          record_name="Item",
          value_field="v",
          join_key=by_host,
        ),
      ),
    ),
    (
      n,
      LatestBy(
        @core.LatestBySpec::new(
          record_name="Item",
          order_field="v",
          value_field="w",
          join_key=by_host,
        ),
      ),
    ),
    (
      n,
      Lookup(
        @core.LookupSpec::new(
          pointer_property="item_id",
          target_entity="Item",
          projections=[
            @core.LookupProjectionField::new(
              host_property="n",
              target_property="v",
            ),
          ],
        ),
      ),
    ),
    (
      Entity("Made"),
      Transform(
        @core.TransformSpec::new(
          track=DataTrack(record_name="Item", attribute_query=["v"]),
          callback_name="c",
        ),
      ),
    ),
    (
      Entity("Made"),
      Transform(
        @core.TransformSpec::new(
          track=EventTrack(event_deps=ReadOnlyArray::from_array(went)),
          callback_name="c",
        ),
      ),
    ),
    (
      Entity("Made"),
      KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="Item",
          key_properties=["name"],
          callback_name="c",
          attribute_query=["v"],
        ),
      ),
    ),
    (
      state,
      StateMachine(
        @core.StateMachineSpec::new(states~, initial_state="x", transfers=[
          @core.StateTransferSpec::new(
            current="x",
            next="y",
            trigger_record="_InteractionEvent_",
            target_id_path="payload.id",
            trigger_match=Some(to_state("go")),
          ),
        ]),
      ),
    ),
    (
      state,
      RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="state",
          states~,
          initial_state="x",
          transfers=[
            @core.RecordStateTransferSpec::new(
              current="x",
              next="y",
              trigger_record="_InteractionEvent_",
              target_id_path="payload.id",
              trigger_match=Some(to_state("go")),
            ),
          ],
        ),
      ),
    ),
    (
      Property(entity="Host", property="at"),
      RealTime(@core.RealTimeSpec::new(callback_name="c", data_deps=of_items)),
    ),
    (
      n,
      ScopedSequence(
        @core.ScopedSequenceSpec::new(name="s", scope=[
          ScalarScope(name="name", scalar_type=String, path="name"),
        ]),
      ),
    ),
    (
      Global("all"),
      RealDictionary(
        @core.DictionaryComputationSpec::new(
          dictionary_name="all",
          callback_name="c",
          data_deps=of_items,
        ),
      ),
    ),
    (
      Entity("Made"),
      Custom(@core.CustomComputationSpec::new(name="c", data_deps=of_items)),
    ),
    (
      Entity("Made"),
      Custom(@core.CustomComputationSpec::new(name="c", event_deps=went)),
    ),
  ]
  let handles : Array[&@runtime.ComputationHandle] = []
  for i, spec in specs {
    handles.push(
      @computations.build_computation_handle(
        "handle_\{i}",
        spec.0,
        spec.1,
        schema=Some(schema),
      ),
    )
  }
  handles
}

///|
test "a computation asked for what it depends on gives an array of its own" {
  let handles = dac_handles(dac_schema())
  let followed : Array[String] = []
  let mut silent = 0
  for handle in handles {
    let records = ["Host", "Item", "_InteractionEvent_"]
    let ask = () => {
      [
        handle.data_dep_sources(),
        handle.event_dep_sources(),
        handle.event_interaction_names(),
        ..records.map(record => handle.watched_fields_for_source(record)),
      ]
    }
    let first = ask()
    let told = first.map(answer => answer.copy())
    if told[0].is_empty() && told[1].is_empty() {
      silent += 1
    }
    for answer in first {
      answer.clear()
    }
    for i, answer in ask() {
      if answer != told[i] {
        followed.push("\{handle.id()}: \{i}")
      }
    }
  }
  assert_eq((followed, silent, handles.length()), ([], 0, 20))
}

///|
test "the guard of a controller gives the columns of a shared one as an array of its own" {
  let guard_ = @runtime.DerivedFieldGuard::from_schema(dac_schema())
  let first = guard_.co_owned_guard_columns("Job", "url").unwrap()
  let told = first.copy()
  assert_true(told.length() > 0)
  first.clear()
  assert_eq(guard_.co_owned_guard_columns("Job", "url"), Some(told))
}

///|
test "a storage, a registry and a state machine give arrays of their own" {
  let schema = dac_schema()
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let order = storage.entity_creation_order()
  let told = order.copy()
  order.clear()
  assert_eq((storage.entity_creation_order(), told.length() > 0), (told, true))
  let registry = @runtime.ComputationRegistry::new()
  for handle in dac_handles(schema) {
    registry.register_declared_handle(handle)
  }
  registry.registered_handles().clear()
  assert_eq(registry.registered_handles().length(), 20)
}
