// A relation is held to its cardinality by indexes. After a migration they are the
// ones that a database built from the same schema has, whatever the relation was
// before; and links that break the new rule are named before anything is changed.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// What a relation can be declared to be: only links from many to many can be
/// symmetric.
let rrk_declarations : Array[(@core.Cardinality, Bool)] = [
  (OneToOne, false),
  (ManyToOne, false),
  (OneToMany, false),
  (ManyToMany, false),
  (ManyToMany, true),
]

///|
/// A relation of `Item` with a table of its own; with `merged`, two that share
/// one.
fn rrk_relations(
  declared : (@core.Cardinality, Bool),
  merged~ : Bool = false,
) -> Array[@core.Relation] {
  let (cardinality, is_symmetric) = declared
  let target_property = (ends : String) => {
    if is_symmetric {
      ends
    } else {
      ends + "_of"
    }
  }
  let relation = (name : String, ends : String) => {
    @core.Relation::new(
      name=Some(name),
      source="Item",
      source_property=ends,
      target="Item",
      target_property=target_property(ends),
      cardinality~,
      is_symmetric~,
      properties=[@core.Property::string("note", nullable=true)],
    )
  }
  if !merged {
    return [relation("Ra", "a")]
  }
  [
    relation("Ra", "a"),
    relation("Rb", "b"),
    @core.Relation::merged(
      name="Both",
      input_relations=["Ra", "Rb"],
      source="Item",
      source_property="all",
      target="Item",
      target_property=target_property("all"),
      cardinality~,
      is_symmetric~,
    ),
  ]
}

///|
fn rrk_controller(
  driver : &@driver.DatabaseDriver,
  relations : Array[@core.Relation],
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rrk",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::string("name", nullable=true),
        ]),
      ],
      relations~,
    ),
  ])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
}

///|
async fn rrk_install(ctrl : @runtime.Controller) -> Unit raise Error {
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["x", "y", "z", "p", "m", "n"] {
    let _ = w.create_fact("Item", Map([("id", Text(id))]))
  }
}

///|
async fn rrk_migrate(
  ctrl : @runtime.Controller,
  batch_size? : Int32,
  fault? : MigrationFaultInjector,
) -> String {
  let engine = MigrationEngine::new()
  rrk_outcome(() => {
    let diff = engine.generate_migration_diff(ctrl)
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        batch_size~,
        fault_injector=fault,
      ),
    )
  })
}

///|
async fn rrk_outcome(body : async () -> Unit) -> String {
  try {
    body()
    "ok"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
/// What makes each index of the tables, but for the ones that belong to them, which
/// SQLite does not tell.
async fn rrk_indexes(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let out : Array[String] = []
  for _, table in introspect_database_catalog(driver).tables {
    if !table.name.has_prefix("_") {
      for name, index in table.indexes {
        if !name.has_suffix("_key") && !name.has_suffix("_pkey") {
          out.push(index.definition)
        }
      }
    }
  }
  out..sort()
}

///|
/// Which links can be written after another, each on its own.
async fn rrk_accepts(
  ctrl : @runtime.Controller,
  merged~ : Bool = false,
) -> String raise Error {
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  let links = [
    ("Ra", "x", "y"),
    ("Ra", "y", "x"),
    ("Ra", "p", "y"),
    ("Ra", "x", "z"),
  ]
  if merged {
    links.append([("Rb", "x", "y"), ("Rb", "x", "z"), ("Rb", "y", "x")])
  }
  let made : Array[(String, String, String)] = []
  let out : Array[String] = []
  for link in links {
    let (name, source, target) = link
    let done = try {
      let _ = w.create_relation(name, source, target)
      made.push(link)
      "yes"
    } catch {
      err => {
        let text = @debug.to_string(err)
        if text.contains("UniqueViolation") {
          "no"
        } else {
          text
        }
      }
    }
    out.push("\{name} \{source}-\{target} \{done}")
  }
  for link in made {
    let _ = w.delete_relation(link.0, link.1, link.2)
  }
  out.join(", ")
}

///|
async fn rrk_empty(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  if driver.dialect() is Postgres {
    let _ = driver.execute("DROP SCHEMA public CASCADE", [])
    let _ = driver.execute("CREATE SCHEMA public", [])
  }
}

///|
/// Runs `body` on each of `count` empty databases of either kind.
async fn rrk_on_each(
  name : String,
  count : Int32,
  body : async (&@driver.DatabaseDriver, Int32) -> Unit raise Error,
) -> Unit raise Error {
  for i in 0..<count {
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    body(sqlite, i)
    sqlite.close()
  }
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) {
    for i in 0..<count {
      rrk_empty(pg)
      body(pg, i)
    }
  })
}

///|
/// The way through all twenty changes from one declaration to another.
let rrk_way : Array[Int32] = [
  0, 1, 0, 2, 0, 3, 0, 4, 1, 2, 1, 3, 1, 4, 2, 3, 2, 4, 3, 4, 0,
]

///|
async fn rrk_every_way(name : String, merged : Bool) -> Unit raise Error {
  let built : Map[(Bool, Int32), (Array[String], String)] = Map([])
  let is_sqlite = (driver : &@driver.DatabaseDriver) => {
    driver.dialect() is Sqlite
  }
  // Built from the schema, and made by a migration.
  rrk_on_each(name + "_new", 2 * rrk_declarations.length(), async fn(
    driver,
    i,
  ) {
    let relations = rrk_relations(rrk_declarations[i / 2], merged~)
    let ctrl = rrk_controller(driver, relations)
    if i % 2 == 0 {
      rrk_install(ctrl)
      built[(is_sqlite(driver), i / 2)] = (
        rrk_indexes(driver),
        rrk_accepts(ctrl, merged~),
      )
    } else {
      rrk_install(rrk_controller(driver, []))
      assert_eq(rrk_migrate(ctrl), "ok")
      assert_eq(
        Some((rrk_indexes(driver), rrk_accepts(ctrl, merged~))),
        built.get((is_sqlite(driver), i / 2)),
      )
    }
  })
  // Changed from each to each, with a link that all allow.
  rrk_on_each(name + "_way", 1, async fn(driver, _) {
    let first = rrk_controller(
      driver,
      rrk_relations(rrk_declarations[rrk_way[0]], merged~),
    )
    rrk_install(first)
    let w = first.test_writer(@test_support.TestCap::mint())
    let _ = w.create_relation("Ra", "m", "n")
    for step in 1..<rrk_way.length() {
      let at = rrk_way[step]
      let ctrl = rrk_controller(
        driver,
        rrk_relations(rrk_declarations[at], merged~),
      )
      let batch_size = if step % 2 == 0 { Some(1) } else { None }
      assert_eq((step, rrk_migrate(ctrl, batch_size?)), (step, "ok"))
      assert_eq(
        (step, Some((rrk_indexes(driver), rrk_accepts(ctrl, merged~)))),
        (step, built.get((is_sqlite(driver), at))),
      )
    }
  })
}

///|
async test "a relation is held to what it is declared to be after a migration" {
  rrk_every_way("rrk_links", false)
}

///|
async test "relations that are merged are each held to what they are declared to be after a migration" {
  rrk_every_way("rrk_merged", true)
}

///|
fn rrk_key(cardinality : @core.Cardinality) -> Array[@core.Relation] {
  [
    @core.Relation::new(
      name=Some("Ra"),
      source="Item",
      source_property="a",
      target="Item",
      target_property="a_of",
      cardinality~,
    ),
  ]
}

///|
async test "a relation in a foreign key is held to one link or allows many after a migration" {
  rrk_on_each("rrk_key", 1, async fn(driver, _) {
    let many = rrk_controller(driver, rrk_key(ManyToOne))
    rrk_install(many)
    let as_many = (rrk_indexes(driver), rrk_accepts(many))
    let one = rrk_controller(driver, rrk_key(OneToOne))
    assert_eq(rrk_migrate(one), "ok")
    let as_one = (rrk_indexes(driver), rrk_accepts(one))
    assert_eq(
      (as_many.1, as_one.1),
      (
        "Ra x-y yes, Ra y-x yes, Ra p-y yes, Ra x-z yes", "Ra x-y yes, Ra y-x yes, Ra p-y no, Ra x-z yes",
      ),
    )
    assert_eq(rrk_migrate(many), "ok")
    assert_eq((rrk_indexes(driver), rrk_accepts(many)), as_many)
    rrk_empty(driver)
  })
  rrk_on_each("rrk_key_one", 1, async fn(driver, _) {
    let one = rrk_controller(driver, rrk_key(OneToOne))
    rrk_install(rrk_controller(driver, []))
    assert_eq(rrk_migrate(one), "ok")
    let migrated = rrk_indexes(driver)
    if driver.dialect() is Postgres {
      rrk_empty(driver)
      rrk_install(rrk_controller(driver, rrk_key(OneToOne)))
      assert_eq(migrated, rrk_indexes(driver))
    }
  })
}

///|
/// What an error says of the links that are too many, without the advice, and with
/// the ends of each link for its id.
async fn rrk_refused(
  driver : &@driver.DatabaseDriver,
  text : String,
) -> String raise Error {
  guard text.contains("the schema does not allow: ") else { return text }
  let rest = text.split("the schema does not allow: ").collect()[1].to_owned()
  let mut out = rest.split(". Nothing of them has been changed").collect()[0].to_owned()
  if introspect_database_catalog(driver).tables.contains("rel_Ra") {
    let rows = driver.query(
      "SELECT \"id\", \"source_id\", \"target_id\" FROM \"rel_Ra\"",
      [],
    )
    for row in rows {
      if row.get_at(0) is Some(Text(id)) &&
        row.get_at(1) is Some(Text(source)) &&
        row.get_at(2) is Some(Text(target)) {
        for end in [",", ".", ""] {
          out = if end == "" && out.has_suffix(" " + id) {
            out[:out.length() - id.length()].to_owned() + "\{source}-\{target}"
          } else if end != "" {
            out.replace_all(
              old=" \{id}\{end}",
              new=" \{source}-\{target}\{end}",
            )
          } else {
            out
          }
        }
      }
    }
  }
  out
}

///|
async test "links that break the new rule are named before anything is changed" {
  // Declarations, links, and what is said of them; the rules hold of the type each
  // is of.
  let cases : Array[
    (
      Array[@core.Relation],
      Array[@core.Relation],
      Array[(String, String)],
      String,
    ),
  ] = [
    (
      rrk_relations((ManyToMany, false)),
      rrk_relations((ManyToOne, false)),
      [("x", "y"), ("x", "z"), ("p", "y")],
      "'Ra' (each 'source_id' is in one link at most), broken by groups of links: 1: (x): x-y, x-z",
    ),
    (
      rrk_relations((ManyToMany, false)),
      rrk_relations((OneToOne, false)),
      [("x", "y"), ("x", "z"), ("p", "y")],
      "'Ra' (each 'source_id' is in one link at most), broken by groups of links: 1: (x): x-y, x-z. 'Ra' (each 'target_id' is in one link at most), broken by groups of links: 1: (y): x-y, p-y",
    ),
    (
      rrk_relations((ManyToMany, false)),
      rrk_relations((ManyToMany, true)),
      [("x", "y"), ("y", "x"), ("p", "y")],
      "'Ra' (a pair has one link at most, in whichever order), broken by groups of links: 1: (x, y): x-y, y-x",
    ),
    (
      rrk_key(ManyToOne),
      rrk_key(OneToOne),
      [("x", "y"), ("p", "y")],
      "'Ra' (each 'fk_a_id' is in one link at most), broken by groups of links: 1: (y): p, x",
    ),
  ]
  rrk_on_each("rrk_dup", cases.length(), async fn(driver, i) {
    let (before, after, links, expected) = cases[i]
    let first = rrk_controller(driver, before)
    rrk_install(first)
    let w = first.test_writer(@test_support.TestCap::mint())
    for link in links {
      let _ = w.create_relation("Ra", link.0, link.1)
    }
    let indexes = rrk_indexes(driver)
    let next = rrk_controller(driver, after)
    assert_eq((i, rrk_refused(driver, rrk_migrate(next))), (i, expected))
    assert_eq(rrk_indexes(driver), indexes)
    assert_true(load_unfinished_migration_run(driver) is None)
    // The version before goes on, and takes the others away.
    let again = rrk_controller(driver, before)
    let _ = MigrationEngine::new().setup(again)
    let w = again.test_writer(@test_support.TestCap::mint())
    for link in links[1:] {
      let _ = w.delete_relation("Ra", link.0, link.1)
    }
    assert_eq((i, rrk_migrate(next)), (i, "ok"))
  })
}

///|
/// The database as a migration of an earlier version of the framework has left it:
/// the indexes of the ends with other names, without the type, and none for pairs.
async fn rrk_as_left_before(
  driver : &@driver.DatabaseDriver,
  declared : (@core.Cardinality, Bool),
) -> Unit raise Error {
  for _, table in introspect_database_catalog(driver).tables {
    if table.name.has_prefix("rel_") {
      for name, _ in table.indexes {
        if !name.has_suffix("_key") && !name.has_suffix("_pkey") {
          let _ = driver.execute("DROP INDEX \"\{name}\"", [])
        }
      }
      let unique = (one : Bool) => if one { "UNIQUE " } else { "" }
      let (one_source, one_target) = match declared.0 {
        OneToOne => (true, true)
        ManyToOne => (true, false)
        OneToMany => (false, true)
        ManyToMany => (false, false)
      }
      for
        end in [
          ("src", "source_id", one_source),
          ("tgt", "target_id", one_target),
        ] {
        let _ = driver.execute(
          "CREATE \{unique(end.2)}INDEX \"\{table.name}_\{end.0}_idx\" ON \"\{table.name}\" (\"\{end.1}\")",
          [],
        )
      }
    }
  }
}

///|
/// Whether `setup` attaches, or what it finds.
async fn rrk_attach(ctrl : @runtime.Controller) -> String {
  try {
    let _ = MigrationEngine::new().setup(ctrl)
    "attached"
  } catch {
    MigrationError::SchemaSuperset(violations~, ..) =>
      violations.map(v => v.reason).join("; ")
    err => @debug.to_string(err)
  }
}

///|
async test "a database that a migration has left without a rule is told so, and a migration to the same schema makes it" {
  let count = 2 * rrk_declarations.length()
  rrk_on_each("rrk_left", count, async fn(driver, i) {
    let merged = i % 2 == 1
    let declared = rrk_declarations[i / 2]
    let schema = rrk_relations(declared, merged~)
    let ctrl = rrk_controller(driver, schema)
    rrk_install(ctrl)
    let accepts = rrk_accepts(ctrl, merged~)
    rrk_as_left_before(driver, declared)
    // Without the type and without pairs, the indexes were all there.
    let whole = (!merged && !declared.1) ||
      (merged && declared is (ManyToMany, false))
    let ctrl = rrk_controller(driver, schema)
    let told = rrk_attach(ctrl)
    if whole {
      assert_eq((i, told), (i, "attached"))
    } else {
      assert_true(told.contains("has the rule that"))
    }
    assert_eq((i, rrk_migrate(ctrl)), (i, "ok"))
    let ctrl = rrk_controller(driver, schema)
    assert_eq((i, rrk_attach(ctrl)), (i, "attached"))
    assert_eq((i, rrk_accepts(ctrl, merged~)), (i, accepts))
  })
}

///|
async test "an index of the operator is kept, unless it refuses what the schema allows" {
  // The index, on the table of `Ra`, and what the migration from one source to
  // many says of it.
  let cases : Array[(String, String?)] = [
    ("CREATE INDEX \"by_hand\" ON \"rel_Ra\" (\"target_id\", \"note\")", None),
    (
      "CREATE UNIQUE INDEX \"by_hand\" ON \"rel_Ra\" (\"source_id\", \"note\")",
      None,
    ),
    (
      "CREATE UNIQUE INDEX \"by_hand\" ON \"rel_Ra\" (\"source_id\", \"target_id\")",
      None,
    ),
    (
      "CREATE UNIQUE INDEX \"by_hand\" ON \"rel_Ra\" (\"target_id\") WHERE \"note\" = 'one'",
      None,
    ),
    (
      "CREATE UNIQUE INDEX \"by_hand\" ON \"rel_Ra\" (\"target_id\")",
      Some("unique indexes that refuse links which the schema allows"),
    ),
    // The name of an index that the relation needs then.
    (
      "CREATE INDEX \"idx_rel_Ra_source\" ON \"rel_Ra\" (\"note\")",
      Some("names that the framework needs are taken"),
    ),
    (
      "CREATE INDEX \"idx_rel_Ra_source\" ON \"Item\" (\"name\")",
      Some("names that the framework needs are taken"),
    ),
  ]
  rrk_on_each("rrk_hand", cases.length(), async fn(driver, i) {
    let (index, refused) = cases[i]
    let first = rrk_controller(driver, rrk_relations((ManyToOne, false)))
    rrk_install(first)
    let _ = driver.execute(index, [])
    let before = rrk_indexes(driver)
    let next = rrk_controller(driver, rrk_relations((ManyToMany, false)))
    let outcome = rrk_migrate(next)
    if refused is Some(reason) {
      assert_true(outcome.contains(reason))
      assert_eq(rrk_indexes(driver), before)
      assert_true(load_unfinished_migration_run(driver) is None)
    } else {
      assert_eq((i, outcome), (i, "ok"))
      let there = rrk_indexes(driver)
      assert_eq(there.length(), before.length())
      assert_true(there.iter().any(d => d.contains("by_hand")))
    }
  })
}

///|
async test "a new relation is not made without its rule when the name of the index is taken" {
  let cases : Array[(Array[@core.Relation], String)] = [
    (rrk_key(OneToOne), "uq_Item_fk_a_id"),
    (rrk_relations((OneToOne, false)), "uq_rel_Ra_source"),
    (rrk_relations((ManyToMany, true)), "uq_sym_rel_Ra"),
  ]
  rrk_on_each("rrk_taken", 2 * cases.length(), async fn(driver, i) {
    let (relations, name) = cases[i / 2]
    rrk_install(rrk_controller(driver, []))
    let index = "CREATE INDEX \"\{name}\" ON \"Item\" (\"name\")"
    let ctrl = rrk_controller(driver, relations)
    if i % 2 == 0 {
      let _ = driver.execute(index, [])
      let outcome = rrk_migrate(ctrl)
      assert_true(
        outcome.contains("names that the framework needs are taken") &&
        outcome.contains("'\{name}'"),
      )
      assert_true(load_unfinished_migration_run(driver) is None)
      let _ = driver.execute("DROP INDEX \"\{name}\"", [])
    }
    assert_eq((i, rrk_migrate(ctrl)), (i, "ok"))
  })
}

///|
async test "a migration of a relation that is stopped is finished with its rules" {
  let points : Array[MigrationFaultPoint] = [
    AfterSchemaApplied,
    BeforeComputationApplied,
    BeforeConstraintsApplied,
    AfterConstraintsApplied,
    BeforeManifestWritten,
  ]
  let ways = [
    (rrk_declarations[1], rrk_declarations[4]),
    (rrk_declarations[4], rrk_declarations[0]),
  ]
  rrk_on_each("rrk_stop", points.length() * ways.length(), async fn(driver, i) {
    let (before, after) = ways[i % 2]
    let first = rrk_controller(driver, rrk_relations(before))
    rrk_install(first)
    let w = first.test_writer(@test_support.TestCap::mint())
    let _ = w.create_relation("Ra", "m", "n")
    let next = rrk_controller(driver, rrk_relations(after))
    let engine = MigrationEngine::new()
    let diff = engine.generate_migration_diff(next)
    let approved = approve_migration_diff(diff, exec_test_build_decisions(diff))
    let run = async fn(fault : MigrationFaultInjector?) {
      rrk_outcome(() => {
        let _ = engine.migrate(
          rrk_controller(driver, rrk_relations(after)),
          options=MigrationOptions::new(
            approved_diff=Some(approved),
            batch_size=Some(1),
            fault_injector=fault,
          ),
        )
      })
    }
    let stopped = run(Some(MigrationFaultInjector::at_point(points[i / 2])))
    assert_true(stopped.has_prefix("FaultInjected"))
    assert_eq((i, run(None)), (i, "ok"))
    let migrated = rrk_indexes(driver)
    let there = rrk_attach(rrk_controller(driver, rrk_relations(after)))
    assert_eq((i, there), (i, "attached"))
    assert_true(
      migrated.iter().any(d => d.contains("uq_sym_rel_Ra")) == after.1,
    )
  })
}

///|
async test "of many groups of links the first are named" {
  rrk_on_each("rrk_many", 1, async fn(driver, _) {
    let first = rrk_controller(driver, rrk_relations((ManyToMany, false)))
    rrk_install(first)
    let w = first.test_writer(@test_support.TestCap::mint())
    for i in 100..<125 {
      let _ = w.create_fact("Item", Map([("id", Text("s\{i}"))]))
      let _ = w.create_relation("Ra", "s\{i}", "x")
      let _ = w.create_relation("Ra", "s\{i}", "y")
    }
    let next = rrk_controller(driver, rrk_relations((ManyToOne, false)))
    let outcome = rrk_migrate(next)
    assert_true(outcome.contains("group_count: 25"))
    assert_true(
      outcome.contains("s100") &&
      outcome.contains("s119") &&
      !outcome.contains("s120"),
    )
  })
}

///|
/// Links of `Item` that a Transform makes, for the sources `s1` and `s2` as
/// `gives` says.
fn rrk_computed(
  driver : &@driver.DatabaseDriver,
  cardinality : @core.Cardinality,
  version : String,
  gives : Map[String, (String, String)],
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rrk",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::string("name", nullable=true),
        ]),
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
      ],
      relations=rrk_relations((cardinality, false)),
      computation_bindings=[
        crp_bind("t", Relation("Ra"), crp_rows_of_src(), version~),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("rows", fn(_ctx, source) {
    guard gives.get(source.id().unwrap_or("")) is Some(link) else { return [] }
    [RelationLink(source_id=link.0, target_id=link.1, properties=Map([]))]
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
async test "links that a migration computes anew are looked at when they are computed" {
  // The version of the computation, what it gives then, and how that ends.
  let before = Map([("s1", ("x", "y")), ("s2", ("x", "z"))])
  let mended = Map([("s1", ("x", "y")), ("s2", ("p", "z"))])
  let cases = [
    ("2", mended, "ok"),
    ("2", before, "refused"),
    ("1", before, "refused"),
  ]
  rrk_on_each("rrk_computed", cases.length(), async fn(driver, i) {
    let (version, after, ends) = cases[i]
    let first = rrk_computed(driver, ManyToMany, "1", before)
    rrk_install(first)
    let w = first.test_writer(@test_support.TestCap::mint())
    for id in ["s1", "s2"] {
      let _ = w.create_fact("Src", Map([("id", Text(id))]))
    }
    let links = "SELECT * FROM \"rel_Ra\" WHERE \"source_id\" = 'x'"
    assert_eq(driver.query(links, []).length(), 2)
    let indexes = rrk_indexes(driver)
    let next = rrk_computed(driver, ManyToOne, version, after)
    let outcome = rrk_migrate(next)
    if ends == "ok" {
      assert_eq(outcome, "ok")
      assert_eq(driver.query(links, []).length(), 1)
      assert_eq(rrk_attach(next), "attached")
    } else {
      assert_true(outcome.has_prefix("DuplicateRelationLinks"))
      assert_eq(driver.query(links, []).length(), 2)
      assert_eq(rrk_indexes(driver), indexes)
      // It has been tried, and has not begun.
      assert_true(load_unfinished_migration_run(driver) is None)
      // The version before can go on.
      assert_eq(
        rrk_attach(rrk_computed(driver, ManyToMany, "1", before)),
        "attached",
      )
    }
  })
}

///|
async test "an installation says that the name of an index is taken" {
  rrk_on_each("rrk_install", 1, async fn(driver, _) {
    let _ = driver.execute("CREATE TABLE \"other\" (\"n\" TEXT)", [])
    let _ = driver.execute(
      "CREATE INDEX \"uq_rel_Ra_source\" ON \"other\" (\"n\")",
      [],
    )
    let ctrl = rrk_controller(driver, rrk_relations((OneToOne, false)))
    let outcome = rrk_outcome(() => rrk_install(ctrl))
    assert_true(outcome.contains("no index on 'rel_Ra' keeps it"))
    let _ = driver.execute("DROP INDEX \"uq_rel_Ra_source\"", [])
    let ctrl = rrk_controller(driver, rrk_relations((OneToOne, false)))
    assert_eq(rrk_outcome(() => rrk_install(ctrl)), "ok")
  })
}
