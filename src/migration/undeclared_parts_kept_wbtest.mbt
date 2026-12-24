// A migration changes what the schema declares and nothing else. On SQLite a
// changed column or CHECK means that the table is made anew; the columns,
// constraints, triggers and options somebody else put on it stay all the same,
// or the migration is refused before it begins.

///|
/// `Item` and the links `Tag`, both with the numbers `n` and `m`.
fn upk_controller(
  driver : &@driver.DatabaseDriver,
  number : (String) -> @core.Property,
  checks~ : Array[@core.CheckConstraint] = [],
) -> @runtime.Controller raise Error {
  let properties = [
    number("n"),
    @core.Property::int("m", nullable=true),
    @core.Property::string("name", nullable=true),
  ]
  @runtime.Controller::new(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "upk",
        entities=[
          @core.Entity::new("Item", properties~, check_constraints=checks),
          @core.Entity::new("Label", properties=[]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Tag"),
            source="Item",
            source_property="labels",
            target="Label",
            target_property="items",
            cardinality=ManyToMany,
            properties~,
          ),
        ],
      ),
    ]),
    driver,
  )
}

///|
fn upk_int(name : String) -> @core.Property {
  @core.Property::int(name, nullable=true)
}

///|
/// Installs the first version with a row in each table.
async fn upk_install(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let ctrl = upk_controller(driver, upk_int)
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  for
    sql in [
      "INSERT INTO \"Item\" (\"id\", \"n\", \"m\") VALUES ('i1', 7, 1)", "INSERT INTO \"Label\" (\"id\") VALUES ('l1')",
      "INSERT INTO \"rel_Tag\" (\"id\", \"source_id\", \"target_id\", \"n\", \"m\") VALUES ('t1', 'i1', 'l1', 7, 1)",
    ] {
    let _ = driver.execute(sql, [])
  }
}

///|
async fn upk_migrate(
  ctrl : @runtime.Controller,
  batch_size? : Int32,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let diff = engine.generate_migration_diff(ctrl)
  let _ = engine.migrate(
    ctrl,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff, exec_test_build_decisions(diff)),
      ),
      batch_size~,
    ),
  )
}

///|
/// The first column of the first row, as text; what went wrong if it did.
async fn upk_first(driver : &@driver.DatabaseDriver, sql : String) -> String {
  try {
    let rows = driver.query(sql, [])
    if rows.is_empty() {
      "no row"
    } else {
      match rows[0].get_at(0) {
        Some(Text(text)) => text
        Some(Int(number)) => number.to_string()
        Some(Float(number)) => number.to_string()
        Some(Null) => "null"
        other => @debug.to_string(other)
      }
    }
  } catch {
    err => "failed: " + @debug.to_string(err)
  }
}

///|
async test "a migration keeps the columns nobody declares, and what is in them" {
  let changes : Array[
    (String, (String) -> @core.Property, Array[@core.CheckConstraint]),
  ] = [
    ("float", name => @core.Property::float(name, nullable=true), []),
    (
      "decimal",
      name => {
        @core.Property::decimal(name, precision=12, scale=2, nullable=true)
      },
      [],
    ),
    (
      "check",
      upk_int,
      [
        @core.CheckConstraint::new(
          "m_positive",
          Compare(op=Gt, lhs=Column("m"), rhs=IntLit(0L)),
        ),
      ],
    ),
  ]
  let wrong : Array[String] = []
  for change in changes {
    let (what, number, checks) = change
    for batch_size in rwa_batch_sizes {
      iskm_on_both("upk_kept", async fn(driver) {
        upk_install(driver)
        for table in ["Item", "rel_Tag"] {
          for
            sql in [
              "ALTER TABLE \"\{table}\" ADD COLUMN \"By Hand\" TEXT DEFAULT 'as given'",
              "ALTER TABLE \"\{table}\" ADD COLUMN amount INTEGER NOT NULL DEFAULT 5",
              "UPDATE \"\{table}\" SET \"By Hand\" = 'mine', amount = 6",
              "CREATE INDEX \"mine_\{table}\" ON \"\{table}\" (amount)",
            ] {
            let _ = driver.execute(sql, [])
          }
        }
        upk_migrate(upk_controller(driver, number, checks~), batch_size?)
        // Rows written from now on get the defaults.
        for
          sql in [
            "INSERT INTO \"Item\" (\"id\", \"m\") VALUES ('i2', 1)", "INSERT INTO \"rel_Tag\" (\"id\", \"source_id\", \"target_id\", \"m\") VALUES ('t2', 'i2', 'l1', 1)",
          ] {
          let _ = driver.execute(sql, [])
        }
        for table in ["Item", "rel_Tag"] {
          for
            asked in [("\"By Hand\"", "mine", "as given"), ("amount", "6", "5")] {
            let (column, before, after) = asked
            let found = (
              upk_first(
                driver,
                "SELECT \{column} FROM \"\{table}\" ORDER BY \"id\"",
              ),
              upk_first(
                driver,
                "SELECT \{column} FROM \"\{table}\" ORDER BY \"id\" DESC",
              ),
            )
            if found != (before, after) {
              wrong.push(
                "\{what}, batches \{batch_size is Some(_)}, \{@debug.to_string(driver.dialect())}, \{table}.\{column}: \{@debug.to_string(found)}",
              )
            }
          }
        }
      })
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a table SQLite makes anew keeps its undeclared constraints, triggers, generated columns and views" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = sqlite
  upk_install(driver)
  // The table as somebody made it over: with comments, other quotes, and more
  // than the framework writes.
  for
    sql in [
      "PRAGMA foreign_keys = OFF",
      (
        #|CREATE TABLE "new_item" (
        #|  "id" TEXT PRIMARY KEY, -- the key, (first
        #|  "n" INTEGER, "m" INTEGER, "name" TEXT,
        #|  [state] TEXT DEFAULT 'a,b)' COLLATE NOCASE CHECK ([state] <> 'bad'), /* , */
        #|  `twice` INTEGER GENERATED ALWAYS AS ("m" * 2) STORED,
        #|  CONSTRAINT "m_limit" CHECK ("m" < 100),
        #|  UNIQUE ([state], "m")
        #|) STRICT
      ),
      "INSERT INTO \"new_item\" (\"id\", \"n\", \"m\") SELECT \"id\", \"n\", \"m\" FROM \"Item\"",
      "DROP TABLE \"Item\"",
      "ALTER TABLE \"new_item\" RENAME TO \"Item\"",
      "PRAGMA foreign_keys = ON",
      "CREATE TABLE \"mine\" (\"seen\" TEXT)",
      "CREATE VIEW \"items\" AS SELECT \"m\" AS shown FROM \"Item\"",
      "CREATE VIEW \"items2\" AS SELECT shown FROM \"items\"",
      "CREATE TRIGGER \"on_item\" AFTER INSERT ON \"Item\" BEGIN INSERT INTO \"mine\" VALUES (NEW.\"id\"); END",
      "CREATE TRIGGER \"on_label\" AFTER INSERT ON \"Label\" BEGIN UPDATE \"Item\" SET \"name\" = NEW.\"id\"; END",
    ] {
    let _ = driver.execute(sql, [])
  }
  let renames = upk_first(driver, "PRAGMA legacy_alter_table")
  upk_migrate(
    upk_controller(driver, name => {
      @core.Property::decimal(name, precision=12, scale=2, nullable=true)
    }),
  )
  let refused = async fn(sql : String) -> Bool {
    try {
      let _ = driver.execute(sql, [])
      false
    } catch {
      _ => true
    }
  }
  let add = async fn(id : String, m : Int32, state : String) -> Bool {
    !refused(
      "INSERT INTO \"Item\" (\"id\", \"m\", \"state\") VALUES ('\{id}', \{m}, '\{state}')",
    )
  }
  assert_eq(add("i2", 3, "good"), true)
  assert_eq(add("i3", 3, "GOOD"), false)
  assert_eq(add("i4", 4, "bad"), false)
  assert_eq(add("i5", 100, "good"), false)
  assert_eq(refused("INSERT INTO \"Label\" (\"id\") VALUES ('l2')"), false)
  let found = []
  for
    sql in [
      "SELECT \"n\" FROM \"Item\" WHERE \"id\" = 'i1'", "SELECT \"state\" FROM \"Item\" WHERE \"id\" = 'i1'",
      "SELECT \"twice\" FROM \"Item\" WHERE \"id\" = 'i2'", "SELECT \"seen\" FROM \"mine\"",
      "SELECT \"name\" FROM \"Item\" WHERE \"id\" = 'i1'", "SELECT max(shown) FROM \"items2\"",
      "SELECT strict FROM pragma_table_list('Item')", "PRAGMA legacy_alter_table",
    ] {
    found.push(upk_first(driver, sql))
  }
  assert_eq(found, ["700", "a,b)", "6", "i2", "l2", "3", "1", renames])
  driver.close()
}

///|
async test "a migration SQLite cannot do without losing something undeclared is refused before it begins" {
  let cases = [
    (
      "column",
      ["ALTER TABLE \"Item\" ADD COLUMN \"half\" REAL AS (\"n\" / 2.0) VIRTUAL"],
      "half",
    ),
    (
      "index",
      ["CREATE INDEX \"big\" ON \"Item\" (\"m\") WHERE \"n\" > 10"],
      "big",
    ),
    (
      "trigger",
      [
        "CREATE TRIGGER \"t\" AFTER INSERT ON \"Label\" BEGIN UPDATE \"Item\" SET \"n\" = 1; END",
      ],
      "'t'",
    ),
    ("view", ["CREATE VIEW \"v\" AS SELECT N FROM \"Item\""], "'v'"),
    (
      "several at once",
      [
        "ALTER TABLE \"Item\" ADD COLUMN \"half\" REAL AS (\"n\" / 2.0) VIRTUAL",
        "CREATE INDEX \"big\" ON \"Item\" (\"m\") WHERE \"n\" > 10", "CREATE VIEW \"v\" AS SELECT N FROM \"Item\"",
      ],
      "the column 'half'; the condition of the index 'big'; the view 'v'",
    ),
    (
      "declared column",
      [
        "ALTER TABLE \"Item\" DROP COLUMN \"name\"", "ALTER TABLE \"Item\" ADD COLUMN \"name\" TEXT DEFAULT 'none'",
      ],
      "\"name\" TEXT DEFAULT 'none'",
    ),
  ]
  for case in cases {
    let (what, by_hand, named) = case
    let sqlite = @driver.SqliteDriver::open_memory()
    let driver : &@driver.DatabaseDriver = sqlite
    upk_install(driver)
    for sql in by_hand {
      let _ = driver.execute(sql, [])
    }
    let schema = "SELECT group_concat(sql, ';') FROM (SELECT sql FROM sqlite_master ORDER BY name)"
    let before = upk_first(driver, schema)
    let outcome = try {
      upk_migrate(
        upk_controller(driver, name => {
          @core.Property::decimal(name, precision=12, scale=2, nullable=true)
        }),
      )
      "migrated"
    } catch {
      MigrationError::DialectCapability(operation~, reason~, ..) =>
        "\{operation}, names it: \{reason.contains(named)}"
      err => @debug.to_string(err)
    }
    assert_eq((what, outcome), (what, "rebuild-table, names it: true"))
    assert_eq(upk_first(driver, schema), before)
    assert_eq(upk_first(driver, "SELECT \"n\" FROM \"Item\""), "7")
    driver.close()
  }
}
