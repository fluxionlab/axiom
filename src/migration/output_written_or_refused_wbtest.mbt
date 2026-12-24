// What a full computation returns is written, or the computation fails: as a
// record is created or the application sets up, and as a migration rebuilds. The
// two say the same of every output on every kind of target.
//
// Every scenario runs on SQLite and on PostgreSQL, the migration in one
// transaction and in batches.

///|
fn owr_controller(
  driver : &@driver.DatabaseDriver,
  version : String,
  target : @core.BindingTarget,
  output : @runtime.ComputationOutput,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "owr",
      entities=[
        @core.Entity::new("Src", properties=[]),
        @core.Entity::new("Host", properties=[
          @core.Property::string("a", nullable=true),
          @core.Property::string("b", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Links"),
          source="Host",
          source_property="made",
          target="Made",
          target_property="hosts",
          cardinality=ManyToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::String)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("w"),
          version=Some(version),
          target~,
          spec=Custom(
            @core.CustomComputationSpec::new(name="w", data_deps=[
              @core.DataDepSpec::new(
                "s",
                RecordDep(
                  record_name="Src",
                  attribute_query=["id"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "w",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_, _, _) => output),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
/// The columns of the host and the dictionary entry, or that the computation
/// `w` failed.
async fn owr_outcome(
  driver : &@driver.DatabaseDriver,
  run : async () -> Unit raise Error,
) -> String {
  try {
    run()
    let row = driver.query("SELECT \"a\", \"b\" FROM \"Host\"", [])[0]
    let entry = driver.query(
      "SELECT \"value_text\" FROM \"_RealDictionary_\" WHERE \"key\" = 'g'",
      [],
    )
    let text = fn(value : @driver.SqlValue?) {
      match value {
        Some(Text(text)) => text
        _ => "-"
      }
    }
    "a \{text(row.get_at(0))}, b \{text(row.get_at(1))}, g \{if entry.is_empty() { "-" } else { text(entry[0].get_at(0)) }}"
  } catch {
    err =>
      if @debug.to_string(err).contains("ComputationFailed") {
        "w failed"
      } else {
        @debug.to_string(err)
      }
  }
}

///|
async test "the output of a full computation is written or refused, at run time as in a migration" {
  let one_column : @core.BindingTarget = Property(record="Host", property="a")
  let one_of_group : @core.BindingTarget = Properties(record="Host", properties=[
    "a",
  ])
  let group : @core.BindingTarget = Properties(record="Host", properties=[
    "a", "b",
  ])
  let value : @runtime.ComputationOutput = Value(Text("new"))
  let patch : @runtime.ComputationOutput = RecordPatch(
    Map([("a", Text("new"))]),
  )
  let fallback : @runtime.ComputationOutput = FullRecomputeFallback("no way")
  let nothing = "a -, b -, g -"
  let column = "a new, b -, g -"
  let failed = "w failed"
  let cases : Array[(@core.BindingTarget, @runtime.ComputationOutput, String)] = [
    (Global("g"), value, "a -, b -, g new"),
    (Global("g"), patch, failed),
    (Global("g"), fallback, failed),
    (one_column, value, column),
    (one_column, patch, column),
    (one_column, fallback, failed),
    (one_column, Skip, nothing),
    (one_of_group, value, column),
    (one_of_group, patch, column),
    (one_of_group, fallback, failed),
    (group, value, failed),
    (group, patch, column),
    (group, fallback, failed),
    (group, Skip, nothing),
    (Entity("Made"), value, failed),
    (Entity("Made"), patch, failed),
    (Entity("Made"), fallback, failed),
    (Entity("Made"), Mutations, nothing),
    (Relation("Links"), value, failed),
    (Relation("Links"), patch, failed),
    (Relation("Links"), fallback, failed),
    (Relation("Links"), Mutations, nothing),
  ]
  let wrong : Array[String] = []
  for case in cases {
    let (target, output, expected) = case
    let label = "\{@debug.to_string(target)} \{@debug.to_string(output)}"
    let create = async fn(ctrl : @runtime.Controller) -> Unit raise Error {
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = writer.create_fact("Src", Map([]))
      let _ = writer.create_fact("Host", Map([]))
    }
    iskm_on_both("owr_run", async fn(driver) {
      let found = owr_outcome(driver, () => {
        let ctrl = owr_controller(driver, "1", target, output)
        let _ = MigrationEngine::new().setup(
          ctrl,
          options=SetupMigrationOptions::install(),
        )
        create(ctrl)
      })
      if found != expected {
        wrong.push("\{label} at run time: \{found}")
      }
    })
    // A migration rebuilds no custom computation of an entity or a relation.
    if target is (Entity(_) | Relation(_)) {
      continue
    }
    for batch_size in rwa_batch_sizes {
      iskm_on_both("owr_migrate", async fn(driver) {
        let engine = MigrationEngine::new()
        let first = owr_controller(driver, "1", target, Skip)
        let _ = engine.setup(first, options=SetupMigrationOptions::install())
        create(first)
        let found = owr_outcome(driver, () => {
          let second = owr_controller(driver, "2", target, output)
          let diff = engine.generate_migration_diff(second)
          let _ = engine.migrate(
            second,
            options=MigrationOptions::new(
              approved_diff=Some(
                approve_migration_diff(diff, exec_test_build_decisions(diff)),
              ),
              batch_size~,
            ),
          )
        })
        if found != expected {
          wrong.push(
            "\{label} in a migration, batches \{batch_size is Some(_)}: \{found}",
          )
        }
      })
    }
  }
  assert_eq(wrong, [])
}
