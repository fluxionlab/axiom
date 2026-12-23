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
