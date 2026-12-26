// The tables of an application on PostgreSQL are where its sessions make them, which need not be
// the schema `public`: whoever looks for them has to look there.

///|
fn ans_controller(
  driver : &@driver.DatabaseDriver,
  version : Int32,
) -> @runtime.Controller raise Error {
  let doc = [
    @core.Property::string("name", nullable=true),
    @core.Property::int("size", nullable=true),
  ]
  if version > 1 {
    doc.push(@core.Property::string("more", nullable=true))
  }
  @computations.new_controller(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "ans",
        entities=[
          @core.Entity::new(
            "Doc",
            properties=doc,
            indexes=[@core.IndexSpec::new("by_name", ["name"])],
            constraints=[@core.UniqueConstraint::new("one_name", ["name"])],
            check_constraints=[
              @core.CheckConstraint::new(
                "some_size",
                Compare(
                  op=Gte,
                  lhs=@core.ScalarExpr::col("size"),
                  rhs=@core.ScalarExpr::int(0),
                ),
              ),
            ],
          ),
          @core.Entity::new("Person"),
        ],
        relations=[
          rea_rel(
            Some(if version > 1 { "Has" } else { "Owns" }),
            ("Doc", "owner"),
            ("Person", "docs"),
            ManyToMany,
          ),
        ],
        dictionaries=[
          @core.RealDictionary::new("rate", @core.ScalarType::Float),
        ],
      ),
    ]),
    driver,
  )
}

///|
async test "tables in a schema that is not public are found there (PostgreSQL)" {
  @driver.with_isolated_pg_db("another_schema", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    guard driver.query("SELECT current_database() AS n", [])[0].get("n")
      is Some(Text(name)) else {
      fail("no name")
    }
    // What `public` has is another's, by the same names and with other columns.
    for
      sql in [
        "CREATE TABLE \"Doc\" (\"id\" TEXT PRIMARY KEY)",
        "CREATE TABLE \"_MigrationManifest_\" (\"x\" TEXT)",
        "CREATE SCHEMA app",
        "ALTER DATABASE \"\{name}\" SET search_path = app, public",
        "SET search_path = app, public",
      ] {
      let _ = driver.execute(sql, [])
    }
    let engine = MigrationEngine::new()
    let first = ans_controller(driver, 1)
    let _ = engine.setup(first, options=SetupMigrationOptions::install())
    let writer = first.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Doc",
      Map([("id", Text("d")), ("name", Text("n")), ("size", Int(1L))]),
    )
    let _ = writer.create_fact("Person", Map([("id", Text("p"))]))
    let _ = writer.create_relation("Owns", "d", "p")
    assert_eq(engine.setup(ans_controller(driver, 1)).mode, Some(Exact))
    ans_controller(driver, 1).setup()
    let next = ans_controller(driver, 2)
    let refused = try {
      next.setup()
      "ok"
    } catch {
      @runtime.RuntimeError::ManifestMismatch(..) => "another model"
      err => raise err
    }
    assert_eq(refused, "another model")
    let plan = ucl_migrate(next, (_, to, _) => Some(RenameTo(to=to.join(" "))))
    assert_eq(plan.unclaimed_links.length(), 1)
    assert_eq(engine.setup(ans_controller(driver, 2)).mode, Some(Exact))
    assert_eq(next.find_relations("Has").map(l => l.get("target_id")), [
      Some(Text("p")),
    ])
    // Without a manifest.
    let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
    let _ = engine.create_migration_baseline(ans_controller(driver, 2))
    assert_eq(engine.setup(ans_controller(driver, 2)).mode, Some(Exact))
    let there = driver.query(
      "SELECT count(*) AS \"n\" FROM information_schema.tables WHERE table_schema = 'public'",
      [],
    )
    assert_eq(there[0].get("n"), Some(Int(2L)))
  })
}
