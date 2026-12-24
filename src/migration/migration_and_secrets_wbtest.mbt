///|
/// One row of `Vault` with a secret text and a secret number gets a value for its new column `made`,
/// of the kind that `property` says, from the application: from a default generator, if
/// `generated`, else from the handler that rebuilds the computation of the column. `give` makes the
/// value from the row it is given.
///
/// Gives how the migration ended, which of the secrets the error and the note of the failed run
/// tell, that note, and the value of `made`.
async fn mas_run(
  driver : &@driver.DatabaseDriver,
  generated : Bool,
  property : (@core.DefaultValueSpec?) -> @core.Property,
  give : (@storage.Record) -> @driver.SqlValue raise MigrationError,
) -> String raise Error {
  let controller = fn(version : String) -> @runtime.Controller raise Error {
    let own = [
      @core.Property::string("label"),
      @core.Property::string("token", sensitivity=Secret),
      @core.Property::int("pin", sensitivity=Secret),
    ]
    let schema = if generated {
      @core.Schema::compile([
        @core.SchemaModule::new("mas", entities=[
          @core.Entity::new(
            "Vault",
            properties=if version == "1" {
              own
            } else {
              [..own, property(Some(NamedGenerator("made")))]
            },
          ),
        ]),
      ])
    } else {
      @core.Schema::compile([
        @core.SchemaModule::new(
          "mas",
          entities=[
            @core.Entity::new("Vault", properties=[..own, property(None)]),
            @core.Entity::new("Src", properties=[@core.Property::string("code")]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("made"),
              version=Some(version),
              target=Property(record="Vault", property="made"),
              spec=Custom(
                @core.CustomComputationSpec::new(name="made", event_deps=[
                  @core.EventDepSpec::new("e", "Src", mutation_type=Create),
                ]),
              ),
            ),
          ],
        ),
      ])
    }
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_custom_handlers(
      "made",
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_ctx, _host, _deps) => Skip),
        apply_event=Some((_ctx, _event, _host, _current) => Skip),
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
  let engine = MigrationEngine::new()
  let first = controller("1")
  ignore(engine.setup(first, options=SetupMigrationOptions::install()))
  ignore(
    first
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Vault",
      Map([
        ("id", Text("v1")),
        ("label", Text("first")),
        ("token", Text("TOK-SECRET-1")),
        ("pin", Int(48151623L)),
      ]),
    ),
  )
  let second = controller("2")
  let handler : EventRebuildHandlerFn = ctx => ctx.record.map(row => give(row))
  let event_rebuild = Map([("default_event_handler", handler)])
  for c in engine.build_manifest(second.schema).computations {
    event_rebuild[c.data_context] = handler
  }
  let handlers = MigrationHandlers::new(
    event_rebuild~,
    default_generators=Map([
      ("made", (_record, _property, row, _now_ms) => give(row)),
    ]),
  )
  let tells = (text : String) => {
    if text.contains("TOK-SECRET-1") || text.contains("48151623") {
      "a secret"
    } else {
      "nothing"
    }
  }
  let ended = try {
    let diff = engine.generate_migration_diff(second, handlers~)
    ignore(
      engine.migrate(
        second,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, exec_test_build_decisions(diff)),
          ),
          handlers~,
        ),
      ),
    )
    "done"
  } catch {
    err => "refused, tells " + tells(@debug.to_string(err))
  }
  let note = match load_latest_migration_run(driver) {
    Some({ error_message: Some(text), .. }) =>
      ", noted \{text}, tells \{tells(text)}"
    _ => ""
  }
  let made = driver.query("SELECT * FROM \"Vault\"", [])[0].get("made")
  "\{ended}\{note}; made \{@debug.to_string(made.unwrap_or(Null))}"
}

///|
/// The answer of `body` on SQLite, which on PostgreSQL has to be the same.
async fn mas_on_both(
  name : String,
  body : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let answers : Array[String] = []
  iskm_on_both(name, async fn(driver) { answers.push(body(driver)) })
  if answers.iter().all(answer => answer == answers[0]) {
    answers[0]
  } else {
    answers.join("\n-- but on PostgreSQL --\n")
  }
}

///|
async test "migration and secrets: a default generator is not given the secret columns" {
  let given = mas_on_both("mas_given", async fn(driver) {
    mas_run(
      driver,
      true,
      default_value => @core.Property::string("made", default_value~),
      row => {
        let columns = row.fields.keys().collect()
        columns.sort_by((a, b) => a.lexical_compare(b))
        Text(columns.filter(name => name != "made").join(" "))
      },
    )
  })
  assert_eq(given, "done; made Text(\"id label\")")
}

///|
/// The text of the error goes to who runs the migration, and nowhere else.
async test "migration and secrets: a failed run is noted by which error it was" {
  let noted = mas_on_both("mas_noted", async fn(driver) {
    let errors : Array[MigrationError] = [
      InvalidApprovedDiff(message="not for TOK-SECRET-1"),
      Runtime(
        ActionRejected(
          interaction="i",
          code="TOK-SECRET-1",
          message="TOK-SECRET-1",
          status_hint=None,
          retryable=false,
          params=None,
        ),
      ),
      Driver(QueryFailed(sqlstate=Some("22P02"), message="TOK-SECRET-1")),
    ]
    let told : Array[String] = []
    for error in errors {
      reset_driver_tables(driver)
      told.push(
        mas_run(
          driver,
          true,
          default_value => @core.Property::string("made", default_value~),
          _row => raise error,
        ),
      )
    }
    "\n" + told.join("\n")
  })
  assert_eq(
    noted,
    (
      #|
      #|refused, tells a secret, noted {"kind":"InvalidApprovedDiff"}, tells nothing; made Null
      #|refused, tells a secret, noted {"code_not_stored":true,"kind":"ActionRejected"}, tells nothing; made Null
      #|refused, tells a secret, noted {"code":"22P02","kind":"QueryFailed"}, tells nothing; made Null
    ),
  )
}

///|
/// SQLite keeps what it is given in a column of any type, and PostgreSQL repeats it in its error.
async test "migration and secrets: a value of another kind than its column is refused, and not repeated" {
  let refused = mas_on_both("mas_kinds", async fn(driver) {
    let told : Array[String] = []
    let kinds : Array[(String, (@core.DefaultValueSpec?) -> @core.Property)] = [
      ("int", d => @core.Property::int("made", nullable=true, default_value=d)),
      (
        "timestamp",
        d => @core.Property::timestamp("made", nullable=true, default_value=d),
      ),
      (
        "float",
        d => @core.Property::float("made", nullable=true, default_value=d),
      ),
      (
        "decimal",
        d => {
          @core.Property::decimal(
            "made",
            precision=10,
            scale=2,
            nullable=true,
            default_value=d,
          )
        },
      ),
      (
        "boolean",
        d => @core.Property::boolean("made", nullable=true, default_value=d),
      ),
      (
        "json",
        d => @core.Property::json("made", nullable=true, default_value=d),
      ),
    ]
    for generated in [true, false] {
      for kind in kinds {
        reset_driver_tables(driver)
        let by = if generated { "a generator" } else { "a handler" }
        told.push(
          "\{by}, \{kind.0}: " +
          mas_run(driver, generated, kind.1, _row => Text("TOK-SECRET-1")),
        )
      }
    }
    "\n" + told.join("\n")
  })
  assert_eq(
    refused,
    (
      #|
      #|a generator, int: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a generator, timestamp: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a generator, float: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a generator, decimal: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a generator, boolean: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a generator, json: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, int: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, timestamp: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, float: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, decimal: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, boolean: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
      #|a handler, json: refused, tells nothing, noted {"kind":"InvalidRecord"}, tells nothing; made Null
    ),
  )
}

///|
/// What PostgreSQL reads as a value of the column is one.
async test "migration and secrets: a value that is one of its column is written" {
  let written = mas_on_both("mas_written", async fn(driver) {
    mas_run(
      driver,
      true,
      default_value => @core.Property::int("made", default_value~),
      row => Int(row.fields.length().to_int64()),
    )
  })
  assert_eq(written, "done; made Int(3)")
}
