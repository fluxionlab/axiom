// A migration to a schema whose rules the rows in the database break is refused
// before it changes anything, and names the rows. What only its computations
// decide is found in the transaction that has all of it, and that is taken back.
// Either way the version before goes on, and once the rows are right the same
// migration succeeds.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// With `empties` it makes no row of `Made` any more, and the migration to it takes
/// away those that are there.
fn rar_controller(
  driver : &@driver.DatabaseDriver,
  item : @core.Entity,
  links~ : @core.Cardinality = ManyToMany,
  computed? : @core.ComputationSpec,
  empties~ : Bool = false,
  version? : String,
  callbacks~ : @computations.ComputationCallbacks = @computations.ComputationCallbacks::new(),
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rar",
      entities=[
        item,
        @core.Entity::new("Other", properties=[@core.Property::string("t")]),
        @core.Entity::new("Src", properties=[@core.Property::float("v")]),
        @core.Entity::new("Made", properties=[@core.Property::string("t")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Links"),
          source="Item",
          source_property="others",
          target="Other",
          target_property="items",
          cardinality=links,
          properties=[@core.Property::string("note")],
        ),
      ],
      computation_bindings=[
        crp_bind(
          "made",
          Entity("Made"),
          crp_rows_of_src(),
          version=if empties { "2" } else { "1" },
        ),
        ..computed
        .map(spec => {
          @core.ComputationBinding::new(
            id=Some("c"),
            target=Property(record="Item", property="u"),
            spec~,
            version~,
          )
        })
        .iter(),
      ],
    ),
  ])
  callbacks.register_transform_data("rows", (_, _) => {
    if empties {
      []
    } else {
      [EntityRow(Map([("t", Text("made"))]))]
    }
  })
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
/// `Item` as it is in the version before, but for `q` and `u` as given.
fn rar_item(
  q~ : @core.Property = @core.Property::int("q"),
  u~ : @core.Property = @core.Property::string("u"),
  constraints~ : Array[@core.UniqueConstraint] = [],
  non_null_constraints~ : Array[@core.NonNullConstraint] = [],
  check_constraints~ : Array[@core.CheckConstraint] = [],
  indexes~ : Array[@core.IndexSpec] = [],
) -> @core.Entity {
  @core.Entity::new(
    "Item",
    properties=[q, u, @core.Property::string("s")],
    constraints~,
    non_null_constraints~,
    check_constraints~,
    indexes~,
  )
}

///|
async fn rar_ids(
  driver : &@driver.DatabaseDriver,
  statement : String,
) -> Array[String] raise Error {
  let ids = driver
    .query(statement, [])
    .filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text))
  ids..sort()
}

///|
/// What an error says of rows: the ids of those, by the rule, and what the
/// statement it gives finds. With `there` each has to give one.
async fn rar_told(
  driver : &@driver.DatabaseDriver,
  there~ : Bool,
  body : async () -> Unit,
) -> Array[(String, Array[String])] {
  try {
    body()
    []
  } catch {
    RowsAgainstSchema(found~, ..) => {
      let told : Array[(String, Array[String])] = []
      for rule in found {
        let ids = rule.ids.copy()
        ids.sort()
        assert_eq(rule.row_count, ids.length().to_int64())
        assert_eq(rule.statement is Some(_), there)
        if rule.statement is Some(statement) {
          assert_eq(rar_ids(driver, statement), ids)
        }
        told.push((rule.rule, ids))
      }
      told
    }
    err => [(@debug.to_string(err), [])]
  }
}

///|
async fn rar_dump(driver : &@driver.DatabaseDriver) -> String raise Error {
  driver
  .query("SELECT \"id\", \"q\", \"u\", \"s\" FROM \"Item\" ORDER BY \"id\"", [])
  .map(row => [0, 1, 2, 3].map(i => @debug.to_string(row.get_at(i))).join(" "))
  .join("; ")
}

///|
async test "rows that break a new rule stop a migration before it begins, by the values as they will be converted" {
  let decimal = (precision, scale) => {
    @core.Property::decimal("q", precision~, scale~)
  }
  let float = @core.Property::float("q")
  let at_most = (n : Int64) => {
    @core.CheckConstraint::new(
      "small",
      Compare(
        op=Lte,
        lhs=@core.ScalarExpr::col("q"),
        rhs=@core.ScalarExpr::int(n),
      ),
    )
  }
  let once = @core.UniqueConstraint::new("once", ["u"])
  let small = "'small' of 'Item'"
  // The next version, the rows (q, u, s) that it does not allow, the rule, and what
  // puts them right.
  let cases : Array[(@core.Entity, Array[String], String, String)] = [
    (
      rar_item(q=decimal(10, 2), constraints=[once]),
      ["8, 'x', 'x'", "9, 'x', 'x'"],
      "'once' of 'Item'",
      "\"u\" = \"id\"",
    ),
    (
      rar_item(constraints=[
        @core.UniqueConstraint::new(
          "once",
          ["u"],
          where_clause=Some(
            @core.BoolExp::atom(
              "s",
              Eq(@core.JsonLiteral::new(Json::string("x"))),
            ),
          ),
        ),
      ]),
      ["8, 'x', 'x'", "9, 'x', 'x'"],
      "'once' of 'Item'",
      "\"u\" = \"id\"",
    ),
    (
      rar_item(q=decimal(10, 2), indexes=[
        @core.IndexSpec::new("by_u", ["u", "q"], unique=true),
      ]),
      ["8, 'x', 'x'", "8, 'x', 'x'"],
      "'by_u' of 'Item'",
      "\"u\" = \"id\"",
    ),
    // The column has 800 in SQLite, for 8.00.
    (
      rar_item(q=decimal(10, 2), check_constraints=[at_most(7L)]),
      ["8, 'x', 'x'", "9, 'x', 'x'"],
      small,
      "\"q\" = 7",
    ),
    (
      rar_item(q=float, check_constraints=[at_most(7L)]),
      ["8, 'x', 'x'"],
      small,
      "\"q\" = 7",
    ),
    (
      rar_item(check_constraints=[at_most(7L)]),
      ["8, 'x', 'x'"],
      small,
      "\"q\" = 7",
    ),
    (
      rar_item(u=@core.Property::string("u", nullable=false)),
      ["1, NULL, 'x'"],
      "'u' is not null",
      "\"u\" = \"id\"",
    ),
    (
      rar_item(non_null_constraints=[@core.NonNullConstraint::new("has_u", "u")]),
      ["1, NULL, 'x'"],
      "'has_u' of 'Item'",
      "\"u\" = \"id\"",
    ),
    (
      rar_item(q=decimal(5, 2)),
      ["1000, 'x', 'x'", "-1000, 'x', 'x'"],
      "'q' as Decimal(5,2)",
      "\"q\" = 7",
    ),
    (
      rar_item(q=float),
      ["9007199254740993, 'x', 'x'"],
      "'q' as Float",
      "\"q\" = 7",
    ),
  ]
  // Also when the migration takes rows of another table away: what it does to those
  // is found by trying it, which is not to hide what is there.
  for tried in [(0, false), (cases.length(), true)] {
    for i, case in cases {
      let (next, rows, rule, correction) = case
      let (first, empties) = tried
      let i = first + i
      iskm_on_both("rar_before", async fn(driver) {
        // SQLite cannot add this constraint to a table that is there.
        if driver.dialect() is Sqlite && !next.non_null_constraints.is_empty() {
          return
        }
        let engine = MigrationEngine::new()
        let earlier = rar_controller(driver, rar_item())
        let _ = engine.setup(earlier, options=SetupMigrationOptions::install())
        let _ = earlier
          .test_writer(@test_support.TestCap::mint())
          .create_fact("Src", Map([("v", Float(1.0))]))
        let _ = driver.execute(
          "INSERT INTO \"Item\" (\"id\", \"q\", \"u\", \"s\") VALUES ('good', 7, 'good', 'x')",
          [],
        )
        // Approved while all rows were right.
        let ctrl = () => rar_controller(driver, next, empties~)
        let diff = engine.generate_migration_diff(ctrl())
        let options = MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, exec_test_build_decisions(diff)),
          ),
        )
        let bad = rows.mapi((k, row) => {
          (
            "bad\{k}",
            "INSERT INTO \"Item\" (\"id\", \"q\", \"u\", \"s\") VALUES ('bad\{k}', \{row})",
          )
        })
        for pair in bad {
          let _ = driver.execute(pair.1, [])
        }
        let before = rar_dump(driver)
        let expected = [(rule, bad.map(pair => pair.0))]
        let told = rar_told(driver, there=true, () => {
          let _ = engine.generate_migration_diff(ctrl())
        })
        assert_eq((i, told), (i, expected))
        for dry_run in [true, false] {
          let told = rar_told(driver, there=true, () => {
            let _ = engine.migrate(ctrl(), options={ ..options, dry_run, })
          })
          assert_eq((i, told), (i, expected))
        }
        assert_true(load_latest_migration_run(driver) is None)
        assert_eq((i, rar_dump(driver)), (i, before))
        assert_eq(
          (i, btv_attach(rar_controller(driver, rar_item()))),
          (i, "Some(Exact)"),
        )
        let _ = driver.execute(
          "UPDATE \"Item\" SET \{correction} WHERE \"id\" <> 'good'",
          [],
        )
        let _ = engine.migrate(ctrl(), options~)
        assert_eq((i, btv_attach(ctrl())), (i, "Some(Exact)"))
        assert_eq(
          rar_ids(driver, "SELECT \"id\" FROM \"Item\"").length(),
          rows.length() + 1,
        )
        assert_eq(
          ctrl().find_records("Made").length(),
          if empties {
            0
          } else {
            1
          },
        )
      })
    }
  }
}

///|
/// `u` computed from `s` in the next version, where it may be there only once,
/// and `q` converted.
async test "a rule that only computed values break takes the migration back, and it succeeds once they are right" {
  let next = (driver : &@driver.DatabaseDriver) => {
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_custom_handlers(
      "u",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          host,
          _,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          let row = ctx.find_one(
            "Item",
            @storage.MatchExp::Eq("id", Text(host.unwrap_or(""))),
          )
          Value(row.bind(r => r.get("s")).unwrap_or(Null))
        }),
      ),
    )
    rar_controller(
      driver,
      rar_item(q=@core.Property::decimal("q", precision=10, scale=2), constraints=[
        @core.UniqueConstraint::new("once", ["u"]),
      ]),
      computed=Custom(
        @core.CustomComputationSpec::new(name="u", data_deps=[
          @core.DataDepSpec::new(
            "a",
            RecordDep(
              record_name="Item",
              attribute_query=["id", "s"],
              match_exp=None,
            ),
          ),
        ]),
      ),
      callbacks~,
    )
  }
  for batch_size in rwa_batch_sizes {
    iskm_on_both("rar_computed", async fn(driver) {
      let engine = MigrationEngine::new()
      let _ = engine.setup(
        rar_controller(driver, rar_item()),
        options=SetupMigrationOptions::install(),
      )
      for
        row in [
          "'i1', 7, NULL, 'same'", "'i2', 8, NULL, 'same'", "'i3', 9, NULL, 'other'",
        ] {
        let _ = driver.execute(
          "INSERT INTO \"Item\" (\"id\", \"q\", \"u\", \"s\") VALUES (\{row})",
          [],
        )
      }
      let before = rar_dump(driver)
      for _ in 0..<2 {
        let told = rar_told(driver, there=false, () => {
          let outcome = engine.generate_migration_diff(next(driver))
          let _ = engine.migrate(
            next(driver),
            options=MigrationOptions::new(
              approved_diff=Some(
                approve_migration_diff(
                  outcome,
                  exec_test_build_decisions(outcome),
                ),
              ),
              batch_size~,
            ),
          )
        })
        assert_eq(told, [("'once' of 'Item'", ["i1", "i2"])])
        // Nothing of it is left, and the version before goes on.
        assert_eq(rar_dump(driver), before)
        assert_eq(btv_attach(rar_controller(driver, rar_item())), "Some(Exact)")
      }
      let _ = driver.execute(
        "UPDATE \"Item\" SET \"s\" = 'corrected' WHERE \"id\" = 'i2'",
        [],
      )
      assert_eq(btv_migrate(engine, next(driver), batch_size?), "ok")
      assert_eq(btv_attach(next(driver)), "Some(Exact)")
      assert_eq(rar_ids(driver, "SELECT \"u\" FROM \"Item\""), [
        "same", "other", "corrected",
      ])
    })
  }
}

///|
/// The rows of `Made` are made anew by the next version, and links to them would
/// go with the old ones. `Item.q` is converted, and an item may have one link.
async test "links that the new cardinality does not allow stop a migration that makes their other end anew" {
  let made = (driver : &@driver.DatabaseDriver, later : Bool) => {
    let version = if later { "2" } else { "1" }
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rar",
        entities=[
          @core.Entity::new("Item", properties=[
            if later {
              @core.Property::decimal("q", precision=10, scale=2)
            } else {
              @core.Property::int("q")
            },
          ]),
          @core.Entity::new("Src", properties=[@core.Property::float("v")]),
          @core.Entity::new("Made", properties=[@core.Property::string("t")]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Links"),
            source="Item",
            source_property="made",
            target="Made",
            target_property="items",
            cardinality=if later { ManyToOne } else { ManyToMany },
            properties=[@core.Property::string("note")],
          ),
        ],
        computation_bindings=[
          crp_bind("t", Entity("Made"), crp_rows_of_src(), version~),
        ],
      ),
    ])
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_transform_data("rows", (_, _) => {
      [EntityRow(Map([("t", Text("version " + version))]))]
    })
    @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(callbacks),
      ),
    )
  }
  iskm_on_both("rar_links", async fn(driver) {
    let engine = MigrationEngine::new()
    let ctrl = made(driver, false)
    let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Item",
      Map([("id", Text("i1")), ("q", Int(7L))]),
    )
    for id in ["s1", "s2"] {
      let _ = writer.create_fact("Src", Map([("id", Text(id))]))
    }
    for id in rar_ids(driver, "SELECT \"id\" FROM \"Made\"") {
      let _ = writer.create_relation("Links", "i1", id)
    }
    let refused = rrk_migrate(made(driver, true))
    let ctrl = made(driver, false)
    assert_eq((refused, btv_attach(ctrl)), (refused, "Some(Exact)"))
    assert_true(refused.contains("i1"), msg=refused)
    assert_eq(ctrl.find_records("Item").map(row => row.get("q")), [
      Some(Int(7L)),
    ])
    let _ = btv_discard(driver)
    let _ = driver.execute(
      "DELETE FROM \"rel_Links\" WHERE \"id\" = (SELECT MIN(\"id\") FROM \"rel_Links\")",
      [],
    )
    assert_eq(btv_migrate(engine, made(driver, true)), "ok")
    let ctrl = made(driver, true)
    assert_eq(btv_attach(ctrl), "Some(Exact)")
    assert_eq(ctrl.find_records("Item").map(row => btr_text(row.get("q"))), [
      "decimal 7.00",
    ])
  })
}

///|
/// SQLite holds the rows to a CHECK when it makes the table with it, which is
/// before anything is computed.
async test "a check of a column that is computed anew is of the new values, or refused where the table is made anew" {
  let next = (driver : &@driver.DatabaseDriver, version : String, small : Bool) => {
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_custom_handlers(
      "u",
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_, _, _) => Value(Text("of " + version))),
      ),
    )
    rar_controller(
      driver,
      rar_item(
        check_constraints=if small {
          [
            @core.CheckConstraint::new(
              "second",
              Compare(
                op=Eq,
                lhs=@core.ScalarExpr::col("u"),
                rhs=@core.ScalarExpr::str("of 2"),
              ),
            ),
          ]
        } else {
          []
        },
      ),
      computed=Custom(
        @core.CustomComputationSpec::new(name="u", data_deps=[
          @core.DataDepSpec::new(
            "a",
            RecordDep(
              record_name="Item",
              attribute_query=["id", "s"],
              match_exp=None,
            ),
          ),
        ]),
      ),
      version~,
      callbacks~,
    )
  }
  iskm_on_both("rar_check", async fn(driver) {
    let engine = MigrationEngine::new()
    let earlier = next(driver, "1", false)
    let _ = engine.setup(earlier, options=SetupMigrationOptions::install())
    let _ = earlier
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Item", Map([("q", Int(7L)), ("s", Text("x"))]))
    let u = "SELECT \"u\" FROM \"Item\""
    assert_eq(rar_ids(driver, u), ["of 1"])
    let at_once = btv_migrate(engine, next(driver, "2", true))
    if driver.dialect() is Sqlite {
      assert_true(at_once.contains("CheckViolation"), msg=at_once)
      assert_eq(rar_ids(driver, u), ["of 1"])
      assert_eq(btv_attach(next(driver, "1", false)), "Some(Exact)")
      assert_eq(btv_discard(driver), "true")
      assert_eq(btv_migrate(engine, next(driver, "2", false)), "ok")
      assert_eq(btv_migrate(engine, next(driver, "2", true)), "ok")
    } else {
      assert_eq(at_once, "ok")
    }
    assert_eq(rar_ids(driver, u), ["of 2"])
    assert_eq(btv_attach(next(driver, "2", true)), "Some(Exact)")
  })
}

///|
/// `Bb` relies on `Made`, and `Cc` on `Bb`. In the version `later` no row of `Made`
/// is made any more, and `u` is unique in the record `ruled`.
fn rar_reliance_controller(
  driver : &@driver.DatabaseDriver,
  ruled : String,
  later~ : Bool,
) -> @runtime.Controller raise Error {
  let with_u = (name : String) => {
    @core.Entity::new(
      name,
      properties=[@core.Property::string("u")],
      constraints=if later && ruled == name {
        [@core.UniqueConstraint::new("once", ["u"])]
      } else {
        []
      },
    )
  }
  let relies = (name : String, on : String, by : String) => {
    @core.Relation::new(
      name=Some(name),
      source=on,
      source_property="of_\{by}",
      target=by,
      target_property="on_\{on}",
      cardinality=OneToMany,
      is_target_reliance=true,
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rar",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::float("v")]),
        @core.Entity::new("Made", properties=[@core.Property::string("t")]),
        with_u("Bb"),
        with_u("Cc"),
      ],
      relations=[relies("Mb", "Made", "Bb"), relies("Bc", "Bb", "Cc")],
      computation_bindings=[
        crp_bind(
          "made",
          Entity("Made"),
          crp_rows_of_src(),
          version=if later { "2" } else { "1" },
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("rows", (_, _) => {
    if later {
      []
    } else {
      [EntityRow(Map([("t", Text("made"))]))]
    }
  })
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
/// Which rows go is known when the migration is tried, and not when the diff is
/// made.
async test "rows that go with those they rely on break no rule, and rows that stay do" {
  for ruled in ["Bb", "Cc"] {
    iskm_on_both("rar_reliance", async fn(driver) {
      let engine = MigrationEngine::new()
      let before = rar_reliance_controller(driver, ruled, later=false)
      let _ = engine.setup(before, options=SetupMigrationOptions::install())
      let w = before.test_writer(@test_support.TestCap::mint())
      for i in 0..<2 {
        let _ = w.create_fact("Src", Map([("v", Float(i.to_double()))]))
      }
      for i, made in before.find_records("Made") {
        for name in ["Bb", "Cc"] {
          let _ = w.create_fact(
            name,
            Map([("id", Text("\{name}\{i}")), ("u", Text("goes"))]),
          )
          // Two that rely on nothing.
          let _ = w.create_fact(
            name,
            Map([("id", Text("\{name}-stays\{i}")), ("u", Text("stays"))]),
          )
        }
        guard made.get("id") is Some(Text(id)) else { fail("no id") }
        let _ = w.create_relation("Mb", id, "Bb\{i}")
        let _ = w.create_relation("Bc", "Bb\{i}", "Cc\{i}")
      }
      let next = rar_reliance_controller(driver, ruled, later=true)
      let diff = engine.generate_migration_diff(next)
      let options = MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
      )
      let told = rar_told(driver, there=true, () => {
        let _ = engine.migrate(next, options~)
      })
      let stay = ["\{ruled}-stays0", "\{ruled}-stays1"]
      assert_eq(told.length(), 1)
      assert_eq(told[0].0, "'once' of '\{ruled}'")
      assert_true(stay.iter().all(id => told[0].1.contains(id)))
      assert_true(load_unfinished_migration_run(driver) is None)
      let before = rar_reliance_controller(driver, ruled, later=false)
      assert_eq(btv_attach(before), "Some(Exact)")
      let _ = before
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          ruled,
          Eq("id", Text(stay[1])),
          Map([("u", Text("other"))]),
        )
      let next = rar_reliance_controller(driver, ruled, later=true)
      let _ = engine.migrate(next, options~)
      for name in ["Bb", "Cc"] {
        assert_eq(rar_ids(driver, "SELECT \"id\" FROM \"\{name}\""), [
          "\{name}-stays0",
          "\{name}-stays1",
        ])
      }
    })
  }
}

///|
/// The rows are asked for before the migration begins, and another connection
/// writes on until the transaction that converts them has them.
async test "a number that comes after the rows were asked for is not converted to another" {
  let engine = MigrationEngine::new()
  let cases = [
    (@core.Property::float("q"), 9007199254740993L),
    (@core.Property::decimal("q", precision=5, scale=2), 1000L),
  ]
  for one in cases {
    let (next, number) = one
    let came : Map[String, Int32] = Map([])
    let ended : Map[String, Bool] = Map([])
    rrk_on_each("rar_race", 30, async fn(driver, i) {
      let on = @debug.to_string(driver.dialect())
      if ended.contains(on) {
        return
      }
      let before = rar_controller(driver, rar_item())
      let _ = engine.setup(before, options=SetupMigrationOptions::install())
      let _ = before
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Item", Map([("id", Text("a")), ("q", Int(7L))]))
      let model = installed_model(driver)
      let state = Ref("not yet")
      let beside : &@driver.DatabaseDriver = BtvBeside::{
        inner: driver,
        begun: 0,
        at: i + 1,
        meanwhile: () => {
          try {
            if installed_model(driver) == model {
              let _ = driver.execute(
                "INSERT INTO \"Item\" (\"id\", \"q\") VALUES ('b', \{number})",
                [],
              )
              state.val = "written"
            } else {
              state.val = "after"
            }
          } catch {
            err => state.val = @debug.to_string(err)
          }
        },
      }
      let ctrl = rar_controller(beside, rar_item(q=next))
      let outcome = try {
        let diff = engine.generate_migration_diff(ctrl)
        let _ = engine.migrate(
          ctrl,
          options=MigrationOptions::new(
            approved_diff=Some(
              approve_migration_diff(diff, exec_test_build_decisions(diff)),
            ),
          ),
        )
        "ok"
      } catch {
        err => @debug.to_string(err)
      }
      if state.val != "written" {
        assert_true(["not yet", "after"].contains(state.val), msg=state.val)
        ended[on] = true
        return
      }
      came[on] = came.get(on).unwrap_or(0) + 1
      assert_true(
        outcome != "ok",
        msg="before the transaction \{i + 1} on \{on}",
      )
      assert_eq(btv_attach(rar_controller(driver, rar_item())), "Some(Exact)")
      let there = driver.query("SELECT \"q\" FROM \"Item\" ORDER BY \"id\"", [])
      assert_eq(there.map(row => row.get_at(0)), [
        Some(Int(7L)),
        Some(Int(number)),
      ])
    })
    assert_true(came.values().all(n => n > 0) && !came.is_empty())
  }
}

///|
async fn installed_model(
  driver : &@driver.DatabaseDriver,
) -> String raise MigrationError {
  load_migration_manifest(driver).map_or("", manifest => manifest.model_hash)
}
