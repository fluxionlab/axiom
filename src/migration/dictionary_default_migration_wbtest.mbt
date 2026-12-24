// The default of a dictionary that no computation gives a value is not stored: a migration that
// changes it changes what the dictionary gives, unless something has written it, and what is
// computed from the dictionary is computed again.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `mirror` is computed from `limit`, and `twice` from `mirror`; `runs` counts both. Without
/// `limit` there are none of them.
fn ddm_controller(
  db : &@driver.DatabaseDriver,
  limit : (@core.ScalarType, Json?)?,
  runs : Ref[Int32],
) -> @runtime.Controller raise Error {
  let bind = (name : String, of : String) => {
    @core.ComputationBinding::new(
      id=Some(name),
      target=Global(name),
      spec=Custom(
        @core.CustomComputationSpec::new(name~, data_deps=[
          @core.DataDepSpec::new("of", DictionaryDep(dictionary_name=of)),
        ]),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ddm",
      entities=[
        @core.Entity::new("Box", properties=[@core.Property::string("name")]),
      ],
      dictionaries=match limit {
        Some((scalar_type, default_value)) =>
          [
            @core.RealDictionary::new(
              "limit",
              scalar_type,
              default_value=default_value.map(@core.DefaultValueSpec::literal),
            ),
            @core.RealDictionary::new("mirror", Float),
            @core.RealDictionary::new("twice", Float),
          ]
        None => []
      },
      computation_bindings=if limit is Some(_) {
        [bind("mirror", "limit"), bind("twice", "mirror")]
      } else {
        []
      },
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  for one in [("mirror", 1L), ("twice", 2L)] {
    callbacks.register_custom_handlers(
      one.0,
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_ctx, _host, deps) => {
          runs.val += 1
          Value(
            match deps.get("of") {
              Some(Value(Some(Int(n)))) => Int(n * one.1)
              Some(Value(Some(Text(text)))) => Text(text)
              _ => Int(-1L)
            },
          )
        }),
      ),
    )
  }
  @computations.new_controller(schema, db, callbacks=Some(callbacks))
}

///|
priv enum DdmWrite {
  Nothing
  Set
  AddZero
}

///|
async test "a migration that changes the default of a dictionary computes what reads it again" {
  let int = (n : Json) => Some((@core.ScalarType::Int, Some(n)))
  let unset : (@core.ScalarType, Json?)? = Some((Int, None))
  // Before and after, how the value the default gives was written in between, and then what `limit`,
  // `mirror` and `twice` give and how many computations the migration ran.
  let cases : Array[
    (
      String,
      (@core.ScalarType, Json?)?,
      (@core.ScalarType, Json?)?,
      DdmWrite,
      String,
    ),
  ] = [
    ("another default", int(5), int(8), Nothing, "Int 8, Int 8, Int 16, 2 runs"),
    ("a first default", unset, int(8), Nothing, "Int 8, Int 8, Int 16, 2 runs"),
    (
      "no default any more",
      int(5),
      unset,
      Nothing,
      "none, Int -1, Int -2, 2 runs",
    ),
    (
      "another type",
      int(5),
      Some((String, Some(5))),
      Nothing,
      "Text 5, Text 5, Text 5, 2 runs",
    ),
    ("a new dictionary", None, int(8), Nothing, "Int 8, Int 8, Int 16, 2 runs"),
    // What was written stays, though it is what the default was.
    (
      "another default, the old one set",
      int(5),
      int(8),
      Set,
      "Int 5, Int 5, Int 10, 2 runs",
    ),
    (
      "another default, zero added to the old one",
      int(5),
      int(8),
      AddZero,
      "Int 5, Int 5, Int 10, 2 runs",
    ),
    (
      "the same default",
      int(5),
      int(5),
      Nothing,
      "Int 5, Int 5, Int 10, 0 runs",
    ),
  ]
  let show = (value : @driver.SqlValue?) => {
    match value {
      None => "none"
      Some(Int(n)) => "Int \{n}"
      Some(Text(text)) => "Text \{text}"
      Some(other) => @debug.to_string(other)
    }
  }
  let wrong : Array[String] = []
  for one in cases {
    iskm_on_both("ddm", async fn(db) {
      let runs = Ref(0)
      let before = ddm_controller(db, one.1, runs)
      let _ = MigrationEngine::new().setup(
        before,
        options=SetupMigrationOptions::install(),
      )
      let cap = @kernel.Cap::mint()
      let storage = before.storage(cap)
      match one.3 {
        Nothing => ()
        Set =>
          assert_true(
            storage.atomic_compare_and_set_global(
              cap,
              db,
              "limit",
              Int(5L),
              Int(5L),
            ),
          )
        AddZero =>
          assert_eq(
            storage.atomic_increment_global(cap, db, "limit", Int(0L)),
            Int(5L),
          )
      }
      runs.val = 0
      let after = ddm_controller(db, one.2, runs)
      let diff = MigrationEngine::new().generate_migration_diff(after)
      let _ = MigrationEngine::new().migrate(
        after,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, exec_test_build_decisions(diff)),
          ),
        ),
      )
      let values = []
      for name in ["limit", "mirror", "twice"] {
        values.push(show(after.get_global_value(name)))
      }
      let got = "\{values.join(", ")}, \{runs.val} runs"
      if got != one.4 {
        wrong.push("\{one.0}: \{got}, not \{one.4}")
      }
    })
  }
  assert_eq(wrong, [])
}
