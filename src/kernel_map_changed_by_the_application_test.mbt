///|
/// The mapping of the declarations onto tables and columns, by which the kernel writes. What the
/// application makes of the one it can get at must not change what the kernel does by its own:
/// into which table and column it writes, what it lets a computation write, what it propagates.

///|
fn kmc_text(value : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(value)
}

///|
/// The mapping a computation can get at.
fn kmc_map_of(ctx : @runtime.ComputationContext) -> @storage.EntityToTableMap {
  @storage.EntityToTableMap::from_schema(ctx.schema())
}

///|
/// The mapping the hook of a cleanup can get at.
fn kmc_map_of_cleanup(
  ctx : @async_computations.AsyncCleanupHookContext,
) -> @storage.EntityToTableMap {
  @storage.EntityToTableMap::from_schema(ctx.storage.schema)
}

///|
type KmcCode = async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError

///|
/// `made` owns `Made` and runs `turn` once, when a `Src` is made. `copy` copies every `Note`,
/// `shown_copy` every row of the view `Shown` of it.
priv struct KmcApp {
  ctrl : @runtime.Controller
  turn : Ref[KmcCode]
}

///|
fn kmc_schema() -> @core.Schema raise {
  let line = [
    @core.Property::string("text"),
    @core.Property::string("other", nullable=true),
  ]
  @core.Schema::compile([
    @core.SchemaModule::new(
      "kernel_map",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("text")]),
        @core.Entity::new("Note", properties=line),
        @core.Entity::new("Ledger", properties=line),
        @core.Entity::new("Made", properties=[@core.Property::string("text")]),
        @core.Entity::new("Copy", properties=[@core.Property::string("text")]),
        @core.Entity::new("ShownCopy", properties=[
          @core.Property::string("text"),
        ]),
        @core.Entity::filtered(
          "Shown",
          base_entity="Note",
          match_exp=@core.BoolExp::atom("text", Eq(Json::string("n"))),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("made_src"),
          source="Made",
          source_property="src",
          target="Src",
          target_property="mades",
          cardinality=ManyToOne,
        ),
      ],
      interactions=["touch", "add"].map(name => {
        @core.Interaction::public(
          name~,
          action=@core.Action::new(name, kind=@core.ActionKind::Create),
        )
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target=@core.BindingTarget::Entity("Made"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="made", data_deps=[
              @core.DataDepSpec::new(
                "s",
                RecordDep(
                  record_name="Src",
                  attribute_query=["text"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
        ..[("copy", "Note", "Copy"), ("shown_copy", "Shown", "ShownCopy")].map(copy => {
          @core.ComputationBinding::new(
            id=Some(copy.0),
            target=@core.BindingTarget::Entity(copy.2),
            spec=@core.ComputationSpec::Transform(
              @core.TransformSpec::new(
                track=DataTrack(record_name=copy.1, attribute_query=["text"]),
                callback_name="copy",
              ),
            ),
          )
        }),
      ],
    ),
  ])
}

///|
async fn KmcApp::new(driver : &@driver.DatabaseDriver) -> KmcApp {
  let schema = kmc_schema()
  let turn : Ref[KmcCode] = Ref(_ => ())
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "made",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) raise @runtime.RuntimeError {
        (turn.val)(ctx)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  callbacks.register_transform_data("copy", (_ctx, row) => {
    [
      @computations.TransformRowOutput::entity(
        Map([("text", row.get("text").unwrap_or(kmc_text("none")))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  ctrl.register_action("touch", async fn(write, _ctx) {
    ignore(write.create_fact("Src", Map([("text", kmc_text("s"))])))
  })
  ctrl.register_action("add", async fn(write, _ctx) {
    ignore(
      write.create_fact(
        "Note",
        Map([("text", kmc_text("n")), ("other", kmc_text("o"))]),
      ),
    )
  })
  ctrl.setup()
  { ctrl, turn, }
}

///|
async fn KmcApp::go(self : KmcApp, interaction : String) -> Unit {
  ignore(self.ctrl.dispatch(interaction, @runtime.InteractionContext::new()))
}

///|
/// The rows as the database has them, without their ids.
async fn kmc_rows(
  driver : &@driver.DatabaseDriver,
  tables : Array[String],
) -> String {
  let out : Array[String] = []
  for table in tables {
    let rows = driver
      .query("SELECT * FROM \"\{table}\"", [])
      .map(row => {
        let cells : Array[String] = []
        for i, column in row.columns {
          if column != "id" && row.values[i] is Text(value) {
            cells.push("\{column}=\{value}")
          }
        }
        cells.sort()
        cells.join(" ")
      })
    rows.sort()
    out.push("\{table}: \{rows.join("; ")}")
  }
  out.join("\n")
}

///|
async fn kmc_on_both(
  prefix : String,
  body : async (&@driver.DatabaseDriver, String) -> Unit,
) -> Unit {
  let lite = @driver.SqliteDriver::open_memory()
  body(lite, "SQLite")
  @driver.DatabaseDriver::close(lite)
  @driver.with_isolated_pg_db(prefix, async fn(pg) { body(pg, "PostgreSQL") })
}

///|
/// The columns of `Note` change places.
fn kmc_swap_columns(map : @storage.EntityToTableMap) -> Unit {
  let note = map.entities.get("Note").unwrap()
  let text = note.column_by_property.get("text").unwrap()
  let other = note.column_by_property.get("other").unwrap()
  for change in [(text, other), (other, text)] {
    let changed = { ..change.0, column_name: change.1.column_name, }
    note.column_by_property.set(changed.property_name, changed)
    for i, column in note.columns {
      if column.property_name == changed.property_name {
        note.columns[i] = changed
      }
    }
  }
}

///|
/// The rows of `Note` go into the table of `Ledger`.
fn kmc_other_table(map : @storage.EntityToTableMap) -> Unit {
  let ledger = map.entities.get("Ledger").unwrap()
  map.entities.set("Note", { ..ledger, entity_name: "Note", })
}

///|
async test "the mapping a computation has: changed, the kernel writes and propagates as it is declared" {
  let changes : Array[(String, (@storage.EntityToTableMap) -> Unit)] = [
    ("nothing", _ => ()),
    ("the columns of an entity", kmc_swap_columns),
    ("the table of an entity", kmc_other_table),
    (
      "the views",
      map => {
        map.views.clear()
        map.view_order.clear()
      },
    ),
  ]
  let seen : Array[String] = []
  let declared : Array[String] = []
  kmc_on_both("kmc_changed", async fn(driver, on) {
    for change in changes {
      let app = KmcApp::new(driver)
      app.turn.val = ctx => {
        (change.1)(kmc_map_of(ctx))
        seen.push("\{on}, \{change.0}")
      }
      app.go("touch")
      app.turn.val = _ => ()
      app.go("add")
      let tables = ["Note", "Ledger", "Copy", "ShownCopy"]
      seen.push(kmc_rows(driver, tables))
      declared.push("\{on}, \{change.0}")
      declared.push(
        "Note: text=n other=o\nLedger: \nCopy: text=n\nShownCopy: text=n",
      )
      for table in tables {
        ignore(driver.execute("DELETE FROM \"\{table}\"", []))
      }
    }
  })
  assert_eq(seen.join("\n"), declared.join("\n"))
}

///|
async test "the mapping a computation has: changed, the column of a relation stays refused" {
  let told : Array[String] = []
  kmc_on_both("kmc_refused", async fn(driver, _on) {
    let app = KmcApp::new(driver)
    app.turn.val = ctx => {
      let made = kmc_map_of(ctx).entities.get("Made").unwrap()
      let link = made.columns
        .iter()
        .find_first(column => column.is_foreign_key)
        .unwrap()
      made.column_by_property.set(link.property_name, {
        ..link,
        is_foreign_key: false,
      })
      let src = ctx.find_records("Src")[0].id().unwrap()
      let row = Map([
        ("text", kmc_text("m")),
        (link.property_name, kmc_text(src)),
      ])
      told.push(
        try {
          ignore(ctx.create_owned_entity("Made", row, []))
          "written"
        } catch {
          _ => "refused"
        },
      )
    }
    app.go("touch")
    told.push(kmc_rows(driver, ["Made"]))
  })
  assert_eq(told, ["refused", "Made: ", "refused", "Made: "])
}

///|
async test "the mapping the hook of a cleanup has: changed, the kernel writes as it is declared" {
  let config = @core.AsyncConfig::new(task_record_name="KmcTasks")
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "kernel_map_cleanup",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::string("answer", nullable=true),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Ledger", properties=[@core.Property::string("text")]),
      ],
      interactions=["host", "add"].map(name => {
        @core.Interaction::public(
          name~,
          action=@core.Action::new(name, kind=@core.ActionKind::Create),
        )
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("answer"),
          target=@core.BindingTarget::Property(record="Host", property="answer"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="answer",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let seen : Array[String] = []
  kmc_on_both("kmc_cleanup", async fn(driver, on) {
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "answer",
        @runtime.ComputationTarget::Property(entity="Host", property="answer"),
        config~,
        data_dep_sources=["Host.text"],
        skip_setup_init=Some(true),
        compute=fn(_ctx, _host) {
          Async(args=Json::object(Map([])), freshness_key=None)
        },
        async_return=fn(_ctx, _result, _args) { Value(kmc_text("done")) },
      ),
    )
    engine.attach(ctrl)
    ctrl.register_action("host", async fn(write, _ctx) {
      ignore(write.create_fact("Host", Map([("text", kmc_text("h"))])))
    })
    ctrl.register_action("add", async fn(write, _ctx) {
      ignore(write.create_fact("Note", Map([("text", kmc_text("n"))])))
    })
    ctrl.setup()
    ignore(ctrl.dispatch("host", @runtime.InteractionContext::new()))
    for task in engine.list_tasks(driver, "answer") {
      ignore(
        engine.complete_task_as_worker(
          driver,
          "answer",
          task.id,
          Json::string("x"),
        ),
      )
      ignore(engine.handle_async_return(ctrl, "answer", task.id))
    }
    ignore(
      engine.cleanup_async_tasks(
        ctrl,
        statuses=[Applied],
        on_tasks_deleted=Some(fn(ctx) {
          kmc_other_table(kmc_map_of_cleanup(ctx))
          seen.push(on)
        }),
      ),
    )
    ignore(ctrl.dispatch("add", @runtime.InteractionContext::new()))
    seen.push(kmc_rows(driver, ["Note", "Ledger"]))
  })
  let declared = "Note: text=n\nLedger: "
  assert_eq(seen, ["SQLite", declared, "PostgreSQL", declared])
}

///|
/// The arrays inside of the conditions a schema declares: the pairs by which a view joins, what
/// the check of an entity and of a relation reads, and for which values a unique constraint of
/// each, and a unique index, holds.
priv struct KmcConditions {
  pairs : Array[@core.KeyEquiJoinPair]
  checks : Array[Array[@core.ScalarExpr]]
  values : Array[Array[Json]]
}

///|
fn KmcConditions::add_check(
  self : KmcConditions,
  check : @core.ScalarExpr,
) -> Unit {
  if check is Compare(lhs=Coalesce(items), ..) {
    self.checks.push(items)
  }
}

///|
fn KmcConditions::add_where(
  self : KmcConditions,
  condition : @core.BoolExp?,
) -> Unit {
  if condition is Some(Atom({ op: In(values), .. })) {
    self.values.push(values)
  }
}

///|
/// Those of a mapping.
fn kmc_conditions_of(map : @storage.EntityToTableMap) -> KmcConditions {
  guard! map.views.get("Granted").unwrap().resolved_match_exp
    is Exists(join_pairs~, ..)
  let out : KmcConditions = { pairs: join_pairs, checks: [], values: [], }
  let user = map.entities.get("User").unwrap()
  let keeps = map.relations.get("Keeps").unwrap()
  for spec in [..user.managed_constraints, ..keeps.managed_constraints] {
    if spec.check_expr is Some(check) {
      out.add_check(check)
    }
    out.add_where(spec.where_clause)
  }
  for spec in [..user.indexes, ..keeps.indexes] {
    out.add_where(spec.where_clause)
  }
  out
}

///|
/// `Granted` are the users whose `code` a grant names; `seen` copies them. No age and no level is
/// below 0, no two users have the name `x`, or the city `y`, and no two of `Keeps` have the level 7.
fn kmc_conditions_schema() -> @core.Schema raise {
  let not_negative = (column : String) => {
    @core.ScalarExpr::Compare(
      op=Gte,
      lhs=Coalesce([Column(column), IntLit(0L)]),
      rhs=IntLit(0L),
    )
  }
  let only = (column : String, value : Json) => {
    Some(@core.BoolExp::atom(column, In([value])))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "kernel_map_conditions",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("text")]),
        @core.Entity::new("Made", properties=[@core.Property::string("text")]),
        @core.Entity::new("Seen", properties=[@core.Property::string("text")]),
        @core.Entity::new("Grant", properties=[@core.Property::string("who")]),
        @core.Entity::new("Pet", properties=[@core.Property::string("text")]),
        @core.Entity::new(
          "User",
          properties=[
            @core.Property::string("code"),
            @core.Property::string("other", nullable=true),
            @core.Property::string("name", nullable=true),
            @core.Property::string("city", nullable=true),
            @core.Property::int("age", nullable=true),
          ],
          constraints=[
            @core.UniqueConstraint::new(
              "one_x",
              ["name"],
              where_clause=only("name", Json::string("x")),
            ),
          ],
          indexes=[
            @core.IndexSpec::new(
              "one_y",
              ["city"],
              unique=true,
              where_clause=only("city", Json::string("y")),
            ),
          ],
          check_constraints=[
            @core.CheckConstraint::new("age", not_negative("age")),
          ],
        ),
        @core.Entity::filtered(
          "Granted",
          base_entity="User",
          match_exp=@core.BoolExp::exists(target_entity="Grant", join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="code",
              source_property="who",
            ),
          ]),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Keeps"),
          source="User",
          source_property="pets",
          target="Pet",
          target_property="keepers",
          cardinality=ManyToMany,
          properties=[@core.Property::int("level", nullable=true)],
          constraints=[
            @core.UniqueConstraint::new(
              "one_7",
              ["level"],
              where_clause=only("level", Json::number(7)),
            ),
          ],
          check_constraints=[
            @core.CheckConstraint::new("level", not_negative("level")),
          ],
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="act",
          action=@core.Action::new("act", kind=@core.ActionKind::Create),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target=@core.BindingTarget::Entity("Made"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="made", data_deps=[
              @core.DataDepSpec::new(
                "s",
                RecordDep(
                  record_name="Src",
                  attribute_query=["text"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("seen"),
          target=@core.BindingTarget::Entity("Seen"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=DataTrack(record_name="Granted", attribute_query=["code"]),
              callback_name="copy",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// What becomes of a series of writes where `change` is made before the kernel makes the tables, or
/// by a computation; of a context or a controller it is given the schema.
async fn kmc_conditions_kept(
  driver : &@driver.DatabaseDriver,
  before_setup~ : Bool,
  change : (@core.Schema) -> Unit,
) -> String {
  let schema = kmc_conditions_schema()
  let turn : Ref[KmcCode] = Ref(_ => ())
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "made",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) raise @runtime.RuntimeError {
        (turn.val)(ctx)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  callbacks.register_transform_data("copy", (_ctx, row) => {
    [
      @computations.TransformRowOutput::entity(
        Map([("text", row.get("code").unwrap_or(kmc_text("none")))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  let act : Ref[async (@runtime.ActionWriteContext) -> Unit] = Ref(_ => ())
  ctrl.register_action("act", async fn(write, _ctx) { (act.val)(write) })
  if before_setup {
    change(ctrl.schema)
  }
  ctrl.setup()
  if !before_setup {
    turn.val = ctx => change(ctx.schema())
  }
  let told : Array[String] = []
  let go = async fn(
    what : String,
    code : async (@runtime.ActionWriteContext) -> Unit,
  ) {
    act.val = code
    told.push(
      try {
        ignore(ctrl.dispatch("act", @runtime.InteractionContext::new()))
        "\{what}: made"
      } catch {
        _ => "\{what}: refused"
      },
    )
  }
  let user = async fn(
    what : String,
    fields : Array[(String, @driver.SqlValue)],
  ) {
    go(what, async fn(write) {
      ignore(
        write.create_fact(
          "User",
          Map::from_array([("code", kmc_text(what)), ..fields]),
        ),
      )
    })
  }
  go("turn", async fn(write) {
    ignore(write.create_fact("Src", Map([("text", kmc_text("s"))])))
  })
  go("grant", async fn(write) {
    ignore(write.create_fact("Grant", Map([("who", kmc_text("c1"))])))
  })
  user("c1", [("other", kmc_text("o1")), ("age", Int(1L))])
  user("c2", [("other", kmc_text("c1"))])
  user("age below 0", [("age", Int(-1L))])
  user("an x", [("name", kmc_text("x"))])
  user("another x", [("name", kmc_text("x"))])
  user("a y", [("city", kmc_text("y"))])
  user("another y", [("city", kmc_text("y"))])
  for level in [7L, 7L, 1L, 1L, -1L] {
    go("level \{level}", async fn(write) {
      let user = write.create_fact("User", Map([("code", kmc_text("k"))]))
      let pet = write.create_fact("Pet", Map([("text", kmc_text("p"))]))
      ignore(
        write.create_relation(
          "Keeps",
          user.id().unwrap(),
          pet.id().unwrap(),
          properties=Map([("level", Int(level))]),
        ),
      )
    })
  }
  "\{told.join(", ")}\n\{kmc_rows(driver, ["Seen"])}"
}

///|
/// What an application may do to the conditions of a mapping of its own, one kind at a time.
let kmc_condition_changes : Array[(String, (KmcConditions) -> Unit)] = [
  ("nothing", _ => ()),
  (
    "by which a view joins",
    found => {
      found.pairs[0] = @core.KeyEquiJoinPair::new(
        host_property="other",
        source_property="who",
      )
    },
  ),
  (
    "what the checks read",
    found => {
      for items in found.checks {
        items[0] = IntLit(-1L)
      }
    },
  ),
  (
    "for which values the unique ones hold",
    found => {
      for values in found.values {
        values[0] = match values[0] {
          Number(_, ..) => Json::number(1)
          _ => Json::string("z")
        }
      }
    },
  ),
]

///|
async fn kmc_conditions_on_both(
  prefix : String,
  conditions : (@core.Schema) -> KmcConditions,
) -> (String, String) {
  let seen : Array[String] = []
  let declared : Array[String] = []
  for before_setup in [true, false] {
    for change in kmc_condition_changes {
      kmc_on_both(prefix, async fn(driver, on) {
        let what = "\{on}, \{change.0}, before the setup: \{before_setup}"
        let kept = kmc_conditions_kept(driver, before_setup~, schema => {
          let found = conditions(schema)
          assert_true(
            found.pairs.length() == 1 &&
            found.checks.length() == 2 &&
            found.values.length() == 3,
          ) catch {
            _ => seen.push("not all conditions were found")
          }
          (change.1)(found)
        })
        seen.push("\{what}\n\{kept}")
        declared.push(
          "\{what}\nturn: made, grant: made, c1: made, c2: made, age below 0: refused, an x: made, another x: refused, a y: made, another y: refused, level 7: made, level 7: refused, level 1: made, level 1: made, level -1: refused\nSeen: text=c1",
        )
      })
    }
  }
  (seen.join("\n"), declared.join("\n"))
}

///|
/// A mapping the application makes for itself has conditions of its own too: whatever becomes of
/// them, the kernel makes the tables, writes and propagates as it is declared.
async test "a mapping of the application's own: its conditions changed, the kernel goes by those declared" {
  let (seen, declared) = kmc_conditions_on_both("kmc_conditions", schema => {
    kmc_conditions_of(@storage.EntityToTableMap::from_schema(schema))
  })
  assert_eq(seen, declared)
}

///|
/// Everything of which a mapping may hold an array or an object: views that join, compare and are
/// made of others, constraints, indexes and checks of an entity, a relation, and the inputs of a
/// merged entity and a merged relation.
#cfg(target="js")
fn kmc_every_condition_schema() -> @core.Schema raise {
  let one_of = (column : String) => {
    @core.BoolExp::atom(column, In([Json::string("a"), Json::string("b")]))
  }
  let joined = @core.KeyEquiJoinPair::new(
    host_property="name",
    source_property="who",
  )
  let object = Json::object(Map([("a", Json::array([Json::number(1)]))]))
  let one_of_arrays = (column : String) => {
    @core.BoolExp::atom(column, In([Json::array([Json::string("a")]), object]))
  }
  let constraints = (column : String) => {
    [
      @core.UniqueConstraint::new(
        "uq_\{column}",
        [column],
        where_clause=Some(
          Or(
            Not(Or(one_of(column), one_of_arrays(column))),
            And(
              Atom({ key: column, op: Ne(object), }),
              Atom({ key: column, op: NotIn([object, Json::string("c")]), }),
            ),
          ),
        ),
      ),
    ]
  }
  let checks = (column : String) => {
    let read = @core.ScalarExpr::Coalesce([
      Coalesce([Column(column), StringLit("")]),
      StringLit(""),
    ])
    [
      @core.CheckConstraint::new(
        "ck_\{column}",
        And(
          Or(
            Compare(op=Ne, lhs=read, rhs=StringLit("q")),
            Not(IsNull(Coalesce([Column(column), StringLit("")]))),
          ),
          If(
            cond=IsNotNull(Coalesce([Column(column), StringLit("")])),
            then_expr=BoolLit(true),
            else_expr=Compare(
              op=Eq,
              lhs=Coalesce([Column(column), StringLit("")]),
              rhs=StringLit("r"),
            ),
          ),
        ),
      ),
    ]
  }
  let indexes = (column : String) => {
    [
      @core.IndexSpec::new(
        "ix_\{column}",
        [column],
        where_clause=Some(one_of(column)),
      ),
    ]
  }
  let record = (name : String) => {
    @core.Entity::new(
      name,
      properties=[
        @core.Property::string("name", nullable=true),
        @core.Property::json(
          "data",
          nullable=true,
          default_value=Some(Literal(object)),
        ),
      ],
      constraints=constraints("name"),
      check_constraints=checks("name"),
      indexes=indexes("name"),
    )
  }
  let relation = (name : String, source : String) => {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property="\{name}_to",
      target="Grant",
      target_property="\{name}_of",
      cardinality=ManyToMany,
      properties=[@core.Property::string("note", nullable=true)],
      constraints=constraints("note"),
      check_constraints=checks("note"),
      indexes=indexes("note"),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "kernel_map_every_condition",
      entities=[
        record("User"),
        record("Cat"),
        record("Dog"),
        @core.Entity::new("Grant", properties=[@core.Property::string("who")]),
        @core.Entity::merged("Pet", input_entities=["Cat", "Dog"]),
        @core.Entity::filtered(
          "Granted",
          base_entity="User",
          match_exp=And(
            one_of("name"),
            Or(
              Exists(
                target_entity="Grant",
                join_pairs=[joined],
                filter=one_of("who"),
              ),
              Not(
                NotExists(
                  target_entity="Grant",
                  join_pairs=[joined],
                  filter=one_of("who"),
                ),
              ),
            ),
          ),
        ),
        @core.Entity::filtered(
          "GrantedToo",
          base_entity="Granted",
          match_exp=Exists(
            target_entity="Grant",
            join_pairs=[joined],
            filter=True,
          ),
        ),
        @core.Entity::filtered(
          "SomePet",
          base_entity="Pet",
          match_exp=one_of("name"),
        ),
        @core.Entity::filtered(
          "WithData",
          base_entity="User",
          match_exp=@core.BoolExp::atom("data", Eq(object)),
        ),
      ],
      relations=[
        relation("Has", "User"),
        relation("Likes", "User"),
        relation("Shares", "User"),
        @core.Relation::merged(
          name="Touches",
          input_relations=["Likes", "Shares"],
          source="User",
          source_property="touches",
          target="Grant",
          target_property="touched",
          cardinality=ManyToMany,
        ),
        @core.Relation::filtered(
          name="HasSome",
          base_relation="Has",
          source="User",
          source_property="some",
          target="Grant",
          target_property="some_of",
          cardinality=ManyToMany,
          match_exp=one_of("note"),
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="act",
          action=@core.Action::new("act", kind=@core.ActionKind::Create),
        ),
      ],
    ),
  ])
}

///|
#cfg(target="js")
#external
type KmcJs

///|
#cfg(target="js")
fn[T] kmc_js(value : T) -> KmcJs = "%identity"

///|
/// How many arrays and maps are reached from `a`, and by which paths those that `b` reaches too.
#cfg(target="js")
extern "js" fn kmc_shared(a : KmcJs, b : KmcJs) -> String =
  #| (a, b) => {
  #|   const reached = root => {
  #|     const seen = new Map(), next = [[root, '']];
  #|     while (next.length) {
  #|       const [o, path] = next.pop();
  #|       if (o === null || typeof o !== 'object' || seen.has(o)) continue;
  #|       seen.set(o, path);
  #|       for (const k of Object.keys(o)) next.push([o[k], path + '.' + k]);
  #|     }
  #|     return seen;
  #|   };
  #|   const mutable = o => Array.isArray(o) || ArrayBuffer.isView(o) || ('entries' in o && ('head' in o || 'size' in o));
  #|   const of_a = [...reached(a)].filter(([o]) => mutable(o)), of_b = reached(b);
  #|   const both = of_a.filter(([o]) => of_b.has(o)).map(([, path]) => path);
  #|   return (of_a.length > 200 ? 'over 200' : of_a.length) + ' reached, shared: ' + (both.length > 200 ? 'over 200' : both.length ? both.sort().join('\n') : 'none');
  #| }

///|
/// Not by a list of what there is: whatever can be changed in place and is reached from the mapping
/// the kernel writes by is asked whether it is reached from what an application has.
#cfg(target="js")
test "the mapping of the kernel: nothing of it is shared with a mapping of the application, nor with the schema" {
  let schema = kmc_every_condition_schema()
  let kernel = @storage.ERStorage::new(schema, Sqlite).table_map(
    @kernel.Cap::mint(),
  )
  let own = @storage.EntityToTableMap::from_schema(schema)
  assert_eq(kernel, own)
  assert_eq([kernel, own].map(map => kmc_shared(kmc_js(kernel), kmc_js(map))), [
    "over 200 reached, shared: over 200", "over 200 reached, shared: none",
  ])
  assert_eq(
    kmc_shared(kmc_js(kernel), kmc_js(schema)),
    "over 200 reached, shared: none",
  )
}
