// A computation that owns `_isDeleted_` deletes the row by giving a true value, whichever way
// the value comes: at once, by a task, or through its context.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
priv enum AdrWay {
  AtOnce
  ByTask
  ByTaskThroughContext
}

///|
async fn adr_run(
  db : &@driver.DatabaseDriver,
  way : AdrWay,
  gives : @driver.SqlValue,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "adr",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::boolean(
            @core.hard_deletion_property_name,
            nullable=true,
          ),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("hosts", @core.ScalarType::Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("gone"),
          target=Property(
            record="Host",
            property=@core.hard_deletion_property_name,
          ),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="gone",
              data_deps=[
                @core.DataDepSpec::new(
                  "host",
                  RecordDep(
                    record_name="Host",
                    attribute_query=[],
                    match_exp=None,
                  ),
                ),
              ],
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("hosts"),
          target=Global("hosts"),
          spec=Count(@core.CountSpec::new(record_name="Host")),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(schema),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "gone",
      Property(entity="Host", property=@core.hard_deletion_property_name),
      data_dep_sources=["Host"],
      watched_properties=Map([("Host", ["text"])]),
      compute=(_ctx, _host) => {
        if way is AtOnce {
          Resolved(result=Json::null(), args=Json::null())
        } else {
          Async(args=Json::null(), freshness_key=None)
        }
      },
      async_return=async fn(rctx, _result, _args) {
        if way is ByTaskThroughContext {
          rctx.comp_ctx.update_owned_property(
            "Host",
            rctx.host_id.unwrap(),
            @core.hard_deletion_property_name,
            gives,
            [],
          )
          Mutations
        } else {
          Value(gives)
        }
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Host",
    Map([("id", css_text("h")), ("text", css_text("a"))]),
  )
  let delivered = if way is AtOnce {
    "Applied"
  } else {
    let _ = engine.complete_task_as_worker(db, "gone", 1L, Json::null())
    match engine.handle_async_return(ctrl, "gone", 1L) {
      Applied(post_commit_failures=[]) => "Applied"
      other => @debug.to_string(other)
    }
  }
  let again = if way is AtOnce {
    0L
  } else {
    engine.complete_task_as_worker(db, "gone", 1L, Json::null())
  }
  let left = if way is AtOnce {
    "none"
  } else {
    engine
    .find_task(db, "gone", 1L)
    .map(task => @debug.to_string(task.status))
    .unwrap_or("none")
  }
  let rows = ctrl.find_records("Host").length()
  let counted = @debug.to_string(ctrl.get_global_value("hosts"))
  "\{delivered}, then \{left}, taken again \{again}, \{rows} rows, counted \{counted}"
}

///|
async test "a true value for _isDeleted_ deletes the row whichever way it comes" {
  let ways : Array[AdrWay] = [AtOnce, ByTask, ByTaskThroughContext]
  for way in ways {
    let left = if way is AtOnce { "none" } else { "Applied" }
    css_on_both("adr_true", async fn(db) {
      assert_eq(
        adr_run(db, way, Bool(true)),
        "Applied, then \{left}, taken again 0, 0 rows, counted Some(Int(0))",
      )
    })
    css_on_both("adr_false", async fn(db) {
      assert_eq(
        adr_run(db, way, Bool(false)),
        "Applied, then \{left}, taken again 0, 1 rows, counted Some(Int(1))",
      )
    })
  }
}

///|
async test "a state machine that owns _isDeleted_ deletes the row by its patch" {
  css_on_both("adr_machine", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "adr",
        entities=[
          @core.Entity::new("Host", properties=[
            @core.Property::string("state"),
            @core.Property::boolean(
              @core.hard_deletion_property_name,
              nullable=true,
            ),
          ]),
          @core.Entity::new("Go", properties=[
            @core.Property::string("host"),
            @core.Property::boolean("gone"),
          ]),
        ],
        dictionaries=[@core.RealDictionary::new("hosts", @core.ScalarType::Int)],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("machine"),
            target=Properties(record="Host", properties=[
              "state", @core.hard_deletion_property_name,
            ]),
            spec=RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="state",
                owned_properties=[@core.hard_deletion_property_name],
                states=[
                  @core.StateNodeSpec::new("open"),
                  @core.StateNodeSpec::new("done"),
                ],
                initial_state="open",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="open",
                    next="done",
                    trigger_record="Go",
                    target_id_path="host",
                    patch_fields=[
                      @core.FieldPatchSpec::new(
                        property=@core.hard_deletion_property_name,
                        expr=EventPath("gone"),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          @core.ComputationBinding::new(
            id=Some("hosts"),
            target=Global("hosts"),
            spec=Count(@core.CountSpec::new(record_name="Host")),
          ),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    for id in ["stays", "goes"] {
      let _ = writer.create_fact("Host", Map([("id", css_text(id))]))
      let _ = writer.create_fact(
        "Go",
        Map([("host", css_text(id)), ("gone", Bool(id == "goes"))]),
      )
    }
    assert_eq(
      ctrl.find_records("Host").map(row => (row.id(), row.get("state"))),
      [(Some("stays"), Some(css_text("done")))],
    )
    assert_eq(ctrl.get_global_value("hosts"), Some(Int(1L)))
  })
}

///|
type AdrOwn = async (@runtime.ComputationContext, String) -> @runtime.ComputationOutput raise @runtime.RuntimeError

///|
/// Lets a computation of `target` run `own` once, for the row `h` of `Host` or its link to `p`,
/// and tells what came of it: the outcome, and how many of `Host`, `Made`, `Link` there are, by
/// their rows and by a count that is kept.
async fn adr_own(
  db : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  own : AdrOwn,
  deletion~ : @core.Property = @core.Property::boolean(
    @core.hard_deletion_property_name,
    nullable=true,
  ),
) -> (String, Array[(Int32, @driver.SqlValue?)]) raise Error {
  let columns = [@core.Property::string("text", nullable=true), deletion]
  let counted = ["Host", "Made", "Link"]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "adr",
      entities=[
        @core.Entity::new("Host", properties=columns),
        @core.Entity::new("Made", properties=columns, constraints=[
          @core.UniqueConstraint::new("made_text", ["text"]),
        ]),
        @core.Entity::new("Peer", properties=[]),
        @core.Entity::new("Go", properties=[@core.Property::string("row")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Link"),
          source="Host",
          source_property="peers",
          target="Peer",
          target_property="hosts",
          cardinality=ManyToMany,
          properties=columns,
        ),
      ],
      dictionaries=counted.map(name => {
        @core.RealDictionary::new("n" + name, @core.ScalarType::Int)
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("own"),
          target~,
          spec=Custom(
            @core.CustomComputationSpec::new(name="own", event_deps=[
              @core.EventDepSpec::new("go", "Go"),
            ]),
          ),
        ),
        ..counted.map(name => {
          @core.ComputationBinding::new(
            id=Some("n" + name),
            target=Global("n" + name),
            spec=Count(@core.CountSpec::new(record_name=name)),
          )
        }),
      ],
    ),
  ])
  let row = Ref("h")
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => Skip),
      apply_event=Some((ctx, _event, _host, _last) => own(ctx, row.val)),
      resolve_target_ids=Some((_ctx, _event) => [row.val]),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact("Host", Map([("id", css_text("h"))]))
  let _ = writer.create_fact("Peer", Map([("id", css_text("p"))]))
  let on_links = target
    is (Relation(_)
    | Property(record="Link", ..)
    | Properties(record="Link", ..))
  if on_links && !(target is Relation(_)) {
    let link = writer.create_relation("Link", "h", "p")
    row.val = link.id().unwrap()
  }
  let outcome = css_outcome(async fn() raise Error {
    let _ = writer.create_fact("Go", Map([("row", css_text(row.val))]))
  })
  let links = ctrl.find_relations("Link").length()
  (
    outcome,
    [
      (ctrl.find_records("Host").length(), ctrl.get_global_value("nHost")),
      (ctrl.find_records("Made").length(), ctrl.get_global_value("nMade")),
      (links, ctrl.get_global_value("nLink")),
    ],
  )
}

///|
fn adr_counts(
  host : Int32,
  made : Int32,
  link : Int32,
) -> Array[(Int32, @driver.SqlValue?)] {
  [host, made, link].map(n => (n, Some(@driver.SqlValue::Int(n.to_int64()))))
}

///|
async test "a value deletes the row when the column holds it as true" {
  let gone = @core.hard_deletion_property_name
  let decimal = (text : String) => {
    @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
  }
  // `None`: refused, for it is no boolean.
  let values : Array[(@driver.SqlValue, Bool?)] = [
    (Bool(true), Some(true)),
    (Int(1L), Some(true)),
    (Int(2L), Some(true)),
    (Float(1.0), Some(true)),
    (decimal("1"), Some(true)),
    (Text("1"), Some(true)),
    (Text("2"), Some(true)),
    (Text("true"), Some(true)),
    (Text(" Yes "), Some(true)),
    (Bool(false), Some(false)),
    (Text("false"), Some(false)),
    (Text("0"), Some(false)),
    (Null, Some(false)),
    (Text("perhaps"), None),
    (Text(""), None),
  ]
  for item in values {
    let (value, deletes) = item
    let through_context : AdrOwn = (ctx, id) => {
      ctx.update_owned_property("Host", id, gone, value, [])
      Mutations
    }
    let returned : AdrOwn = (_ctx, _id) => Value(value)
    for own in [through_context, returned] {
      css_on_both("adr_value", async fn(db) {
        let (outcome, left) = adr_own(
          db,
          Property(record="Host", property=gone),
          own,
        )
        let kept = if deletes is Some(true) { 0 } else { 1 }
        assert_eq((value, left), (value, adr_counts(kept, 0, 0)))
        if deletes is None {
          assert_true(outcome.contains("takes a boolean"))
        } else {
          assert_eq((value, outcome), (value, "accepted"))
        }
      })
    }
  }
}

///|
async test "a row that is written with a value of _isDeleted_ is deleted by every one that is true" {
  let gone = @core.hard_deletion_property_name
  let decimal = (text : String) => {
    @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
  }
  let columns = [
    @core.Property::boolean(gone, nullable=true),
    @core.Property::int(gone, nullable=true),
    @core.Property::float(gone, nullable=true),
    @core.Property::decimal(gone, precision=6, scale=2, nullable=true),
    @core.Property::string(gone, nullable=true),
  ]
  let given : Array[(@driver.SqlValue, Bool)] = [
    (Bool(true), true),
    (Text("true"), true),
    (decimal("0.5"), true),
    (Bool(false), false),
    (Text("off"), false),
    (decimal("0.00"), false),
    (Text("2"), true),
    (Text("007"), true),
    (Float(0.5), true),
    (Int(-1L), true),
    (Text("00"), false),
    (Text("of"), false),
    (Float(0.0), false),
  ]
  for item in given {
    let (value, deletes) = item
    let values = () => Map([("text", css_text("a")), (gone, value)])
    // The way, what it is for, and which of `Host`, `Made`, `Link` it writes.
    let ways : Array[(AdrOwn, @core.BindingTarget, Int32)] = [
      (
        (ctx, id) => {
          let _ = ctx.compare_and_set_owned("Host", id, Map([(gone, value)]), [])
          Mutations
        },
        Property(record="Host", property=gone),
        0,
      ),
      (
        (ctx, _id) => {
          let _ = ctx.create_owned_entity("Made", values(), [])
          Mutations
        },
        Entity("Made"),
        1,
      ),
      (
        (ctx, _id) => {
          let _ = ctx.upsert_owned_entity_by_key("Made", ["text"], values(), [])
          Mutations
        },
        Entity("Made"),
        1,
      ),
      (
        (ctx, id) => {
          let _ = ctx.create_owned_relation(
            "Link",
            id,
            "p",
            [],
            properties=Map([(gone, value)]),
          )
          Mutations
        },
        Relation("Link"),
        2,
      ),
      (
        (ctx, id) => {
          let _ = ctx.compare_and_set_relation_owned(
            "Link",
            id,
            Map([(gone, value)]),
            [],
          )
          Mutations
        },
        Property(record="Link", property=gone),
        2,
      ),
    ]
    for deletion in columns {
      for i, way in ways {
        css_on_both("adr_written", async fn(db) {
          let (outcome, left) = adr_own(db, way.1, way.0, deletion~)
          let rows = left[way.2]
          let kept = if deletes { 0 } else { 1 }
          assert_eq(
            (deletion.kind, i, value, outcome, rows),
            (
              deletion.kind,
              i,
              value,
              "accepted",
              (kept, Some(Int(kept.to_int64()))),
            ),
          )
        })
      }
    }
  }
}

///|
async test "an integer column for _isDeleted_ deletes the row the same way" {
  let gone = @core.hard_deletion_property_name
  let deletion = @core.Property::int(gone, nullable=true)
  let ways : Array[AdrOwn] = [
    (_ctx, _id) => Value(Text("1")),
    (_ctx, _id) => Value(Float(1.0)),
    (ctx, id) => {
      let _ = ctx.update_owned_property("Host", id, gone, Int(0L), [])
      let _ = ctx.atomic_delta_owned("Host", id, Map([(gone, Int(1L))]), [])
      Mutations
    },
  ]
  for own in ways {
    css_on_both("adr_int", async fn(db) {
      assert_eq(
        adr_own(db, Property(record="Host", property=gone), own, deletion~),
        ("accepted", adr_counts(0, 0, 0)),
      )
    })
  }
}

///|
async test "a computation that makes rows deletes one of them by _isDeleted_" {
  let gone = @core.hard_deletion_property_name
  let dead = () => Map([("text", css_text("a")), (gone, Text("1"))])
  let made : Array[(AdrOwn, Int32)] = [
    (
      (ctx, _id) => {
        let _ = ctx.create_owned_entity("Made", dead(), [])
        let _ = ctx.create_owned_entity(
          "Made",
          Map([("text", css_text("b"))]),
          [],
        )
        Mutations
      },
      1,
    ),
    (
      (ctx, _id) => {
        for text in ["a", "b"] {
          let _ = ctx.create_owned_entity(
            "Made",
            Map([("text", css_text(text))]),
            [],
          )
        }
        let rows = ctx.update_owned_entity(
          "Made",
          Eq("text", css_text("a")),
          Map([(gone, Bool(true))]),
          [],
        )
        guard rows.length() == 1 else { raise Unsupported("one row") }
        Mutations
      },
      1,
    ),
    (
      (ctx, _id) => {
        let _ = ctx.upsert_owned_entity_by_key("Made", ["text"], dead(), [])
        let _ = ctx.create_owned_entity(
          "Made",
          Map([("text", css_text("a"))]),
          [],
        )
        let _ = ctx.upsert_owned_entity_by_key("Made", ["text"], dead(), [])
        Mutations
      },
      0,
    ),
    (
      (ctx, _id) => {
        let _ = ctx.create_owned_entity(
          "Made",
          Map([("text", css_text("a")), (gone, Text("0"))]),
          [],
        )
        Mutations
      },
      1,
    ),
  ]
  for item in made {
    css_on_both("adr_made", async fn(db) {
      assert_eq(
        adr_own(db, Entity("Made"), item.0),
        ("accepted", adr_counts(1, item.1, 0)),
      )
    })
  }
  let linked : Array[(AdrOwn, Int32)] = [
    (
      (ctx, id) => {
        let _ = ctx.create_owned_relation(
          "Link",
          id,
          "p",
          [],
          properties=dead(),
        )
        Mutations
      },
      0,
    ),
    (
      (ctx, id) => {
        let link = ctx.create_owned_relation("Link", id, "p", [])
        let _ = ctx.update_owned_relation_by_id(
          "Link",
          link.id().unwrap(),
          Map([(gone, Bool(true))]),
          [],
        )
        Mutations
      },
      0,
    ),
    (
      (ctx, id) => {
        let _ = ctx.create_owned_relation(
          "Link",
          id,
          "p",
          [],
          properties=Map([(gone, Bool(false))]),
        )
        Mutations
      },
      1,
    ),
  ]
  for item in linked {
    css_on_both("adr_linked", async fn(db) {
      assert_eq(
        adr_own(db, Relation("Link"), item.0),
        ("accepted", adr_counts(1, 0, item.1)),
      )
    })
  }
}

///|
async test "a write to a row that has just been deleted does nothing, on an entity and a relation" {
  let gone = @core.hard_deletion_property_name
  for record in ["Host", "Link"] {
    let own : AdrOwn = (ctx, id) => {
      ctx.update_owned_property(record, id, gone, Bool(true), [])
      ctx.update_owned_property(record, id, "text", css_text("late"), [])
      ctx.update_owned_property(record, id, gone, Bool(true), [])
      let patch : Map[String, @driver.SqlValue] = Map([
        ("text", css_text("late")),
      ])
      let outcome = if record == "Link" {
        ctx.compare_and_set_relation_owned(record, id, patch, [])
      } else {
        ctx.compare_and_set_owned(record, id, patch, [])
      }
      guard !(outcome is Applied(_)) else { raise Unsupported("applied") }
      Mutations
    }
    css_on_both("adr_late", async fn(db) {
      let kept = if record == "Link" { 1 } else { 0 }
      assert_eq(
        adr_own(db, Properties(record~, properties=["text", gone]), own),
        ("accepted", adr_counts(kept, 0, 0)),
      )
    })
  }
}

///|
/// `Made` and `Link` from the rows of `Src`, which say themselves whether what is made of them
/// is deleted.
fn adr_makers_schema(
  spec : (@core.BindingTarget) -> @core.ComputationSpec,
) -> @core.Schema raise Error {
  let deletion = @core.Property::boolean(
    @core.hard_deletion_property_name,
    nullable=true,
  )
  let counted = ["Made", "Link"]
  @core.Schema::compile([
    @core.SchemaModule::new(
      "adr",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("text"),
          @core.Property::boolean("dead"),
        ]),
        @core.Entity::new("Made", properties=[
          @core.Property::string("text"),
          deletion,
        ]),
        @core.Entity::new("Peer", properties=[]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Link"),
          source="Peer",
          source_property="tos",
          target="Peer",
          target_property="froms",
          cardinality=ManyToMany,
          properties=[@core.Property::string("text", nullable=true), deletion],
        ),
      ],
      dictionaries=counted.map(name => {
        @core.RealDictionary::new("n" + name, @core.ScalarType::Int)
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target=Entity("Made"),
          spec=spec(Entity("Made")),
        ),
        @core.ComputationBinding::new(
          id=Some("link"),
          target=Relation("Link"),
          spec=spec(Relation("Link")),
        ),
        ..counted.map(name => {
          @core.ComputationBinding::new(
            id=Some("n" + name),
            target=Global("n" + name),
            spec=Count(@core.CountSpec::new(record_name=name)),
          )
        }),
      ],
    ),
  ])
}

///|
/// How many of `Made` and of `Link` there are, by their rows and by a count that is kept.
async fn adr_makers_left(
  ctrl : @runtime.Controller,
) -> (Int32, Int32, @driver.SqlValue?, @driver.SqlValue?) raise Error {
  (
    ctrl.find_records("Made").length(),
    ctrl.find_relations("Link").length(),
    ctrl.get_global_value("nMade"),
    ctrl.get_global_value("nLink"),
  )
}

///|
fn adr_both(n : Int32) -> (Int32, Int32, @driver.SqlValue?, @driver.SqlValue?) {
  let counted = Some(@driver.SqlValue::Int(n.to_int64()))
  (n, n, counted, counted)
}

///|
async test "a row made of another is there as long as it is not given as deleted" {
  let gone = @core.hard_deletion_property_name
  let entity_row = (src : @storage.Record) => {
    @computations.TransformRowOutput::EntityRow(
      Map([
        ("text", src.get("text").unwrap_or(Null)),
        (gone, src.get("dead").unwrap_or(Null)),
      ]),
    )
  }
  let link_row = (src : @storage.Record) => {
    @computations.TransformRowOutput::RelationLink(
      source_id="p",
      target_id="q",
      properties=Map([
        ("text", src.get("text").unwrap_or(Null)),
        (gone, src.get("dead").unwrap_or(Null)),
      ]),
    )
  }
  let name = (target : @core.BindingTarget) => {
    match target {
      Entity(_) => "entity"
      _ => "link"
    }
  }
  let transform = (target : @core.BindingTarget) => {
    @core.ComputationSpec::Transform(
      @core.TransformSpec::new(
        track=DataTrack(record_name="Src", attribute_query=["text", "dead"]),
        callback_name=name(target),
      ),
    )
  }
  let projection = (target : @core.BindingTarget) => {
    @core.ComputationSpec::KeyedProjection(
      @core.KeyedProjectionSpec::single_source(
        record_name="Src",
        attribute_query=["text", "dead"],
        key_properties=match target {
          Entity(_) => ["text"]
          _ => ["source", "target"]
        },
        callback_name=name(target),
      ),
    )
  }
  for spec in [transform, projection] {
    css_on_both("adr_makers", async fn(db) {
      let schema = adr_makers_schema(spec)
      let callbacks = @computations.ComputationCallbacks::new()
      callbacks.register_transform_data("entity", (_ctx, src) => {
        [entity_row(src)]
      })
      callbacks.register_transform_data("link", (_ctx, src) => [link_row(src)])
      callbacks.register_keyed_projection("entity", (_ctx, _alias, src, _deps) => {
        [entity_row(src)]
      })
      callbacks.register_keyed_projection("link", (_ctx, _alias, src, _deps) => {
        [link_row(src)]
      })
      let ctrl = @runtime.Controller::new(
        schema,
        db,
        registry=@computations.builtin_computation_registry(
          schema,
          callbacks=Some(callbacks),
        ),
      )
      ctrl.setup()
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      for id in ["p", "q"] {
        let _ = writer.create_fact("Peer", Map([("id", css_text(id))]))
      }
      let set = async fn(dead : Bool) raise Error {
        let _ = writer.update_fact("Src", All, Map([("dead", Bool(dead))]))
      }
      let _ = writer.create_fact(
        "Src",
        Map([
          ("id", css_text("s")),
          ("text", css_text("a")),
          ("dead", Bool(true)),
        ]),
      )
      assert_eq(adr_makers_left(ctrl), adr_both(0))
      set(false)
      assert_eq(adr_makers_left(ctrl), adr_both(1))
      set(true)
      assert_eq(adr_makers_left(ctrl), adr_both(0))
      set(false)
      assert_eq(adr_makers_left(ctrl), adr_both(1))
      set(true)
      let _ = writer.delete_fact("Src", All)
      assert_eq(adr_makers_left(ctrl), adr_both(0))
    })
  }
}

///|
async test "rows of an asynchronous result that are given as deleted are not there" {
  let gone = @core.hard_deletion_property_name
  for at_once in [true, false] {
    css_on_both("adr_records", async fn(db) {
      let config = target => {
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name=if target is @core.BindingTarget::Entity(_) {
              "made"
            } else {
              "link"
            },
            data_deps=if target is @core.BindingTarget::Entity(_) {
              [
                @core.DataDepSpec::new(
                  "src",
                  RecordDep(
                    record_name="Src",
                    attribute_query=[],
                    match_exp=None,
                  ),
                ),
              ]
            } else {
              []
            },
            async_config=Some(@core.AsyncConfig::new()),
          ),
        )
      }
      let schema = adr_makers_schema(config)
      let ctrl = @runtime.Controller::new(
        schema,
        db,
        registry=@computations.builtin_computation_registry(schema),
      )
      let rows = () => {
        [(true, "a"), (false, "b")].map(row => {
          Map([("text", css_text(row.1)), (gone, @driver.SqlValue::Bool(row.0))])
        })
      }
      let engine = @async_computations.AsyncComputationEngine::new()
      engine.register(
        @async_computations.AsyncComputationDef::new(
          "made",
          Entity("Made"),
          data_dep_sources=["Src"],
          skip_setup_init=Some(true),
          compute=(_ctx, _host) => {
            if at_once {
              SyncEntityRecords(rows())
            } else {
              Async(args=Json::null(), freshness_key=None)
            }
          },
          async_return=(_ctx, _result, _args) => EntityRecords(rows()),
        ),
      )
      engine.register(
        @async_computations.AsyncComputationDef::new(
          "link",
          Relation("Link"),
          data_dep_sources=[],
          skip_setup_init=Some(true),
          compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
          async_return=(_ctx, _result, _args) => EntityRecords([]),
        ),
      )
      engine.attach(ctrl)
      ctrl.setup()
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = writer.create_fact(
        "Src",
        Map([("text", css_text("a")), ("dead", Bool(true))]),
      )
      if !at_once {
        let _ = engine.complete_task_as_worker(db, "made", 1L, Json::null())
        let _ = engine.handle_async_return(ctrl, "made", 1L)
      }
      assert_eq(ctrl.find_records("Made").map(row => row.get("text")), [
        Some(css_text("b")),
      ])
      assert_eq(ctrl.get_global_value("nMade"), Some(Int(1L)))
    })
  }
}
