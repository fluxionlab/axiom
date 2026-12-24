// Two versions made at random, and a migration between them that is stopped at a
// statement. In both directions: while the version before reads everything as it
// was, it attaches, and what it writes then is migrated like the rest; when
// anything is otherwise, it is refused, and the migration can only be finished.
//
// The databases are compared with others that were migrated without a stop.

///|
#derive(Eq, Debug)
priv struct BtrModel {
  n : Int32
  m : Int32
  w : Int32
  declared : Int32
  one_to_one : Bool
  computed : String
  /// Another property: 1 without a value, 2 with one by default, 3 computed.
  added : Int32
  check : Int32
  /// Another relation, from 1 on: the cardinality, and whether it has a property.
  relation : Int32
}

///|
fn btr_number(name : String, kind : Int32) -> @core.Property {
  match kind {
    0 => @core.Property::int(name)
    1 => @core.Property::float(name)
    2 => @core.Property::decimal(name, precision=10, scale=2)
    _ => @core.Property::decimal(name, precision=14, scale=3)
  }
}

///|
fn btr_value(kind : Int32, whole : Int32) -> @driver.SqlValue {
  match kind {
    0 => Int(whole.to_int64())
    1 => Float(whole.to_double() + 0.5)
    2 => Decimal(c02_dec("\{whole}.25"))
    _ => Decimal(c02_dec("\{whole}.125"))
  }
}

///|
fn btr_text(value : @driver.SqlValue?) -> String {
  match value {
    Some(Int(n)) => "int \{n}"
    Some(Float(n)) => "float \{n}"
    Some(Decimal(n)) => "decimal " + n.to_string()
    Some(Text(text)) => text
    Some(Null) | None => "-"
    other => @debug.to_string(other)
  }
}

///|
fn btr_controller(
  driver : &@driver.DatabaseDriver,
  model : BtrModel,
) -> @runtime.Controller raise Error {
  let properties = [
    btr_number("n", model.n),
    @core.Property::string("c", nullable=true),
  ]
  match model.added {
    0 => ()
    1 | 3 => properties.push(@core.Property::string("added", nullable=true))
    _ =>
      properties.push(
        @core.Property::string(
          "added",
          nullable=true,
          default_value=Some(
            @core.DefaultValueSpec::literal(Json::string("by default")),
          ),
        ),
      )
  }
  let check_constraints = if model.check == 0 {
    []
  } else {
    [
      @core.CheckConstraint::new(
        "small",
        Compare(
          op=Lte,
          lhs=@core.ScalarExpr::col("n"),
          rhs=@core.ScalarExpr::int(if model.check == 1 { 1000 } else { 500 }),
        ),
      ),
    ]
  }
  let (cardinality, is_symmetric) = rrk_declarations[model.declared]
  let relations = [
    @core.Relation::new(
      name=Some("Ra"),
      source="Aa",
      source_property="ra",
      target="Aa",
      target_property=if is_symmetric { "ra" } else { "ra_of" },
      cardinality~,
      is_symmetric~,
      properties=[btr_number("w", model.w)],
    ),
    @core.Relation::new(
      name=Some("Rk"),
      source="Aa",
      source_property="rk",
      target="Bb",
      target_property="rk_of",
      cardinality=if model.one_to_one { OneToOne } else { ManyToOne },
    ),
  ]
  if model.relation > 0 {
    let kinds : Array[@core.Cardinality] = [
      OneToOne,
      ManyToMany,
      ManyToOne,
      OneToMany,
      ManyToOne,
      OneToOne,
    ]
    relations.push(
      @core.Relation::new(
        name=Some("Rn"),
        source="Aa",
        source_property="rn",
        target="Bb",
        target_property="rn_of",
        cardinality=kinds[model.relation - 1],
        properties=if model.relation <= 4 {
          [@core.Property::string("z")]
        } else {
          []
        },
      ),
    )
  }
  let binding = (property : String, version : String) => {
    @core.ComputationBinding::new(
      id=Some("of_\{property}"),
      version=Some(version),
      target=Property(record="Aa", property~),
      spec=Custom(
        @core.CustomComputationSpec::new(name="of_n", data_deps=[
          @core.DataDepSpec::new(
            "a",
            RecordDep(
              record_name="Aa",
              attribute_query=["id", "n"],
              match_exp=None,
            ),
          ),
        ]),
      ),
    )
  }
  let computation_bindings = [binding("c", model.computed)]
  if model.added == 3 {
    computation_bindings.push(binding("added", "1"))
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "btr",
      entities=[
        @core.Entity::new("Aa", properties~, check_constraints~),
        @core.Entity::new("Bb", properties=[btr_number("m", model.m)]),
      ],
      relations~,
      computation_bindings~,
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "of_n",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        host,
        _,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let row = ctx.find_one(
          "Aa",
          @storage.MatchExp::Eq("id", Text(host.unwrap_or(""))),
        )
        Value(
          Text(
            "version \{model.computed} of \{btr_text(row.bind(r => r.get("n")))}",
          ),
        )
      }),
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
async fn btr_install(
  ctrl : @runtime.Controller,
  model : BtrModel,
) -> Unit raise Error {
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in 0..<3 {
    let _ = writer.create_fact(
      "Aa",
      Map([("id", Text("a\{i}")), ("n", btr_value(model.n, i * 7 + 3))]),
    )
  }
  for i in 0..<2 {
    let _ = writer.create_fact(
      "Bb",
      Map([("id", Text("b\{i}")), ("m", btr_value(model.m, 40 + i))]),
    )
  }
  for i in 0..<3 {
    let _ = writer.create_relation(
      "Ra",
      "a\{i}",
      "a\{(i + 1) % 3}",
      properties=Map([("w", btr_value(model.w, 90 + i))]),
    )
  }
  for i in 0..<2 {
    let _ = writer.create_relation("Rk", "a\{i}", "b\{i}")
  }
}

///|
/// A new row before those a batch may have done with, another value in one of
/// them, and one that goes.
async fn btr_write_on(
  ctrl : @runtime.Controller,
  model : BtrModel,
) -> Unit raise Error {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Aa",
    Map([("id", Text("a00")), ("n", btr_value(model.n, 60))]),
  )
  let _ = writer.update_fact(
    "Aa",
    Eq("id", Text("a0")),
    Map([("n", btr_value(model.n, 70))]),
  )
  let _ = writer.delete_fact("Aa", Eq("id", Text("a2")))
}

///|
async fn btr_dump(
  ctrl : @runtime.Controller,
  model : BtrModel,
) -> String raise Error {
  let out : Array[String] = []
  let of_record = (row : @storage.Record, names : Array[String]) => {
    names.map(name => btr_text(row.get(name))).join(", ")
  }
  let of_a = ["id", "n", "c"]
  if model.added > 0 {
    of_a.push("added")
  }
  for row in ctrl.find_records("Aa") {
    out.push(of_record(row, of_a))
  }
  for row in ctrl.find_records("Bb") {
    out.push(of_record(row, ["id", "m"]))
  }
  for row in ctrl.find_relations("Ra") {
    out.push("Ra " + of_record(row, ["source_id", "target_id", "w"]))
  }
  for row in ctrl.find_relations("Rk") {
    out.push("Rk " + of_record(row, ["source_id", "target_id"]))
  }
  out.sort()
  out.join("; ")
}

///|
/// Through `faulty`, if given, which fails at the statement `at` of the migration.
async fn btr_migrate(
  driver : &@driver.DatabaseDriver,
  model : BtrModel,
  batch_size? : Int32,
  faulty? : FaultInjectingDriver,
  at~ : Int32 = 0,
) -> String {
  let on : &@driver.DatabaseDriver = if faulty is Some(faulty) {
    let on : &@driver.DatabaseDriver = faulty
    on
  } else {
    driver
  }
  let outcome = try {
    let engine = MigrationEngine::new()
    let ctrl = btr_controller(on, model)
    let diff = engine.generate_migration_diff(ctrl)
    let options = MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff, exec_test_build_decisions(diff)),
      ),
      batch_size~,
    )
    if faulty is Some(faulty) {
      faulty.arm(at)
    }
    let _ = engine.migrate(ctrl, options~)
    if faulty is Some(faulty) && faulty.triggered_at() is Some(_) {
      "ok, though a statement failed"
    } else {
      "ok"
    }
  } catch {
    err => btv_error(err)
  }
  if faulty is Some(faulty) {
    faulty.disarm()
  }
  outcome
}

///|
/// What a database has come to that was migrated without a stop.
priv struct BtrGoal {
  outcome : String
  rows : String
  indexes : Array[String]
}

///|
/// The rules that the version `ctrl` declares, and the database does not hold
/// rows to.
async fn btr_missing_rules(
  ctrl : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
) -> Int32 raise Error {
  let storage = ctrl.storage(@kernel.Cap::mint())
  let catalog = introspect_database_catalog(driver)
  let missing = find_constraint_reconciliation_violations(storage, catalog)
  missing.append(relation_index_violations(storage, catalog))
  missing.length()
}

///|
/// `rounds` pairs of versions, stopped at every statement if `stride` is 1, or at
/// one of so many.
async fn btr_run(
  seed : UInt64,
  rounds : Int32,
  stride : Int32,
  open : async () -> &@driver.DatabaseDriver raise Error,
  close : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Map[String, Int32] raise Error {
  let mut state = seed
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33) % n.to_uint64()).to_int()
  }
  let one_in = (n : Int32) => next(n) == 0
  let wider = (kind : Int32) => {
    match kind {
      0 => next(4)
      2 => 2 + next(2)
      _ => kind
    }
  }
  let changed = (n : Int32, kept : Int32, other : (Int32) -> Int32) => {
    if one_in(n) {
      other(kept)
    } else {
      kept
    }
  }
  let later = (model : BtrModel) => {
    // Half of them only add, and can be left at any statement.
    if one_in(2) {
      let relation = changed(2, 0, _ => 1 + next(6))
      return { ..model, added: 1 + next(3), relation, }
    }
    {
      n: changed(2, model.n, wider),
      m: changed(3, model.m, wider),
      w: changed(3, model.w, wider),
      declared: changed(4, model.declared, _ => next(5)),
      one_to_one: model.one_to_one != one_in(12),
      computed: changed(2, 1, _ => 2).to_string(),
      added: changed(3, 0, _ => next(4)),
      check: changed(5, model.check, _ => next(3)),
      relation: changed(3, 0, _ => 1 + next(6)),
    }
  }
  let tally : Map[String, Int32] = Map([])
  let count = (what : String) => tally[what] = tally.get(what).unwrap_or(0) + 1
  for round in 0..<rounds {
    let first : BtrModel = {
      n: [0, 0, 2][next(3)],
      m: [0, 2][next(2)],
      w: [0, 0, 2][next(3)],
      declared: next(5),
      one_to_one: one_in(2),
      computed: "1",
      added: 0,
      check: next(3),
      relation: 0,
    }
    let second = later(first)
    let third = { ..later(first), computed: ["1", "3"][next(2)], }
    let batch_size = [None, Some(1), Some(1), Some(2)][next(4)]
    let after_it = one_in(2)
    let connection_lost = !one_in(4)
    if second == first {
      count("the same version")
      continue
    }
    let reach = async fn(to : BtrModel, written : Bool) -> BtrGoal raise Error {
      let driver = open()
      btr_install(btr_controller(driver, first), first)
      if written {
        btr_write_on(btr_controller(driver, first), first)
      }
      let outcome = if to == first { "ok" } else { btr_migrate(driver, to) }
      let of = if outcome == "ok" { to } else { first }
      let goal = {
        outcome,
        rows: btr_dump(btr_controller(driver, of), of),
        indexes: rrk_indexes(driver),
      }
      close(driver)
      goal
    }
    let before = reach(first, false)
    let goal = reach(second, false)
    let goal_written = reach(second, true)
    let other_goal = reach(third, false)
    let mut at = 1 + next(stride)
    while true {
      let driver = open()
      btr_install(btr_controller(driver, first), first)
      let faulty = FaultInjectingDriver::wrap(
        driver,
        fail_after_execute=after_it,
        hard_kill_after_trigger=connection_lost,
      )
      let stopped = btr_migrate(driver, second, batch_size?, faulty~, at~)
      if stopped == "ok" || faulty.triggered_at() is None {
        assert_eq((round, stopped), (round, goal.outcome))
        close(driver)
        break
      }
      let here = "round \{round}, \{@debug.to_string(first)} -> \{@debug.to_string(second)}, batches \{@debug.to_string(batch_size)}, at \{at} (\{faulty.triggered_op().unwrap_or("")} \{faulty.triggered_sql().unwrap_or("")})"
      let finish = async fn(goal : BtrGoal) -> Unit raise Error {
        let outcome = btr_migrate(
          driver,
          second,
          batch_size?=if one_in(2) { batch_size } else { None },
        )
        assert_eq((here, outcome), (here, goal.outcome))
        if goal.outcome == "ok" {
          let ctrl = btr_controller(driver, second)
          assert_eq((here, btv_attach(ctrl)), (here, "Some(Exact)"))
          assert_eq((here, btr_dump(ctrl, second)), (here, goal.rows))
          assert_eq((here, rrk_indexes(driver)), (here, goal.indexes))
        }
      }
      let old = btr_controller(driver, first)
      // Only the engine and its hook look at the manifest.
      let way = if load_migration_manifest(driver) is Some(there) &&
        there.model_hash ==
        MigrationEngine::new().build_manifest(old.schema).model_hash {
        btv_ways[next(btv_ways.length())]
      } else {
        "engine"
      }
      let here = "\{here}, by the way '\{way}'"
      let attached = btv_attach_by(way, old)
      if attached.has_prefix("unfinished") {
        let rows = btr_dump(btr_controller(driver, first), first)
        assert_true(rows != before.rows, msg="refused, values same: \{here}")
        assert_eq((here, btv_discard(driver)), (here, attached))
        finish(goal)
        count("refused, and finished")
      } else if attached == "another model" ||
        attached == "Some(DeclaredCompatible)" {
        // It has all behind it but its last mark.
        let ctrl = btr_controller(driver, second)
        assert_eq((here, btv_attach(ctrl)), (here, "Some(Exact)"))
        assert_eq((here, btr_dump(ctrl, second)), (here, goal.rows))
        count("done")
      } else {
        assert_eq((here, attached), (here, "ok"))
        assert_eq((here, btr_dump(old, first)), (here, before.rows))
        assert_eq((here, btr_missing_rules(old, driver)), (here, 0))
        match next(4) {
          0 => {
            finish(goal)
            count("attached, and finished")
          }
          1 => {
            btr_write_on(old, first)
            finish(goal_written)
            count("attached and written, and finished")
          }
          choice => {
            let discarded = btv_discard(driver)
            assert_true(
              discarded is ("true" | "no run"),
              msg="\{here}: \{discarded}",
            )
            let old = btr_controller(driver, first)
            assert_eq((here, btv_attach(old)), (here, "Some(Exact)"))
            assert_eq((here, btr_missing_rules(old, driver)), (here, 0))
            if choice == 2 {
              btr_write_on(old, first)
              finish(goal_written)
              count("discarded and written, and begun again")
            } else if third != first && other_goal.outcome == "ok" {
              let outcome = btr_migrate(driver, third, batch_size?)
              if outcome.contains("a migration that was discarded") {
                count("another refused for what was left")
              } else {
                assert_eq((here, outcome), (here, "ok"))
                let ctrl = btr_controller(driver, third)
                assert_eq((here, btv_attach(ctrl)), (here, "Some(Exact)"))
                assert_eq(
                  (here, btr_dump(ctrl, third)),
                  (here, other_goal.rows),
                )
                assert_eq((here, btr_missing_rules(ctrl, driver)), (here, 0))
                count("discarded, and another")
              }
            }
          }
        }
      }
      close(driver)
      at = at + 1 + (if stride > 1 { next(stride) } else { 0 })
    }
  }
  tally
}

///|
async test "a stopped migration on SQLite leaves the version before all, or is finished" {
  let tally = btr_run(
    20261232UL,
    30,
    6,
    () => @driver.SqliteDriver::open_memory(),
    driver => driver.close(),
  )
  // Each of the ways has been gone.
  for
    way in [
      "refused, and finished", "attached, and finished", "attached and written, and finished",
      "discarded and written, and begun again", "discarded, and another", "done",
    ] {
    assert_true(tally.get(way).unwrap_or(0) > 4, msg=way)
  }
}

///|
async test "a stopped migration on PostgreSQL leaves the version before all, or is finished" {
  let _ : Unit = @driver.with_isolated_pg_db("btr_stopped", async fn(pg) {
    let tally = btr_run(
      20261226UL,
      6,
      12,
      () => {
        rrk_empty(pg)
        pg
      },
      _ => (),
    )
    assert_true(
      tally.get("attached and written, and finished").unwrap_or(0) > 1,
    )
  })
}
