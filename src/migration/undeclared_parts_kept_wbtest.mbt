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
  @computations.new_controller(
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
/// What the database is made of beside the framework's tables and the links, and the numbers of
/// the rows of `Item`.
async fn upk_whole(driver : &@driver.DatabaseDriver) -> (String, String) {
  (
    upk_first(
      driver, "SELECT group_concat(sql, ';\n') FROM (SELECT sql FROM sqlite_master WHERE tbl_name NOT LIKE '\\_%' ESCAPE '\\' AND tbl_name <> 'rel_Tag' ORDER BY type, name)",
    ),
    upk_first(
      driver, "SELECT group_concat(line) FROM (SELECT rowid || '=' || \"id\" AS line FROM \"Item\" ORDER BY rowid)",
    ),
  )
}

///|
/// The changes that make SQLite make `Item` anew, with what each does to the
/// definition of the table: put in place of the first text the second one.
fn upk_changes() -> Array[
  (
    String,
    (&@driver.DatabaseDriver) -> @runtime.Controller raise Error,
    (String, String),
  ),
] {
  let positive = @core.CheckConstraint::new(
    "m_positive",
    Compare(op=Gt, lhs=Column("m"), rhs=IntLit(0L)),
  )
  [
    (
      "float",
      driver => {
        upk_controller(driver, name => {
          @core.Property::float(name, nullable=name != "n")
        })
      },
      ("\"n\" INTEGER", "\"n\" REAL NOT NULL"),
    ),
    (
      "decimal",
      driver => {
        upk_controller(driver, name => {
          if name == "n" {
            @core.Property::decimal(name, precision=12, scale=2, nullable=true)
          } else {
            upk_int(name)
          }
        })
      },
      ("", ""),
    ),
    (
      "check",
      driver => upk_controller(driver, upk_int, checks=[positive]),
      ("", ""),
    ),
  ]
}

///|
/// `Item` made over by hand as `definition` (what follows the name of the table),
/// with rows of which one was deleted, and then `more`.
async fn upk_made_over(
  definition : String,
  more : Array[String],
) -> &@driver.DatabaseDriver raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  upk_install(driver)
  for
    sql in [
      "PRAGMA foreign_keys = OFF",
      "DROP TABLE \"Item\"",
      "CREATE TABLE \"Item\" " + definition,
      "PRAGMA foreign_keys = ON",
      "INSERT INTO \"Item\" (\"id\", \"n\", \"m\") VALUES ('i1', 7, 1), ('i2', 8, 2), ('i3', 9, 3), ('i4', 10, 4)",
      "DELETE FROM \"Item\" WHERE \"id\" = 'i2'",
      ..more,
    ] {
    let _ = driver.execute(sql, [])
  }
  driver
}

///|
let upk_plain : String = "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT)"

///|
async test "a table SQLite makes anew has the definition it had, word for word, and its rows their numbers" {
  let cases : Array[(String, String, Array[String])] = [
    (
      "a deleted row",
      upk_plain,
      [
        "CREATE VIRTUAL TABLE \"words\" USING fts5(\"name\", content='Item')", "INSERT INTO \"words\" (\"words\") VALUES ('rebuild')",
      ],
    ),
    (
      "a key of the table",
      "(\"id\" TEXT, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, PRIMARY KEY (\"id\"))",
      [],
    ),
    (
      "a key by hand",
      "(num INTEGER PRIMARY KEY, \"id\" TEXT NOT NULL UNIQUE, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, UNIQUE (\"id\", \"m\") ON CONFLICT REPLACE)",
      [],
    ),
    (
      "declared columns with more than the schema says",
      "(\"id\" TEXT NOT NULL PRIMARY KEY, \"n\" INTEGER, \"m\" INTEGER NOT NULL DEFAULT 5, \"name\" VARCHAR(20) COLLATE NOCASE REFERENCES \"Label\" (\"id\"))",
      [],
    ),
    (
      "columns between the declared ones, comments and other quotes",
      "(\"id\" TEXT PRIMARY KEY, -- the key, (first\n  [ex,tra] TEXT DEFAULT 'a,b)' CHECK ([ex,tra] <> 'bad'), \"n\" INTEGER /* , */, \"m\" INTEGER, `twice` INTEGER AS (\"m\" * 2) VIRTUAL, \"name\" TEXT, parent TEXT REFERENCES \"Item\" (\"id\"))",
      [],
    ),
    (
      "a trigger that spells the name otherwise",
      upk_plain,
      [
        "CREATE TABLE \"mine\" (\"seen\" TEXT)", "CREATE TRIGGER \"t\" AFTER INSERT ON item BEGIN INSERT INTO \"mine\" VALUES (NEW.\"id\"); END",
        "CREATE VIEW \"v\" AS SELECT count(*) AS c, \"m\" * 2 AS d FROM ITEM", "CREATE INDEX \"i\" ON item (lower(\"name\")) WHERE \"m\" > 1",
      ],
    ),
    ("strict", upk_plain + " STRICT", []),
  ]
  for change in upk_changes() {
    let (kind, next, (was, is_now)) = change
    for case in cases {
      let (what, definition, more) = case
      let driver = upk_made_over(definition, more)
      let (before, rows) = upk_whole(driver)
      upk_migrate(next(driver))
      let (after, rows_after) = upk_whole(driver)
      let expected = if was == "" {
        before
      } else {
        before.replace(old=was, new=is_now)
      }
      let after = if kind == "check" {
        let check = ", CONSTRAINT \"axiom_chk_Item_m_positive\" CHECK ((\"m\" > 0))"
        assert_eq((kind, what, after.contains(check)), (kind, what, true))
        after.replace(old=check, new="")
      } else {
        after
      }
      assert_eq((kind, what, after), (kind, what, expected))
      assert_eq((kind, what, rows_after), (kind, what, rows))
      driver.close()
    }
  }
}

///|
/// What a migration to `next` says of `driver`, whose contents it has to leave.
async fn upk_refusal(
  driver : &@driver.DatabaseDriver,
  next : (&@driver.DatabaseDriver) -> @runtime.Controller raise Error,
) -> String raise Error {
  let schema = "SELECT group_concat(sql, ';') FROM (SELECT sql FROM sqlite_master ORDER BY name)"
  let before = upk_first(driver, schema)
  let outcome = try {
    upk_migrate(next(driver))
    "migrated"
  } catch {
    MigrationError::DialectCapability(operation="rebuild-table", reason~, ..) =>
      reason
    err => "failed: " + @debug.to_string(err)
  }
  assert_eq(upk_first(driver, schema), before)
  assert_eq(upk_first(driver, "SELECT \"n\" FROM \"Item\""), "7")
  driver.close()
  outcome
}

///|
async test "what would mean something else for a converted column is refused before the migration begins" {
  let table = (column : String) => {
    "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, \{column})"
  }
  // what it is, the table, more statements, what the error has to name
  let cases : Array[(String, String, Array[String], Array[String])] = [
    ("a generated column", table("half AS (n / 2)"), [], ["the column 'half'"]),
    (
      "a check of another column",
      table("q INTEGER CHECK (typeof(N) = 'integer')"),
      [],
      ["the column 'q'"],
    ),
    (
      "a constraint",
      table("UNIQUE (\"n\", \"m\")"),
      [],
      ["the constraint UNIQUE (\"n\", \"m\")"],
    ),
    (
      "a default on the column itself",
      "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER DEFAULT 5, \"m\" INTEGER, \"name\" TEXT)",
      [],
      ["the column 'n'", "\"n\" INTEGER DEFAULT 5"],
    ),
    (
      "another type",
      "(\"id\" TEXT PRIMARY KEY, \"n\" NUMERIC, \"m\" INTEGER, \"name\" TEXT)",
      [],
      ["the column 'n'"],
    ),
    (
      "indexes",
      upk_plain,
      [
        "CREATE INDEX \"big\" ON \"Item\" (\"m\") WHERE \"n\" > 10", "CREATE UNIQUE INDEX \"half\" ON \"Item\" (\"n\" % 100)",
        "CREATE INDEX \"uniq_mine\" ON \"Item\" (\"m\", N)",
      ],
      ["the index 'big'", "the index 'half'", "the index 'uniq_mine'"],
    ),
    (
      "a reference to it",
      table("UNIQUE (\"m\")"),
      ["CREATE TABLE \"child\" (\"k\" INTEGER REFERENCES item (\"n\"))"],
      ["the table 'child'"],
    ),
    (
      "triggers",
      upk_plain,
      [
        "CREATE TRIGGER \"writes\" AFTER INSERT ON \"Label\" BEGIN UPDATE \"Item\" SET \"n\" = 1; END",
        "CREATE TRIGGER \"by_place\" AFTER INSERT ON \"Label\" BEGIN INSERT INTO item VALUES (NEW.\"id\", 1, 2, 'x'); END",
      ],
      ["the trigger 'writes'", "the trigger 'by_place'"],
    ),
    (
      "views",
      upk_plain,
      [
        "CREATE VIEW \"named\" AS SELECT N FROM \"Item\"", "CREATE VIEW \"all of it\" AS SELECT i.* FROM ITEM AS i",
        "CREATE VIEW \"of a view\" AS SELECT DISTINCT * FROM \"all of it\"", "CREATE VIEW \"joined\" AS SELECT a.\"id\" FROM \"Item\" AS a NATURAL JOIN \"Label\"",
      ],
      [
        "the view 'named'", "the view 'all of it'", "the view 'of a view'", "the view 'joined'",
      ],
    ),
    (
      "a full-text index of it",
      upk_plain,
      ["CREATE VIRTUAL TABLE \"words\" USING fts5(\"n\", content='Item')"],
      ["the table 'words'"],
    ),
  ]
  for change in upk_changes() {
    let (kind, next, _) = change
    guard kind != "check" else { continue }
    for case in cases {
      let (what, definition, more, named) = case
      let outcome = upk_refusal(upk_made_over(definition, more), next)
      assert_eq(
        (kind, what, named.filter(part => !outcome.contains(part))),
        (kind, what, []),
      )
    }
  }
}

///|
async test "a definition that cannot be kept under its name for a while is refused, whatever changes" {
  let cases = [
    (
      "(num INTEGER PRIMARY KEY AUTOINCREMENT, \"id\" TEXT, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, UNIQUE (\"id\"))",
      "AUTOINCREMENT",
    ),
    (
      "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, q INTEGER CHECK (item.q < 5))",
      "its own name",
    ),
    (
      "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER, \"m\" INTEGER, \"name\" TEXT, rowid TEXT, _rowid_ TEXT, OID TEXT)",
      "the number of a row",
    ),
  ]
  for change in upk_changes() {
    let (kind, next, _) = change
    for case in cases {
      let (definition, named) = case
      let outcome = upk_refusal(upk_made_over(definition, []), next)
      assert_eq(
        (kind, definition, outcome.contains(named)),
        (kind, definition, true),
      )
    }
  }
}

///|
async test "rows that referred to nothing before SQLite makes a table anew do not stop it" {
  let driver = upk_made_over(upk_plain, [
    "PRAGMA foreign_keys = OFF", "CREATE TABLE \"mine\" (\"label\" TEXT REFERENCES \"Label\" (\"id\"))",
    "INSERT INTO \"mine\" VALUES ('nobody')", "PRAGMA foreign_keys = ON",
  ])
  upk_migrate((upk_changes()[0].1)(driver))
  assert_eq(upk_first(driver, "SELECT \"label\" FROM \"mine\""), "nobody")
  driver.close()
}

///|
async test "a converted column that refers to another table, or is referred to, is refused; one that keeps its numbers is not" {
  let table = (n : String, more : String) => {
    "(\"id\" TEXT PRIMARY KEY, \"n\" INTEGER\{n}, \"m\" INTEGER, \"name\" TEXT\{more})"
  }
  let numbers = [
    "CREATE TABLE num (k INTEGER PRIMARY KEY)", "INSERT INTO num (k) VALUES (7), (8), (9), (10), (700)",
  ]
  // what it is, the table, whether the column alone refers
  let cases = [
    ("the column refers", table(" REFERENCES num (k)", ""), true),
    ("in other quotes", table(" REFERENCES [num](`k`)", ""), true),
    (
      "the table does",
      table("", ", FOREIGN KEY ([N]) REFERENCES num (k)"),
      false,
    ),
    (
      "a column of the table refers to it",
      table("", ", parent INTEGER REFERENCES item (N), UNIQUE (\"id\")"),
      false,
    ),
  ]
  for change in upk_changes() {
    let (kind, next, _) = change
    for case in cases {
      let (what, definition, alone) = case
      // SQLite itself wants a key on what is referred to, which would be refused.
      guard kind != "check" || !definition.contains("parent") else { continue }
      let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      upk_install(driver)
      for
        sql in [
          "PRAGMA foreign_keys = OFF",
          "DROP TABLE \"Item\"",
          ..numbers,
          "CREATE TABLE \"Item\" " + definition,
          "INSERT INTO \"Item\" (\"id\", \"n\", \"m\") VALUES ('i1', 7, 1)",
          "PRAGMA foreign_keys = ON",
        ] {
        let _ = driver.execute(sql, [])
      }
      if kind == "check" || (kind == "float" && alone) {
        upk_migrate(next(driver))
        assert_eq(
          (
            kind,
            what,
            upk_first(
              driver, "SELECT num.k FROM \"Item\" JOIN num ON num.k = \"n\"",
            ),
          ),
          (kind, what, "7"),
        )
        driver.close()
      } else {
        let outcome = upk_refusal(driver, next)
        assert_eq(
          (kind, what, outcome.has_prefix("SQLite has to make")),
          (kind, what, true),
        )
      }
    }
  }
}

///|
async test "temporary triggers and views stop SQLite from making a table anew, and so does a view of a view under another name" {
  let trigger = "CREATE TEMP TRIGGER \"watch\" AFTER INSERT ON \"Item\" BEGIN SELECT 1; END"
  for change in upk_changes() {
    let (kind, next, _) = change
    let outcome = upk_refusal(upk_made_over(upk_plain, [trigger]), next)
    assert_eq(
      (kind, outcome.contains("the temporary trigger 'watch'")),
      (kind, true),
    )
    let views = [
      "CREATE TEMP VIEW \"glance\" AS SELECT \"n\" FROM \"Item\"", "CREATE VIEW \"renamed\" AS SELECT \"n\" AS x FROM \"Item\"",
      "CREATE VIEW \"next\" AS SELECT x AS y FROM \"renamed\"", "CREATE VIEW \"last\" AS SELECT y FROM \"next\"",
      "CREATE VIEW \"other\" AS SELECT \"m\" FROM \"Item\"",
    ]
    let driver = upk_made_over(upk_plain, views)
    if kind == "check" {
      upk_migrate(next(driver))
      assert_eq(upk_first(driver, "SELECT y FROM \"last\""), "7")
      assert_eq(upk_first(driver, "SELECT \"n\" FROM \"glance\""), "7")
      driver.close()
      continue
    }
    let outcome = upk_refusal(driver, next)
    let named = [
      "the temporary view 'glance'", "the view 'renamed'", "the view 'next'", "the view 'last'",
      "the view 'other'",
    ].filter(view => outcome.contains(view))
    assert_eq(
      (kind, named),
      (
        kind,
        [
          "the temporary view 'glance'", "the view 'renamed'", "the view 'next'",
          "the view 'last'",
        ],
      ),
    )
  }
}

///|
async test "whichever statement of a migration fails, SQLite renames as it did before, and the migration can be done" {
  let decimal = (name : String) => {
    @core.Property::decimal(name, precision=12, scale=2, nullable=true)
  }
  let wrong : Array[String] = []
  let failed : Array[String] = []
  // Before the statement is run, and after.
  for after in [false, true] {
    for call in 1..<1000 {
      let driver = upk_made_over(upk_plain, ["PRAGMA legacy_alter_table = OFF"])
      let faulty = FaultInjectingDriver::wrap(driver, fail_after_execute=after)
      let ctrl = upk_controller(faulty, decimal)
      let engine = MigrationEngine::new()
      let diff = engine.generate_migration_diff(ctrl)
      let options = MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
      )
      faulty.arm(call)
      let _ = Some(engine.migrate(ctrl, options~)) catch { _ => None }
      let sql = faulty.triggered_sql()
      faulty.disarm()
      if sql is Some(sql) {
        failed.push(sql)
        let left = (
          upk_first(driver, "PRAGMA legacy_alter_table"),
          upk_first(driver, "PRAGMA foreign_keys"),
        )
        if left != ("0", "1") {
          wrong.push("\{sql}: left \{@debug.to_string(left)}")
        }
        // Once the new version is recorded there is nothing left to rebuild.
        if load_unfinished_migration_run(driver) is Some(_) &&
          load_migration_manifest(driver) is Some(manifest) &&
          manifest.model_hash == diff.from_model_hash {
          let _ = engine.migrate(ctrl, options~) catch {
            err => {
              wrong.push("\{sql}: again \{@debug.to_string(err)}")
              continue
            }
          }
          let n = upk_first(driver, "SELECT \"n\" FROM \"Item\"")
          if n != "700" {
            wrong.push("\{sql}: n is \{n}")
          }
        }
      }
      driver.close()
      if sql is None {
        break
      }
    }
  }
  assert_eq(wrong, [])
  // It makes two tables anew, "Item" and that of the relation.
  assert_eq(
    failed
    .iter()
    .filter(sql => sql == "PRAGMA legacy_alter_table = OFF")
    .count(),
    4,
  )
}

///|
/// A column or a constraint of a table made at random.
priv struct UpkPart {
  /// Between the comma and the part.
  before : String
  text : String
  after : String
}

///|
fn[T] upk_pick(rng : MigFuzzRng, from : Array[T]) -> T {
  from[rng.next_int(from.length())]
}

///|
/// The definition of a table of `parts`, without those at `gone`, and with `added`
/// where the framework puts a new CHECK.
fn upk_render(
  parts : Array[UpkPart],
  gone~ : Int32 = -1,
  added~ : String = "",
) -> String {
  let out = StringBuilder()
  out.write_string("(")
  for i, part in parts {
    if i != gone {
      if i > 0 {
        out.write_string(",")
      }
      out.write_string(part.before + part.text)
    }
    if i == parts.length() - 1 {
      out.write_string(added)
    }
    out.write_string(part.after)
  }
  out.write_string(")")
  out.to_string()
}

///|
/// Tables with comments, names and constraints of every way to write them. The
/// generator knows which use the converted column, so a refusal has to be right
/// too, and what is migrated has to have the definition with nothing else changed.
async test "tables written at random are made anew word for word, or refused for a reason" {
  let comments = [
    " ", " ", " ", " /* the item's */ ", " -- don't, (\n", " /* \" [ ` */ ", " /* , CONSTRAINT \"axiom_chk_Item_m\" CHECK (0) */ ",
    "\n\t",
  ]
  let positive = (limit : Int64) => {
    @core.CheckConstraint::new(
      "m",
      Compare(op=Gt, lhs=Column("m"), rhs=IntLit(limit)),
    )
  }
  let positive_sql = "CONSTRAINT \"axiom_chk_Item_m\" CHECK ((\"m\" > 0))"
  let wrong : Array[String] = []
  let outcomes : Map[String, Int32] = Map([])
  for seed in 1..<=600 {
    let rng = MigFuzzRng::new(seed)
    let quoted = (name : String) => {
      upk_pick(rng, ["\"\{name}\"", "`\{name}`", "[\{name}]", name])
    }
    let n_refers = rng.chance(1, 5)
    let n_name = quoted("n")
    let n_rest = if n_refers {
      upk_pick(rng, comments) +
      upk_pick(rng, ["REFERENCES num (k)", "references [num](`k`)"])
    } else {
      ""
    }
    let texts = [
      "\"id\" TEXT PRIMARY KEY",
      "\{n_name} INTEGER\{n_rest}",
      "\{quoted("m")} INTEGER",
      "\{quoted("name")} TEXT",
    ]
    let mut uses_n = false
    for
      name in [
        "`it's`", "\"a \"\"b\"\"\"", "[c'd,]", "\"e`f\"", "g$h", "\"ü'\"",
      ] {
      guard rng.chance(1, 3) else { continue }
      let (body, uses) = upk_pick(rng, [
        ("TEXT", false),
        ("TEXT DEFAULT 'it''s (,'", false),
        ("INTEGER REFERENCES num (k)", false),
        ("TEXT COLLATE NOCASE CHECK (\{name} <> 'bad)')", false),
        ("INTEGER AS (\"m\" * 2) STORED", false),
        ("INTEGER CHECK ([N] IS NULL OR `n` > 0)", true),
        ("INTEGER GENERATED ALWAYS AS (n + 1) VIRTUAL", true),
      ])
      uses_n = uses_n || uses
      texts.insert(rng.next_int(texts.length()) + 1, name + " " + body)
    }
    for
      constraint in [
        ("CONSTRAINT \"don't\" CHECK (\"m\" < 100)", false),
        ("UNIQUE (\"id\", [m])", false),
        ("FOREIGN KEY (`m`) REFERENCES num (k)", false),
        ("FOREIGN KEY (\"n\") REFERENCES num (k)", true),
        ("CHECK (`n` < 1000)", true),
      ] {
      if rng.chance(1, 6) {
        uses_n = uses_n || constraint.1
        texts.push(constraint.0)
      }
    }
    let had_check = rng.chance(1, 2)
    let mut check_at = -1
    if had_check {
      let first = texts
        .iter()
        .filter(t => t.contains(" INTEGER") || t.contains(" TEXT"))
        .count()
      check_at = first + rng.next_int(texts.length() - first + 1)
      texts.insert(check_at, positive_sql)
    }
    let parts : Array[UpkPart] = texts.map(text => {
      before: upk_pick(rng, comments),
      text,
      after: upk_pick(rng, comments),
    })
    let kind = upk_pick(rng, ["float", "decimal", "check"])
    let number = (name : String) => {
      match kind {
        "float" if name == "n" => @core.Property::float(name, nullable=true)
        "decimal" if name == "n" =>
          @core.Property::decimal(name, precision=12, scale=2, nullable=true)
        _ => upk_int(name)
      }
    }
    // The next version has the check it had, another, or none.
    let limit = upk_pick(rng, [Some(0L), Some(-5L), None])
    let checks = limit.map(positive).iter().collect()
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let _ = MigrationEngine::new().setup(
      upk_controller(
        driver,
        upk_int,
        checks=if had_check { [positive(0L)] } else { [] },
      ),
      options=SetupMigrationOptions::install(),
    )
    let definition = upk_render(parts)
    for
      sql in [
        "PRAGMA foreign_keys = OFF",
        "DROP TABLE \"Item\"",
        "CREATE TABLE num (k INTEGER PRIMARY KEY)",
        "INSERT INTO num (k) VALUES (1), (7), (700)",
        "CREATE TABLE \"Item\" " + definition,
        "PRAGMA foreign_keys = ON",
        "INSERT INTO \"Item\" (\"id\", \"n\", \"m\") VALUES ('i1', 7, 1)",
      ] {
      let _ = driver.execute(sql, [])
    }
    let stored = "SELECT sql FROM sqlite_master WHERE name = 'Item'"
    let same_check = had_check == (limit is Some(_)) &&
      (limit is None || limit == Some(0L))
    let refused = kind != "check" && (uses_n || (n_refers && kind == "decimal"))
    let outcome = try {
      upk_migrate(upk_controller(driver, number, checks~))
      "migrated"
    } catch {
      MigrationError::DialectCapability(operation="rebuild-table", ..) =>
        "refused"
      err => @debug.to_string(err)
    }
    outcomes[outcome] = outcomes.get_or_default(outcome, 0) + 1
    let expected_parts = if kind == "float" {
      parts.map(part => {
        ..part,
        text: part.text.replace(
          old="\{n_name} INTEGER\{n_rest}",
          new="\{n_name} REAL\{n_rest}",
        ),
      })
    } else {
      parts
    }
    let expected = if refused {
      definition
    } else if kind == "check" && same_check {
      definition
    } else {
      upk_render(
        expected_parts,
        gone=check_at,
        added=match limit {
          Some(limit) =>
            ", CONSTRAINT \"axiom_chk_Item_m\" CHECK ((\"m\" > \{if limit < 0L { "(\{limit})" } else { limit.to_string() }}))"
          None => ""
        },
      )
    }
    let found = (
      outcome,
      upk_first(driver, stored),
      upk_first(driver, "SELECT CAST(\"n\" AS INTEGER) FROM \"Item\""),
    )
    let wanted = (
      if refused {
        "refused"
      } else {
        "migrated"
      },
      "CREATE TABLE \"Item\" " + expected,
      if kind == "decimal" && !refused {
        "700"
      } else {
        "7"
      },
    )
    if found != wanted {
      wrong.push(
        "seed \{seed}, \{kind}: \{@debug.to_string(found)}, not \{@debug.to_string(wanted)}",
      )
    }
    driver.close()
  }
  assert_eq(wrong, [])
  assert_true(
    outcomes.get_or_default("migrated", 0) > 200 &&
    outcomes.get_or_default("refused", 0) > 50,
  )
}
