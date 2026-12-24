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
    (
      "another default, the same as a float",
      int(ddm_big(992)),
      int(ddm_big(993)),
      Nothing,
      "Int 9007199254740993, Int 9007199254740993, Int 18014398509481986, 2 runs",
    ),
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
      Some((String, Some("5"))),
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

///|
/// 9007199254740`last`, as it is written: 992 and 993 are one float.
fn ddm_big(last : Int32) -> Json {
  let text = "9007199254740\{last}"
  Json::number(9007199254740992.0, repr=text)
}

///|
/// Moves what `before` declares, with the rows it is given, to what `after` declares, and gives the
/// changes that the migration tells, save those of computations, with the controller afterwards.
async fn ddm_moved(
  db : &@driver.DatabaseDriver,
  before : @core.Schema,
  after : @core.Schema,
  rows : Array[(String, Map[String, @driver.SqlValue])],
) -> (Array[String], @runtime.Controller) raise Error {
  let first = @computations.new_controller(before, db)
  let _ = MigrationEngine::new().setup(
    first,
    options=SetupMigrationOptions::install(),
  )
  let writer = first.test_writer(@test_support.TestCap::mint())
  for row in rows {
    let _ = writer.create_fact(row.0, row.1)
  }
  let next = @computations.new_controller(after, db)
  let diff = MigrationEngine::new().generate_migration_diff(next)
  let _ = MigrationEngine::new().migrate(
    next,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff, exec_test_build_decisions(diff)),
      ),
    ),
  )
  let told = []
  for change in diff.changes {
    match change {
      Property(id~, ..) | Dictionary(id~, ..) | FilteredPredicate(id~, ..) =>
        told.push(id)
      _ => ()
    }
  }
  (told, next)
}

///|
async test "a migration sees that a number beyond 2^53 is another one" {
  let schema = (last : Int32) => {
    let row = @core.Entity::new("Row", properties=[
      @core.Property::int("n"),
      @core.Property::int(
        "with_default",
        default_value=Some(@core.DefaultValueSpec::literal(ddm_big(last))),
      ),
    ])
    @core.Schema::compile([
      @core.SchemaModule::new(
        "ddm",
        entities=[
          row,
          @core.Entity::filtered(
            "Chosen",
            base_entity="Row",
            match_exp=@core.BoolExp::atom("n", @core.MatchOp::eq(ddm_big(last))),
          ),
        ],
        dictionaries=[
          @core.RealDictionary::new("chosen", Int),
          @core.RealDictionary::new(
            "price",
            Decimal(precision=30, scale=2),
            default_value=Some(
              @core.DefaultValueSpec::literal(
                Json::number(
                  9007199254740992.0,
                  repr="9007199254740992.0\{last - 991}",
                ),
              ),
            ),
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=Global("chosen"),
            spec=Count(@core.CountSpec::new(record_name="Chosen")),
          ),
        ],
      ),
    ])
  }
  iskm_on_both("ddm_big", async fn(db) {
    let rows : Array[(String, Map[String, @driver.SqlValue])] = [
      ("Row", { "n": Int(9007199254740993L) }),
      ("Row", { "n": Int(9007199254740993L) }),
      ("Row", { "n": Int(9007199254740992L) }),
    ]
    let (told, after) = ddm_moved(db, schema(992), schema(993), rows)
    told.sort()
    assert_eq(told, [
      "filtered-predicate:Chosen", "global:price", "property:Row.with_default",
    ])
    assert_eq(after.get_global_value("chosen"), Some(Int(2L)))
  })
}

///|
async test "a migration that changes the default of a computed dictionary computes it again" {
  let schema = (default_value : Json?) => {
    let specs : Array[(String, @core.ComputationSpec)] = [
      ("least", Min(@core.MinSpec::new(record_name="Row", value_field="n"))),
      ("most", Max(@core.MaxSpec::new(record_name="Row", value_field="n"))),
      (
        "latest",
        LatestBy(
          @core.LatestBySpec::new(
            record_name="Row",
            order_field="n",
            value_field="n",
          ),
        ),
      ),
    ]
    @core.Schema::compile([
      @core.SchemaModule::new(
        "ddm",
        entities=[
          @core.Entity::new("Row", properties=[@core.Property::int("n")]),
        ],
        dictionaries=specs.map(one => {
          @core.RealDictionary::new(
            one.0,
            Int,
            default_value=default_value.map(@core.DefaultValueSpec::literal),
          )
        }),
        computation_bindings=specs.map(one => {
          @core.ComputationBinding::new(target=Global(one.0), spec=one.1)
        }),
      ),
    ])
  }
  let cases : Array[(Json?, Json?, Bool, @driver.SqlValue)] = [
    (Some(5), Some(8), false, Int(8L)),
    (Some(ddm_big(992)), Some(ddm_big(993)), false, Int(9007199254740993L)),
    (None, Some(8), false, Int(8L)),
    (Some(5), None, false, Null),
    (Some(5), Some(8), true, Int(7L)),
  ]
  let wrong : Array[String] = []
  for one in cases {
    iskm_on_both("ddm_computed", async fn(db) {
      let rows : Array[(String, Map[String, @driver.SqlValue])] = if one.2 {
        [("Row", { "n": Int(7L) })]
      } else {
        []
      }
      let (_, after) = ddm_moved(db, schema(one.0), schema(one.1), rows)
      for name in ["least", "most", "latest"] {
        let got = after.get_global_value(name).unwrap_or(Null)
        if got != one.3 {
          wrong.push(
            "\{name}, \{@debug.to_string(one.0)} to \{@debug.to_string(one.1)}: \{@debug.to_string(got)}",
          )
        }
      }
    })
  }
  assert_eq(wrong, [])
}
