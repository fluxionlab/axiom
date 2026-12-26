// The statements of the framework name a table and not its schema. Where an application lacks a table
// and the `search_path` goes on to the schema of another application that has it, the other one's would
// be read and written. Each scenario has two applications in one database, and ends with the other one
// being as it was, rows included.

///|
/// The model of both. The one that is `full` declares an outbox, a timer and an asynchronous
/// computation, and has one entity more.
fn tmo_controller(
  app : AisApp,
  full~ : Bool,
  outbox~ : Bool = full,
  tag~ : Bool = false,
) -> @runtime.Controller raise Error {
  let text = (name : String) => @core.Property::string(name, nullable=true)
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tmo",
      entities=[
        @core.Entity::new(
          "Doc",
          properties=[
            text("name"),
            @core.Property::int("due_at", nullable=true),
            @core.Property::boolean("rung", nullable=true),
            ..if tag {
              [text("tag")]
            } else {
              []
            },
            ..if full {
              [text("code")]
            } else {
              []
            },
          ],
        ),
        ..if full {
          [@core.Entity::new("Note", properties=[text("name")])]
        } else {
          []
        },
      ],
      relations=[
        @core.Relation::new(
          name=Some("Doc_links"),
          source="Doc",
          source_property="links",
          target="Doc",
          target_property="linked_from",
          cardinality=ManyToMany,
        ),
      ],
      outboxes=if outbox {
        [
          @core.OutboxSpec::new(
            name="docs",
            topic="docs",
            source_record="Doc",
            mutation_types=[Create],
          ),
        ]
      } else {
        []
      },
      scheduled_triggers=if full {
        [
          @core.ScheduledTriggerSpec::new(
            name="due",
            host_entity="Doc",
            due_at_property="due_at",
            on_due_patches=[
              @core.FieldPatchSpec::new(
                property="rung",
                expr=@core.FieldPatchExpr::literal(Json::boolean(true)),
              ),
            ],
          ),
        ]
      } else {
        []
      },
      computation_bindings=if full {
        [
          @core.ComputationBinding::new(
            id=Some("codes"),
            target=Property(record="Doc", property="code"),
            spec=Custom(
              @core.CustomComputationSpec::new(
                name="codes",
                async_config=Some(@core.AsyncConfig::new()),
              ),
            ),
          ),
        ]
      } else {
        []
      },
    ),
  ])
  let ctrl = @computations.new_controller(
    schema,
    app.driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  if full {
    @async_computations.OutboxEngine::new(schema).attach(ctrl)
    @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
    let tasks = @async_computations.AsyncComputationEngine::new()
    tasks.register(
      @async_computations.AsyncComputationDef::new(
        "codes",
        Property(entity="Doc", property="code"),
        config=@core.AsyncConfig::new(),
        skip_setup_init=Some(true),
        compute=(_ctx, _id) => {
          Async(args=Json::object(Map([])), freshness_key=None)
        },
        async_return=(_ctx, _args, _result) => NoOp,
      ),
    )
    tasks.attach(ctrl)
  }
  ctrl
}

///|
/// Sets the full one up, and gives it an entry for the outbox and a timer that is due.
async fn tmo_neighbour(app : AisApp) -> Unit raise Error {
  let ctrl = tmo_controller(app, full=true)
  ignore(
    MigrationEngine::new().setup(ctrl, options=SetupMigrationOptions::install()),
  )
  ignore(
    ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([("name", Text("of the other one")), ("due_at", Int(500L))]),
    ),
  )
}

///|
/// What setting `ctrl` up says. "attach" is without the migration engine.
async fn tmo_set_up(ctrl : @runtime.Controller, how : String) -> String {
  try {
    match how {
      "attach" => ctrl.setup_with_mode(Attach)
      "install" => ctrl.setup_with_mode(Install)
      "attach by the engine" => ignore(MigrationEngine::new().setup(ctrl))
      "attach by the hook" => {
        ctrl.register_setup_hook(MigrationEngine::new().as_setup_hook())
        ctrl.setup()
      }
      "install by the engine" =>
        ignore(
          MigrationEngine::new().setup(
            ctrl,
            options=SetupMigrationOptions::install(),
          ),
        )
      _ => fail(how)
    }
    "done"
  } catch {
    @runtime.RuntimeError::Storage(Unsupported(message))
    | MigrationError::Storage(Unsupported(message)) => message
    err => @debug.to_string(err)
  }
}

///|
/// What a round of the background work of `ctrl` has taken up.
async fn tmo_round(ctrl : @runtime.Controller) -> String raise Error {
  let worker = @async_computations.ManagedWorker::new(ctrl)
  let handled = Ref(0)
  if !ctrl.schema.outboxes.is_empty() {
    worker.register_outbox_handler("docs", _entry => handled.val += 1)
  }
  let report = worker.tick_once(now_ms=Some(1000L))
  "\{handled.val} entries, \{report.trigger_outcomes.length()} timers, errors [\{report.outbox_errors.join("; ")}\{report.trigger_errors.join("; ")}]"
}

///|
async test "a table missing in the own schema: a worker takes nothing up of another application (PostgreSQL)" {
  let told = []
  for how in ["install", "install by the engine"] {
    for first in [true, false] {
      for outbox in [false, true] {
        let round = ais_applications(
          "tmo_worker",
          [("app", "app,public"), ("public", "public")],
          async fn(admin, apps) {
            if first {
              tmo_neighbour(apps[1])
            }
            let ctrl = tmo_controller(apps[0], full=false, outbox~)
            assert_eq(tmo_set_up(ctrl, how), "done")
            if !first {
              tmo_neighbour(apps[1])
            }
            let was = ais_catalog(admin, "public", rows=true)
            let round = tmo_round(ctrl)
            // Another process of it starts.
            let again = tmo_controller(apps[0], full=false, outbox~)
            assert_eq(tmo_set_up(again, "attach"), "done")
            assert_eq(
              frt_difference(was, ais_catalog(admin, "public", rows=true)),
              "the same",
            )
            "\{round}; the other one: \{tmo_round(tmo_controller(apps[1], full=true))}"
          },
        )
        told.push(round)
      }
    }
  }
  for round in told {
    assert_eq(
      round, "0 entries, 0 timers, errors []; the other one: 1 entries, 1 timers, errors []",
    )
  }
}

///|
/// Every table of the other application that a statement names, one at a time, has got another name in
/// the own schema. The tables of a migration are asked for in the own schema before they are named.
async test "a table missing in the own schema: who attaches is refused (PostgreSQL)" {
  ais_applications(
    "tmo_attach",
    [("app", "app,public"), ("public", "public")],
    async fn(admin, apps) {
      tmo_neighbour(apps[1])
      let app = () => tmo_controller(apps[0], full=true)
      assert_eq(tmo_set_up(app(), "install by the engine"), "done")
      let was = ais_catalog(admin, "public", rows=true)
      let names = admin
        .query(
          "SELECT c.relname::text, c.relkind::text FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND (c.relkind = 'r' AND c.relname NOT LIKE '\\_Migration%' OR c.relname = '_axiom_id_seq') ORDER BY 1",
          [],
        )
        .map(row => {
          guard (row.get_at(0), row.get_at(1))
            is (Some(Text(name)), Some(Text(kind))) else {
            abort("no name")
          }
          (name, if kind == "S" { "SEQUENCE" } else { "TABLE" })
        })
      inspect(
        names.map(name => name.0).join(" "),
        content="Doc Note _AsyncTask_Doc_code _DispatchIdempotency_ _ExternalBlobPlace_ _ExternalBlob_ _InteractionEvent_ _Outbox_ _RealDictionary_ _ScheduledTrigger_ _axiom_id_seq rel_Doc_links",
      )
      for of_name in names {
        let (name, kind) = of_name
        let run = async fn(sql : String) { ignore(admin.execute(sql, [])) }
        run("ALTER \{kind} \"app\".\"\{name}\" RENAME TO \"gone\"")
        for how in ["attach by the engine", "attach by the hook", "attach"] {
          let said = tmo_set_up(app(), how)
          assert_true(
            said != "done" && said.contains(name),
            msg="\{name}, \{how}: \{said}",
          )
          assert_eq(
            "\{name}, \{how}: \{frt_difference(was, ais_catalog(admin, "public", rows=true))}",
            "\{name}, \{how}: the same",
          )
          // What is said makes the table of the framework, and then it goes.
          if how == "attach" &&
            said.split("To make them: ").collect() is [_, statements] {
            for sql in statements.split("; ") {
              ignore(apps[0].driver.execute(sql.to_owned(), []))
            }
            assert_eq("\{name}: \{tmo_set_up(app(), how)}", "\{name}: done")
            run("DROP \{kind} \"app\".\"\{name}\"")
          } else {
            assert_true(
              how != "attach" ||
              !name.has_prefix("_") ||
              name == "_InteractionEvent_",
              msg=said,
            )
          }
        }
        run("ALTER \{kind} \"app\".\"gone\" RENAME TO \"\{name}\"")
        assert_eq(
          "\{name}: \{tmo_set_up(app(), "attach by the engine")}",
          "\{name}: done",
        )
      }
    },
  )
}

///|
async test "a table missing in the own schema: a model with one entity more is not attached (PostgreSQL)" {
  ais_applications("tmo_more", [("app", "app,public"), ("public", "public")], async fn(
    admin,
    apps,
  ) {
    tmo_neighbour(apps[1])
    assert_eq(
      tmo_set_up(tmo_controller(apps[0], full=false), "install"),
      "done",
    )
    let was = ais_catalog(admin, "public", rows=true)
    let more = tmo_controller(apps[0], full=true)
    let said = tmo_set_up(more, "attach")
    assert_true(said.contains("Of the model: 'Note' (in 'public')."), msg=said)
    let more = tmo_controller(apps[0], full=true)
    more.setup_with_mode(Install) catch {
      // The table that is there has a column less.
      _ => ()
    }
    let own = found_in(admin, "app", "Note")
    assert_true(own)
    assert_eq(
      frt_difference(was, ais_catalog(admin, "public", rows=true)),
      "the same",
    )
  })
}

///|
async fn found_in(
  admin : &@driver.DatabaseDriver,
  schema : String,
  table : String,
) -> Bool raise Error {
  admin.query(
    "SELECT 1 FROM pg_tables WHERE schemaname = $1 AND tablename = $2",
    [Text(schema), Text(table)],
  )
  is [_, ..]
}

///|
async test "a table missing in the own schema: a migration takes no rows of another application (PostgreSQL)" {
  for table in ["Doc", "rel_Doc_links"] {
    ais_applications(
      "tmo_migrate",
      [("app", "app,public"), ("public", "public")],
      async fn(admin, apps) {
        tmo_neighbour(apps[1])
        assert_eq(
          tmo_set_up(
            tmo_controller(apps[0], full=false),
            "install by the engine",
          ),
          "done",
        )
        let run = async fn(sql : String) { ignore(admin.execute(sql, [])) }
        run("ALTER TABLE \"app\".\"\{table}\" RENAME TO \"gone\"")
        let was = ais_catalog(admin, "public", rows=true)
        let next = () => tmo_controller(apps[0], full=false, tag=true)
        let said = between_migrate(next())
        assert_true(said != "accepted", msg=said)
        assert_eq(
          "\{table}: \{frt_difference(was, ais_catalog(admin, "public", rows=true))}",
          "\{table}: the same",
        )
        assert_false(found_in(admin, "app", table))
        run("ALTER TABLE \"app\".\"gone\" RENAME TO \"\{table}\"")
        assert_eq(between_migrate(next()), "accepted")
      },
    )
  }
}

///|
/// A database of an earlier version, without the queues that the model declares nothing for. Alone it
/// is taken as it is; beside another application a migration makes them.
async test "a table missing in the own schema: a database of an earlier version (PostgreSQL)" {
  ais_applications(
    "tmo_earlier",
    [("app", "app,public"), ("public", "public")],
    async fn(admin, apps) {
      assert_eq(
        tmo_set_up(tmo_controller(apps[0], full=false), "install by the engine"),
        "done",
      )
      ignore(
        admin.execute(
          "DROP TABLE IF EXISTS \"app\".\"_Outbox_\", \"app\".\"_ScheduledTrigger_\"",
          [],
        ),
      )
      for how in ["attach", "attach by the engine", "attach by the hook"] {
        assert_eq(tmo_set_up(tmo_controller(apps[0], full=false), how), "done")
      }
      tmo_neighbour(apps[1])
      let was = ais_catalog(admin, "public", rows=true)
      // It has work of each kind waiting, which a migration of the own application does not ask about.
      for table in ["_Outbox_", "_ScheduledTrigger_", "_AsyncTask_Doc_code"] {
        assert_true(
          was.iter().any(line => line.has_prefix("row of \{table} ")),
          msg=table,
        )
      }
      for how in ["attach", "attach by the engine", "attach by the hook"] {
        let said = tmo_set_up(tmo_controller(apps[0], full=false), how)
        assert_true(
          said.contains(
            "Of the framework: '_Outbox_' (in 'public'), '_ScheduledTrigger_' (in 'public').",
          ),
          msg="\{how}: \{said}",
        )
      }
      let next = () => tmo_controller(apps[0], full=false, tag=true)
      assert_eq(between_migrate(next()), "accepted")
      assert_eq(tmo_set_up(next(), "attach by the engine"), "done")
      assert_eq(tmo_round(next()), "0 entries, 0 timers, errors []")
      assert_eq(
        frt_difference(was, ais_catalog(admin, "public", rows=true)),
        "the same",
      )
    },
  )
}

///|
/// The user of the tests is `axiom`. Its schema is written out before `"$user"`, which names it again.
async test "a schema that is written out before the name of the user can be installed in (PostgreSQL)" {
  ais_applications(
    "tmo_user",
    [("public", "public"), ("axiom", "axiom,\"$user\",public")],
    async fn(_admin, apps) {
      tmo_neighbour(apps[0])
      // How a reference is written out depends on the `search_path` of who asks.
      let was = ais_catalog(apps[0].driver, "public", rows=true)
      assert_eq(
        tmo_set_up(tmo_controller(apps[1], full=false), "install by the engine"),
        "done",
      )
      assert_eq(
        frt_difference(was, ais_catalog(apps[0].driver, "public", rows=true)),
        "the same",
      )
    },
  )
}

///|
/// A hook of an application that decides itself how a database is set up.
priv struct TmoDecides {
  action : @runtime.SetupAction
}

///|
impl @runtime.SetupAcceptanceHook for TmoDecides with fn before_setup(
  self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  self.action
}

///|
impl @runtime.SetupAcceptanceHook for TmoDecides with fn after_setup(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  ()
}

///|
async test "a table missing in the own schema: a hook that decides itself does not get past it (PostgreSQL)" {
  ais_applications("tmo_hook", [("app", "app,public"), ("public", "public")], async fn(
    admin,
    apps,
  ) {
    let actions : Array[@runtime.SetupAction] = [SkipInit, Handled]
    let set_up = async fn(action : @runtime.SetupAction) -> String {
      let ctrl = tmo_controller(apps[0], full=false)
      ctrl.register_setup_hook(TmoDecides::{ action, })
      tmo_set_up(ctrl, "attach")
    }
    assert_eq(
      tmo_set_up(tmo_controller(apps[0], full=false), "install"),
      "done",
    )
    ignore(
      admin.execute("DROP TABLE IF EXISTS \"app\".\"_ScheduledTrigger_\"", []),
    )
    for action in actions {
      assert_eq(set_up(action), "done")
    }
    tmo_neighbour(apps[1])
    for action in actions {
      let said = set_up(action)
      assert_true(
        said.contains("Of the framework: '_ScheduledTrigger_' (in 'public')."),
        msg="\{@debug.to_string(action)}: \{said}",
      )
    }
  })
}
