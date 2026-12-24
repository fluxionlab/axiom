// What a migration writes for a computation it rebuilds is what the binding of
// that computation owns, as at run time: the rule is the same one.
//
// Every scenario runs on SQLite and on PostgreSQL, in one transaction and in
// short ones.

///|
let rwa_batch_sizes : Array[Int32?] = [None, Some(1)]

///|
/// `Out`, with one column of each kind of owner next to those `w` may write;
/// `output` is what `w` returns for a host.
fn rwa_controller(
  driver : &@driver.DatabaseDriver,
  version : String,
  target : Array[String],
  output : (String) -> @runtime.ComputationOutput,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rwa",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("code")]),
        @core.Entity::new("Out", properties=[
          @core.Property::string("fact", nullable=true),
          @core.Property::string("code", nullable=true),
          @core.Property::string("size", nullable=true),
          @core.Property::string("tagged", nullable=true),
          @core.Property::boolean("_isDeleted_", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("w"),
          version=Some(version),
          target=match target {
            [property] => Property(record="Out", property~)
            _ =>
              Properties(
                record="Out",
                properties=ReadOnlyArray::from_array(target),
              )
          },
          spec=Custom(
            @core.CustomComputationSpec::new(name="w", data_deps=[
              @core.DataDepSpec::new(
                "s",
                @core.DataDepKind::RecordDep(
                  record_name="Src",
                  attribute_query=["code"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("t"),
          target=Property(record="Out", property="tagged"),
          spec=Custom(@core.CustomComputationSpec::new(name="t")),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "t",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host, _deps) {
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  cbs.register_custom_handlers(
    "w",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, host, _deps) { output(host.unwrap_or("")) }),
    ),
  )
  @computations.new_controller(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
    callbacks=Some(cbs),
  )
}

///|
/// The rows of `record`, every column of them.
async fn rwa_rows(
  driver : &@driver.DatabaseDriver,
  record : String,
) -> Array[String] raise Error {
  driver
  .query("SELECT * FROM \"" + record + "\" ORDER BY \"id\"", [])
  .map(fn(r) { @debug.to_string(r) })
}

///|
/// Migrates to `ctrl` with every decision asked for approved, except that of
/// deletions only those in `deletions` are; gives the error.
async fn rwa_migrate(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  batch_size : Int32?,
  comp_overrides~ : Map[String, ComputationDecisionKind] = Map([]),
  state_mappings~ : Map[String, Map[String, String?]] = Map([]),
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  deletions~ : Array[MigrationDecision] = [],
) -> MigrationError? {
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let decisions = sm_test_build_decisions(
      diff,
      comp_overrides~,
      state_mappings~,
    )
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff,
            [
              ..decisions.filter(d => {
                !(d is MigrationDecision::DestructiveScope(..))
              }),
              ..deletions,
            ],
          ),
        ),
        batch_size~,
        handlers~,
      ),
    )
    None
  } catch {
    err => Some(err)
  }
}

///|
/// Notes in `wrong` a migration that did not fail because computation `id` was
/// refused `column` of `record`, all three named, or that changed something.
fn rwa_expect_refused(
  wrong : Array[String],
  label : String,
  result : (MigrationError?, Bool),
  id : String,
  record : String,
  column : String,
) -> Unit {
  let (outcome, unchanged) = result
  let refused = match outcome {
    Some(Runtime(ComputationFailed(computation~, message~))) =>
      computation == id &&
      message.contains("'" + column + "'") &&
      message.contains("'" + record + "'")
    _ => false
  }
  if !refused || !unchanged {
    wrong.push(
      "\{label}, \{column}: unchanged \{unchanged}, \{@debug.to_string(outcome)}",
    )
  }
}

///|
/// Rebuilds `w` with `output` over two rows it filled before. Gives the
/// outcome and whether the rows are as they were.
async fn rwa_rebuild(
  driver : &@driver.DatabaseDriver,
  batch_size : Int32?,
  target : Array[String],
  output : @runtime.ComputationOutput,
) -> (MigrationError?, Bool) raise Error {
  let engine = MigrationEngine::new()
  let first : Map[String, @driver.SqlValue] = Map([])
  for column in target {
    if column != "_isDeleted_" {
      first[column] = Text("first")
    }
  }
  let c1 = rwa_controller(driver, "1", target, _ => RecordPatch(first))
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  for id in ["o1", "o2"] {
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Out",
        Map([
          ("id", @driver.SqlValue::Text(id)),
          ("fact", @driver.SqlValue::Text("given")),
        ]),
      )
  }
  let before = rwa_rows(driver, "Out")
  let c2 = rwa_controller(driver, "2", target, _ => output)
  let outcome = rwa_migrate(engine, c2, batch_size)
  (outcome, rwa_rows(driver, "Out") == before)
}

///|
async test "a rebuilt computation returns a patch with a column its target does not have" {
  let text = @driver.SqlValue::Text("forged")
  let cases : Array[(Array[String], String, Map[String, @driver.SqlValue])] = [
    // Of another computation, of the application, of nobody.
    (["code"], "tagged", Map([("code", text), ("tagged", text)])),
    (["code"], "fact", Map([("code", text), ("fact", text)])),
    (["code"], "gone", Map([("code", text), ("gone", text)])),
    (["code", "size"], "tagged", Map([("code", text), ("tagged", text)])),
    (["code", "size"], "fact", Map([("fact", text)])),
    // The existence of the host.
    (
      ["code"],
      "_isDeleted_",
      Map([("_isDeleted_", @driver.SqlValue::Bool(true))]),
    ),
  ]
  let wrong = []
  for case in cases {
    let (target, column, patch) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("rwa_patch", async fn(driver) {
        rwa_expect_refused(
          wrong,
          target.join("+"),
          rwa_rebuild(driver, batch_size, target, RecordPatch(patch)),
          "w",
          "Out",
          column,
        )
      })
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a rebuilt computation returns a patch of all or some columns of its target" {
  let text = @driver.SqlValue::Text("second")
  for
    case in [
      (["code"], Map([("code", text)])),
      (["code", "size"], Map([("code", text), ("size", text)])),
      (["code", "size"], Map([("size", text)])),
    ] {
    let (target, patch) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("rwa_patch_ok", async fn(driver) {
        let (outcome, _) = rwa_rebuild(
          driver,
          batch_size,
          target,
          RecordPatch(patch),
        )
        guard outcome is None else { fail(@debug.to_string(outcome)) }
        for row in driver.query("SELECT * FROM \"Out\"", []) {
          for column in ["fact", "code", "size", "tagged"] {
            let want = if patch.contains(column) {
              @driver.SqlValue::Text("second")
            } else if target.contains(column) {
              Text("first")
            } else if column == "fact" {
              Text("given")
            } else {
              Null
            }
            assert_eq((column, row.get(column)), (column, Some(want)))
          }
        }
      })
    }
  }
}

///|
/// Jobs whose state is in `column`, of the machine `m` declared on `target`.
/// The earlier version has the state `stuck`; in the later one `value` gives
/// the value of `over`, which is its name otherwise.
fn rwa_jobs_schema(
  later : Bool,
  column : String,
  target : Array[String],
  value? : String,
) -> @core.Schema raise @core.SchemaError {
  let states = if later {
    [
      @core.StateNodeSpec::new("open"),
      @core.StateNodeSpec::new("over", compute_value_name=value),
    ]
  } else {
    [
      @core.StateNodeSpec::new("open"),
      @core.StateNodeSpec::new("stuck"),
      @core.StateNodeSpec::new("over"),
    ]
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rwa_jobs",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("name"),
          @core.Property::string(column, nullable=true),
          @core.Property::int(
            "version",
            nullable=false,
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(0.0)),
            ),
          ),
        ]),
        @core.Entity::new("Step", properties=[
          @core.Property::string("job"),
          @core.Property::string("kind"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("m"),
          target=Properties(
            record="Job",
            properties=ReadOnlyArray::from_array(target),
          ),
          spec=RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property=column,
              version_property=Some("version"),
              states~,
              initial_state="open",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="open",
                  next="over",
                  trigger_record="Step",
                  target_id_path="job",
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// A controller of the built-in computations. The handle of the machine reports the
/// columns `reported`, if given, and not those of its target.
fn rwa_jobs_controller(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  reported? : Array[String],
) -> @runtime.Controller {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_value("gone", fn(_prev, _event) {
    @driver.SqlValue::Bool(true)
  })
  let registry = @computations.builtin_computation_registry(callbacks=Some(cbs))
  if reported is Some(properties) {
    registry.register_binding_factory("RecordStateMachine", (id, _, binding) => {
      guard binding.spec is RecordStateMachine(spec) else {
        raise Unsupported(id)
      }
      @computations.RecordStateMachineHandle::new(
        id,
        Properties(
          record="Job",
          properties=ReadOnlyArray::from_array(properties),
        ),
        spec,
        callbacks=Some(cbs),
      )
    })
  }
  @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
/// Three jobs, two of them `stuck`.
async fn rwa_make_jobs(
  c1 : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  column : String,
) -> Unit raise Error {
  for job in [("j1", "open"), ("j2", "stuck"), ("j3", "stuck")] {
    let _ = c1
      .storage(@kernel.Cap::mint())
      .create(
        @kernel.Cap::mint(),
        driver,
        "Job",
        Map([
          ("id", @driver.SqlValue::Text(job.0)),
          ("name", Text(job.0)),
          (column, Text(job.1)),
          ("version", Int(0L)),
        ]),
        [],
      )
  }
}

///|
/// The jobs of `rwa_make_jobs`; the migration maps `stuck` to `over`, whose value, if it has one, is what `gone` gives.
async fn rwa_remap_jobs(
  driver : &@driver.DatabaseDriver,
  batch_size : Int32?,
  column : String,
  target : Array[String],
  value? : String,
  reported? : Array[String],
  decision~ : ComputationDecisionKind = StateOnly,
  gone~ : () -> @driver.SqlValue = () => Bool(true),
  deleted? : Array[String],
) -> (MigrationError?, Bool) raise Error {
  let engine = MigrationEngine::new()
  let c1 = rwa_jobs_controller(driver, rwa_jobs_schema(false, column, target))
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  rwa_make_jobs(c1, driver, column)
  let before = rwa_rows(driver, "Job")
  let c2 = rwa_jobs_controller(
    driver,
    rwa_jobs_schema(true, column, target, value?),
    reported?,
  )
  let ctx = manifest_data_context_for_target(
    Properties(record="Job", properties=ReadOnlyArray::from_array(target)),
  )
  let outcome = rwa_migrate(
    engine,
    c2,
    batch_size,
    comp_overrides=Map([("m", decision), (ctx, decision)]),
    state_mappings=Map([(ctx, Map([("stuck", Some("over"))]))]),
    deletions=match deleted {
      None => []
      Some(ids) =>
        [
          DestructiveScope(
            data_context=ctx,
            record_name=Some("Job"),
            ids~,
            reason="the jobs mapped to a state that ends them",
          ),
        ]
    },
    handlers=MigrationHandlers::new(
      state_values=Map([("gone", fn(_prev, _next) { gone() })]),
      event_rebuild=Map([("default_event_handler", fn(_hctx) { None })]),
    ),
  )
  (outcome, rwa_rows(driver, "Job") == before)
}

///|
/// No schema declares a machine without its state column in its target, so the
/// mapping is given such an owner here.
async test "mapping the states of a machine writes no column its target does not have" {
  let wrong = []
  for column in ["phase", "_isDeleted_"] {
    for later in [false, true] {
      let refused = try {
        ignore(rwa_jobs_schema(later, column, ["version"]))
        false
      } catch {
        InvalidComputation(detail~, ..) =>
          detail.contains("'m'") &&
          detail.contains("state_property '\{column}' is not in its target")
        _ => false
      }
      assert_true(refused, msg="\{column}, later \{later}")
    }
  }
  for batch_size in ([500, 1] : Array[Int32]) {
    for
      case in (
        [
          ("deletes the jobs", "_isDeleted_", Some("gone"), true),
          ("writes the state", "phase", None, true),
          ("writes the state before a rebuild", "phase", None, false),
        ] : Array[(String, String, String?, Bool)]) {
      let (what, column, value, align_output) = case
      iskm_on_both("rwa_jobs", async fn(driver) {
        let target = [column, "version"]
        let c1 = rwa_jobs_controller(
          driver,
          rwa_jobs_schema(false, column, target),
        )
        ignore(
          MigrationEngine::new().setup(
            c1,
            options=SetupMigrationOptions::install(),
          ),
        )
        rwa_make_jobs(c1, driver, column)
        let schema = rwa_jobs_schema(true, column, target, value?)
        let c2 = rwa_jobs_controller(driver, schema)
        guard schema.computation_bindings
          .iter()
          .find_first(b => b.computation_id() == "m")
          is Some({ spec: RecordStateMachine(spec), .. } as declared) else {
          fail("no machine")
        }
        let owned_by = @runtime.ComputationOwner::of_binding(declared)
        let map = async fn(owner : @runtime.ComputationOwner) {
          try {
            @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
              let mapped = apply_rsm_state_graph_mapping_in_tx(
                c2,
                tx,
                owner,
                spec,
                Map([("stuck", Some("over"))]),
                MigrationHandlers::new(
                  state_values=Map([("gone", fn(_prev, _next) { Bool(true) })]),
                ),
                [],
                align_output~,
                batch_size~,
                after_batch=() => (),
              )
              assert_eq(mapped, 2)
            })
            None
          } catch {
            err => Some(err)
          }
        }
        let before = rwa_rows(driver, "Job")
        let outcome : MigrationError? = match
          map({
            ..owned_by,
            target: Properties(record="Job", properties=["version"]),
          }) {
          None => None
          Some(MigrationError::Runtime(err)) => Some(Runtime(err))
          Some(err) => fail(@debug.to_string(err))
        }
        rwa_expect_refused(
          wrong,
          what,
          (outcome, rwa_rows(driver, "Job") == before),
          "m",
          "Job",
          column,
        )
        // The same mapping for the machine as it is declared.
        guard map(owned_by) is None else { fail("\{what}: refused its owner") }
        assert_true(rwa_rows(driver, "Job") != before)
      })
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a machine whose handle reports other columns than its target is not migrated" {
  for batch_size in rwa_batch_sizes {
    for decision in ([StateOnly, Changed] : Array[ComputationDecisionKind]) {
      for
        reported in [
          ["version"],
          ["phase"],
          ["name", "phase", "version"],
          ["_isDeleted_", "phase", "version"],
        ] {
        iskm_on_both("rwa_jobs_reported", async fn(driver) {
          let (outcome, unchanged) = rwa_remap_jobs(
            driver,
            batch_size,
            "phase",
            ["phase", "version"],
            reported~,
            decision~,
          )
          guard outcome is Some(Runtime(Unsupported(message))) &&
            message.contains("binding 'm' reports target") &&
            unchanged else {
            fail(
              "\{reported.join("+")}, \{@debug.to_string(decision)}: unchanged \{unchanged}, \{@debug.to_string(outcome)}",
            )
          }
        })
      }
      // The order of the columns says nothing.
      iskm_on_both("rwa_jobs_reordered", async fn(driver) {
        let (outcome, unchanged) = rwa_remap_jobs(
          driver,
          batch_size,
          "phase",
          ["phase", "version"],
          reported=["version", "phase"],
          decision~,
        )
        guard outcome is None && !unchanged else {
          fail(@debug.to_string(outcome))
        }
      })
    }
  }
}

///|
async test "mapping the states of a machine writes the state column its target has" {
  for batch_size in rwa_batch_sizes {
    for decision in ([StateOnly, Changed] : Array[ComputationDecisionKind]) {
      iskm_on_both("rwa_jobs_ok", async fn(driver) {
        let (outcome, _) = rwa_remap_jobs(
          driver,
          batch_size,
          "phase",
          ["phase", "version"],
          decision~,
        )
        guard outcome is None else { fail(@debug.to_string(outcome)) }
        assert_eq(
          driver
          .query("SELECT \"phase\" FROM \"Job\" ORDER BY \"id\"", [])
          .map(fn(r) { r.get("phase").bind(@driver.SqlValue::as_text) }),
          [Some("open"), Some("over"), Some("over")],
        )
      })
    }
  }
}

///|
async test "a migration to a machine nobody builds is refused, and no job changes" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("rwa_jobs_unbuilt", async fn(driver) {
      let target = ["phase", "version"]
      let engine = MigrationEngine::new()
      let c1 = rwa_jobs_controller(
        driver,
        rwa_jobs_schema(false, "phase", target),
      )
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      rwa_make_jobs(c1, driver, "phase")
      let tables = async fn() {
        driver
        .query(
          if driver.dialect() == Postgres {
            "SELECT tablename AS name FROM pg_tables WHERE schemaname = 'public' ORDER BY 1"
          } else {
            "SELECT name FROM sqlite_master ORDER BY 1"
          },
          [],
        )
        .map(row => @debug.to_string(row))
      }
      let before = rwa_rows(driver, "Job")
      let tables_before = tables()
      let c2 = @runtime.Controller::new(
        rwa_jobs_schema(true, "phase", target),
        driver,
        @kernel.Cap::mint(),
      )
      let mapping = Map([("stuck", Some("over"))])
      let ctx = manifest_data_context_for_target(
        Properties(record="Job", properties=ReadOnlyArray::from_array(target)),
      )
      let outcome = rwa_migrate(
        engine,
        c2,
        batch_size,
        comp_overrides=Map([(ctx, ComputationDecisionKind::StateOnly)]),
        state_mappings=Map([(ctx, mapping)]),
      )
      guard outcome
        is Some(
          Runtime(
            HandlersMissing(
              missing=[
                {
                  kind: ComputationFactory,
                  name: "RecordStateMachine",
                  declared_by: "m",
                  ..
                },
              ],
              ..
            ),
          ),
        ) else {
        fail(@debug.to_string(outcome))
      }
      assert_eq(rwa_rows(driver, "Job"), before)
      // It was refused before the migration made a table of its own.
      assert_eq(tables(), tables_before)
    })
  }
}

///|
async test "mapping the states of a machine deletes the jobs approved, if the target has their existence" {
  for batch_size in rwa_batch_sizes {
    for deleted in [None, Some(["j2"]), Some(["j2", "j3"])] {
      iskm_on_both("rwa_jobs_gone", async fn(driver) {
        let (outcome, unchanged) = rwa_remap_jobs(
          driver,
          batch_size,
          "_isDeleted_",
          ["_isDeleted_", "version"],
          value="gone",
          deleted?,
        )
        if deleted == Some(["j2", "j3"]) {
          guard outcome is None else { fail(@debug.to_string(outcome)) }
          assert_eq(
            driver
            .query("SELECT \"id\" FROM \"Job\" ORDER BY \"id\"", [])
            .map(fn(r) { r.get("id").bind(@driver.SqlValue::as_text) }),
            [Some("j1")],
          )
        } else {
          guard outcome is Some(DestructiveComputedOutput(..)) && unchanged else {
            fail(
              "approved \{@debug.to_string(deleted)}: \{@debug.to_string(outcome)}",
            )
          }
        }
      })
    }
  }
}

///|
async test "a mapping that would delete a job nobody approved deletes nothing, in short transactions too" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("rwa_jobs_late", async fn(driver) {
      // The check of the approval maps both jobs once; only the run that
      // counts ends them.
      let calls = Ref(0)
      let (outcome, unchanged) = rwa_remap_jobs(
        driver,
        batch_size,
        "_isDeleted_",
        ["_isDeleted_", "version"],
        value="gone",
        gone=() => {
          calls.val += 1
          if calls.val > 2 {
            Bool(true)
          } else {
            Bool(false)
          }
        },
      )
      guard outcome
        is Some(DestructiveComputedOutput(unexpected_ids=["j2", "j3"], ..)) &&
        unchanged else {
        fail("\{calls.val} calls: \{@debug.to_string(outcome)}")
      }
    })
  }
}

///|
/// Two state machines and two asynchronous computations, of a column and of an
/// entry each. One id of each pair is the default one.
fn rwa_paired_schema(later : Bool) -> @core.Schema raise @core.SchemaError {
  let machine = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("open"),
        @core.StateNodeSpec::new(if later { "over" } else { "stuck" }),
      ],
      transfers=[],
      initial_state="open",
    ),
  )
  let task = fn(table : String) {
    @core.ComputationSpec::Custom({
      ..@core.CustomComputationSpec::new(name=table),
      async_config: Some(@core.AsyncConfig::new(task_record_name=table)),
      config: Some(@core.JsonLiteral::new(Json::boolean(later))),
    })
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rwa_paired",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("body"),
          @core.Property::string("stage", nullable=true),
          @core.Property::string("summary", nullable=true),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("stage", @core.ScalarType::String),
        @core.RealDictionary::new("digest", @core.ScalarType::String),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("stage:of:doc"),
          target=Property(record="Doc", property="stage"),
          spec=machine,
        ),
        @core.ComputationBinding::new(target=Global("stage"), spec=machine),
        @core.ComputationBinding::new(
          target=Property(record="Doc", property="summary"),
          spec=task("DocTasks"),
        ),
        @core.ComputationBinding::new(
          id=Some("digest:of:all"),
          target=Global("digest"),
          spec=task("DigestTasks"),
        ),
      ],
    ),
  ])
}

///|
async test "a rebuild writes the declared targets, and state under the declared ids" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("rwa_paired", async fn(driver) {
      let engine = MigrationEngine::new()
      let c1 = between_controller(rwa_paired_schema(false), driver)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let storage = c1.storage(@kernel.Cap::mint())
      let text = fn(s : String) { @driver.SqlValue::Text(s) }
      let _ = storage.create(
        @kernel.Cap::mint(),
        driver,
        "Doc",
        Map([
          ("id", text("d1")),
          ("body", text("given")),
          ("stage", text("stuck")),
        ]),
        [],
      )
      @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
        storage.set_global_value_in_tx(
          @kernel.Cap::mint(),
          tx,
          "stage",
          text("stuck"),
        )
      })
      // The values are written past the machines, so what `setup` kept as the state of the
      // entry does not hold.
      let _ = driver.execute(
        "DELETE FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
        [],
      )
      assert_eq(iskm_state_keys(driver), [])
      let c2 = between_controller(rwa_paired_schema(true), driver)
      let to_over = Map([("stuck", Some("over"))])
      let outcome = rwa_migrate(
        engine,
        c2,
        batch_size,
        comp_overrides=Map([
          ("Doc.stage", ComputationDecisionKind::StateOnly),
          ("global:stage", StateOnly),
        ]),
        state_mappings=Map([("Doc.stage", to_over), ("global:stage", to_over)]),
        handlers=MigrationHandlers::new(
          async_completion=Map([
            ("default_async_handler", fn(_hctx) { Some(text("done")) }),
          ]),
        ),
      )
      guard outcome is None else { fail(@debug.to_string(outcome)) }
      let doc = driver.query("SELECT * FROM \"Doc\"", [])[0]
      assert_eq(
        ["body", "stage", "summary"].map(fn(column) { doc.get(column) }),
        [Some(text("given")), Some(text("over")), Some(text("done"))],
      )
      assert_eq(c2.get_global_value("stage"), Some(text("over")))
      assert_eq(c2.get_global_value("digest"), Some(text("done")))
      let state = [
        @storage.internal_state_key(
          "stage:of:doc",
          StateMachine(host_id=Some("d1")),
        ),
        @storage.internal_state_key("global:stage", StateMachine(host_id=None)),
      ]
      state.sort()
      assert_eq(iskm_state_keys(driver), state)
    })
  }
}

///|
/// One computation for every way the migration writes without running it.
fn rwa_writers_schema() -> @core.Schema raise @core.SchemaError {
  let join = @core.JoinKeySpec::KeyEquiJoin(pairs=[
    { host_property: "code", source_property: "code", },
  ])
  let of_host = fn(property : String, spec : @core.ComputationSpec) {
    @core.ComputationBinding::new(
      id=Some(property),
      target=Property(record="Host", property~),
      spec~,
      join_key=Some(join),
    )
  }
  let custom = fn(name : String) {
    @core.ComputationSpec::Custom(@core.CustomComputationSpec::new(name~))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rwa_writers",
      entities=[
        @core.Entity::new("Part", properties=[
          @core.Property::string("code"),
          @core.Property::string("name"),
          @core.Property::int("size"),
          @core.Property::boolean("ok"),
        ]),
        @core.Entity::new("Host", properties=[
          @core.Property::string("code"),
          @core.Property::string("found", nullable=true),
          @core.Property::boolean("whole", nullable=true),
          @core.Property::int("top", nullable=true),
          @core.Property::string("other", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Uses"),
          source="Host",
          source_property="parts",
          target="Part",
          target_property="hosts",
          cardinality=ManyToMany,
          properties=[@core.Property::string("mark", nullable=true)],
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("entry", @core.ScalarType::String),
      ],
      computation_bindings=[
        of_host(
          "found",
          Lookup(
            @core.LookupSpec::new(
              pointer_property="code",
              target_entity="Part",
              target_key="code",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="found",
                  target_property="name",
                ),
              ],
            ),
          ),
        ),
        of_host(
          "whole",
          Every(
            @core.EverySpec::new(
              record_name="Part",
              match_exp=Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
        of_host(
          "top",
          Max(@core.MaxSpec::new(record_name="Part", value_field="size")),
        ),
        of_host("other", custom("other")),
        @core.ComputationBinding::new(
          id=Some("mark"),
          target=Property(record="Uses", property="mark"),
          spec=custom("mark"),
        ),
        @core.ComputationBinding::new(
          id=Some("entry"),
          target=Global("entry"),
          spec=custom("entry"),
        ),
        @core.ComputationBinding::new(
          id=Some("made"),
          target=Entity("Made"),
          spec=custom("made"),
        ),
      ],
    ),
  ])
}

///|
async test "every write a rebuild makes itself is refused to a computation that does not own it" {
  let schema = rwa_writers_schema()
  let owner = fn(id : String) -> @runtime.ComputationOwner {
    for binding in schema.resolved_bindings() {
      if binding.computation_id() == id {
        return @runtime.ComputationOwner::of_binding(binding)
      }
    }
    abort("no binding \{id}")
  }
  let binding = fn(id : String) {
    find_schema_computation_binding(schema, owner(id).target)
  }
  let cap = @kernel.Cap::mint()
  let text = fn(s : String) { @driver.SqlValue::Text(s) }
  let link = Ref("")
  // The write, the computation that owns it, and what is refused to others.
  let writes : Array[
    (
      String,
      String,
      String,
      String,
      async (
        @runtime.Controller,
        &@driver.TransactionConn,
        @runtime.ComputationOwner,
      ) -> Unit raise Error,
    ),
  ] = [
    (
      "a value of a row",
      "other",
      "Host",
      "other",
      async fn(ctrl, tx, by) {
        write_migration_scalar_value_in_tx(
          ctrl.storage(cap),
          tx,
          by,
          owner("other").target,
          Some("h1"),
          text("new"),
          [],
        )
      },
    ),
    (
      "a value of a link",
      "mark",
      "Uses",
      "mark",
      async fn(ctrl, tx, by) {
        write_migration_scalar_value_in_tx(
          ctrl.storage(cap),
          tx,
          by,
          owner("mark").target,
          Some(link.val),
          text("new"),
          [],
        )
      },
    ),
    (
      "a value of an entry",
      "entry",
      @storage.real_dictionary_table_name,
      "entry",
      async fn(ctrl, tx, by) {
        write_migration_scalar_value_in_tx(
          ctrl.storage(cap),
          tx,
          by,
          owner("entry").target,
          None,
          text("new"),
          [],
        )
      },
    ),
    (
      "columns of a row",
      "other",
      "Host",
      "other",
      async fn(ctrl, tx, by) {
        write_computation_columns_in_tx(
          ctrl.storage(cap),
          tx,
          by,
          "Host",
          "h1",
          Map([("other", text("new"))]),
          [],
        )
      },
    ),
    (
      "columns of a link",
      "mark",
      "Uses",
      "mark",
      async fn(ctrl, tx, by) {
        write_computation_columns_in_tx(
          ctrl.storage(cap),
          tx,
          by,
          "Uses",
          link.val,
          Map([("mark", text("new"))]),
          [],
        )
      },
    ),
    (
      "a lookup in one statement",
      "found",
      "Host",
      "found",
      async fn(ctrl, tx, by) {
        guard binding("found") is Some({ spec: Lookup(spec), join_key, .. }) &&
          try_recompute_lookup_set_sql_in_tx(
            ctrl,
            tx,
            by,
            "Host",
            spec,
            join_key,
            None,
          ) else {
          abort("not one statement")
        }
      },
    ),
    (
      "counters in one statement",
      "whole",
      "Host",
      "whole",
      async fn(ctrl, tx, by) {
        guard binding("whole") is Some({ spec: Every(spec), join_key, .. }) &&
          try_recompute_abelian_agg_set_sql_in_tx(
            ctrl,
            tx,
            by,
            "Host",
            "whole",
            spec.record_name,
            spec.property_name,
            join_key,
            spec.match_exp,
            spec.callback_name,
            Every(not_empty=spec.not_empty),
            None,
          ) else {
          abort("not one statement")
        }
      },
    ),
    (
      "an extremum in one statement",
      "top",
      "Host",
      "top",
      async fn(ctrl, tx, by) {
        guard binding("top") is Some({ spec: Max(spec), join_key, .. }) &&
          try_recompute_extremum_set_sql_in_tx(
            ctrl,
            tx,
            by,
            "Host",
            "top",
            spec.record_name,
            spec.property_name,
            join_key,
            spec.value_field,
            spec.value_field,
            spec.match_exp,
            Max,
            None,
          ) else {
          abort("not one statement")
        }
      },
    ),
  ]
  iskm_on_both("rwa_writers", async fn(driver) {
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      registry=@runtime.ComputationRegistry::new(),
      clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
    )
    let storage = ctrl.storage(cap)
    storage.setup(driver)
    let _ = storage.create(
      cap,
      driver,
      "Part",
      Map([
        ("id", text("p1")),
        ("code", text("c")),
        ("name", text("bolt")),
        ("size", Int(7L)),
        ("ok", Bool(true)),
      ]),
      [],
    )
    let _ = storage.create(
      cap,
      driver,
      "Host",
      Map([("id", text("h1")), ("code", text("c"))]),
      [],
    )
    link.val = storage
      .create_relation(cap, driver, "Uses", "h1", "p1", [])
      .id()
      .unwrap_or("")
    let all_rows = async fn() {
      let out = rwa_rows(driver, "Host")
      for link in storage.find_relations(driver, "Uses") {
        out.push(@debug.to_string(link))
      }
      for key in ["entry", ..iskm_state_keys(driver)] {
        out.push(@debug.to_string((key, storage.get_global_value(driver, key))))
      }
      out
    }
    for write in writes {
      let (what, owned_by, record, column, run) = write
      for id in ["found", "whole", "top", "other", "mark", "entry", "made"] {
        let before = all_rows()
        let refused = try {
          @driver.with_transaction(cap, driver, async fn(tx) {
            run(ctrl, tx, owner(id))
          })
          None
        } catch {
          err => Some(err)
        }
        if id == owned_by {
          guard refused is None else {
            fail("\{what} by \{id}: \{@debug.to_string(refused)}")
          }
          continue
        }
        guard refused
          is Some(
            MigrationError::Runtime(ComputationFailed(computation~, message~)),
          ) &&
          computation == id &&
          message.contains("'\{column}' on '\{record}'") else {
          fail("\{what} by \{id}: \{@debug.to_string(refused)}")
        }
        assert_eq(all_rows(), before)
      }
    }
  })
}
