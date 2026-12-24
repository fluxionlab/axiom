// Text is ordered and compared by `COLLATE "C"`, whatever the collation of the
// database is, so that the rows come in the order of SQLite. PostgreSQL uses an
// index for this only if the index has the same collation: the columns are
// declared with it.

///|
/// Keeps the plan of each query it runs.
priv struct TicDriver {
  inner : &@driver.DatabaseDriver
  plans : Array[String]
}

///|
impl @driver.DatabaseDriver for TicDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for TicDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for TicDriver with fn query(self, sql, params) {
  let plan = self.inner.query("EXPLAIN (COSTS OFF) " + sql, params)
  self.plans.push(
    plan
    .map(row => {
      match row.get_at(0) {
        Some(Text(line)) => line
        _ => "?"
      }
    })
    .join("\n"),
  )
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for TicDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for TicDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for TicDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for TicDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for TicDriver with fn close(self) {
  self.inner.close()
}

///|
/// With `later`, a property, its index and a relation more.
fn tic_schema(later : Bool) -> @core.Schema raise @core.SchemaError {
  let code = (name : String) => @core.Property::string(name, nullable=true)
  let index = (name : String) => @core.IndexSpec::new("by_" + name, [name])
  let relation = (name : String, cardinality : @core.Cardinality) => {
    @core.Relation::new(
      name=Some(name),
      source="Doc",
      source_property=name.to_lower(),
      target="Person",
      target_property="docs_" + name.to_lower(),
      cardinality~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "tic",
      entities=[
        @core.Entity::new("Person", properties=[code("name")]),
        @core.Entity::new(
          "Doc",
          properties=if later {
            [code("code"), code("label")]
          } else {
            [code("code")]
          },
          indexes=if later {
            [index("code"), index("label")]
          } else {
            [index("code")]
          },
        ),
      ],
      relations=if later {
        [
          relation("Owner", ManyToOne),
          relation("Reader", ManyToMany),
          relation("Editor", ManyToOne),
          relation("Critic", ManyToMany),
        ]
      } else {
        [relation("Owner", ManyToOne), relation("Reader", ManyToMany)]
      },
    ),
  ])
}

///|
/// The columns of text in the tables of `schema` that have another collation.
async fn tic_other_collation(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> Array[String] raise Error {
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  let map = storage.table_map(@kernel.Cap::mint())
  let tables : Array[String] = []
  for _, entity in map.entities {
    tables.push(entity.table_name)
  }
  for _, relation in map.relations {
    if relation.layout is JoinTable(table_name~, ..) {
      tables.push(table_name)
    }
  }
  let out : Array[String] = []
  let mut seen = 0
  for table in tables {
    for
      row in driver.query(
        "SELECT column_name, coalesce(collation_name, 'default') FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = $1 AND data_type = 'text' ORDER BY 1",
        [Text(table)],
      ) {
      seen += 1
      if row.get_at(1) != Some(Text("C")) && row.get_at(0) is Some(Text(column)) {
        out.push("\{table}.\{column}")
      }
    }
  }
  assert_true(seen >= tables.length())
  out
}

///|
/// The plan of what `run` asks if it reads the whole table.
async fn tic_plan(
  driver : TicDriver,
  run : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> String raise Error {
  driver.plans.clear()
  run(driver)
  let plan = driver.plans.join("\n")
  if plan.contains("Seq Scan") || !plan.contains("Index") {
    plan
  } else {
    "by index"
  }
}

///|
async fn tic_check(
  pg : &@driver.DatabaseDriver,
  schema : @core.Schema,
  columns : Array[String],
) -> Unit raise Error {
  let other = tic_other_collation(pg, schema)
  let storage = @storage.ERStorage::new(schema, pg.dialect())
  let map = storage.table_map(@kernel.Cap::mint())
  let doc = map.entities["Doc"]
  let quote = (name : String) => pg.dialect().quote_identifier(name)
  let into = columns.map(name => quote(doc.column_by_property[name].column_name))
  let table = quote(doc.table_name)
  let _ = pg.execute(
    "INSERT INTO \{table} (\{quote("id")}, \{into.join(", ")}) SELECT md5(i::text), \{into.map(_ => "md5((i * 7)::text)").join(", ")} FROM generate_series(1, 20000) AS i",
    [],
  )
  let _ = pg.execute("ANALYZE \{table}", [])
  let driver : TicDriver = { inner: pg, plans: [], }
  let text = (s : String) => @driver.SqlValue::Text(s)
  let plans : Array[(String, String)] = []
  let look = async fn(
    what : String,
    match_exp : @storage.MatchExp,
    order_by : Array[@storage.OrderBy],
  ) raise Error {
    plans.push(
      (
        what,
        tic_plan(driver, async fn(d) {
          let _ = storage.find(
            d,
            "Doc",
            match_exp~,
            modifier=Some(@storage.Modifier::new(order_by~, limit=Some(5))),
          )
        }),
      ),
    )
  }
  for name in columns {
    look("\{name} is", Eq(name, text("x")), [])
    look("\{name} in", In(name, [text("x"), text("y")]), [])
    look("\{name} after", Gt(name, text("fff")), [])
    look("\{name} between", Between(name, text("aa"), text("ab")), [])
    look("\{name} first", All, [@storage.OrderBy::asc(name)])
  }
  look("id is", Eq("id", text("x")), [])
  look("id after", Gt("id", text("fff")), [])
  look("id first", All, [@storage.OrderBy::asc("id")])
  let slow = plans.filter(plan => plan.1 != "by index")
  assert_eq((other, slow), ([], []))
}

///|
async test "a query of text by its order uses the index (PostgreSQL)" {
  @driver.with_isolated_pg_db("tic", async fn(pg) {
    let schema = tic_schema(true)
    let ctrl = @axiom.new_managed_controller(schema, pg).controller
    ctrl.setup()
    tic_check(pg, schema, ["code", "label"])
  })
}

///|
async test "a column that a migration adds is ordered by its index (PostgreSQL)" {
  @driver.with_isolated_pg_db("tic_migrate", async fn(pg) {
    let engine = @migration.MigrationEngine::new()
    let first = @axiom.new_managed_controller(tic_schema(false), pg).controller
    let _ = engine.setup(
      first,
      options=@migration.SetupMigrationOptions::install(),
    )
    let schema = tic_schema(true)
    let ctrl = @axiom.new_managed_controller(schema, pg).controller
    let diff = engine.generate_migration_diff(ctrl)
    let _ = engine.migrate(
      ctrl,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(@migration.approve_migration_diff(diff, [])),
      ),
    )
    tic_check(pg, schema, ["code", "label"])
  })
}

///|
/// Installs the schema and gives every column for text the collation of the
/// database, as versions before this rule made them.
async fn tic_install_old(
  pg : &@driver.DatabaseDriver,
) -> @core.Schema raise Error {
  let schema = tic_schema(true)
  let _ = @migration.MigrationEngine::new().setup(
    @axiom.new_managed_controller(schema, pg).controller,
    options=@migration.SetupMigrationOptions::install(),
  )
  let _ = pg.execute(
    "DO $$ DECLARE c record; BEGIN FOR c IN SELECT table_name, column_name FROM information_schema.columns WHERE table_schema = 'public' AND data_type = 'text' LOOP EXECUTE format('ALTER TABLE %I ALTER COLUMN %I TYPE text', c.table_name, c.column_name); END LOOP; END $$",
    [],
  )
  assert_true(!tic_other_collation(pg, schema).is_empty())
  schema
}

///|
async test "a database whose columns have the collation of the database is not attached to in silence (PostgreSQL)" {
  @driver.with_isolated_pg_db("tic_attach", async fn(pg) {
    let schema = tic_install_old(pg)
    let ways : Array[(String, async () -> Unit raise Error)] = [
      (
        "set up",
        async fn() raise Error {
          @axiom.new_managed_controller(schema, pg).controller.setup()
        },
      ),
      (
        "attached to",
        async fn() raise Error {
          @axiom.new_managed_controller(schema, pg).controller.setup_with_mode(
            Attach,
          )
        },
      ),
      (
        "with its manifest",
        async fn() raise Error {
          let _ = @migration.MigrationEngine::new().setup(
            @axiom.new_managed_controller(schema, pg).controller,
          )
        },
      ),
    ]
    let silent : Array[String] = []
    for way in ways {
      let message = try {
        (way.1)()
        ""
      } catch {
        err => @debug.to_string(err)
      }
      if !(message.contains("rel_Reader") &&
        message.contains("_RealDictionary_")) {
        silent.push("\{way.0}: \{message}")
      }
    }
    assert_eq(silent, [])
  })
}

///|
async test "a migration gives the columns that are there the collation of text (PostgreSQL)" {
  @driver.with_isolated_pg_db("tic_existing", async fn(pg) {
    let schema = tic_install_old(pg)
    let engine = @migration.MigrationEngine::new()
    let ctrl = @axiom.new_managed_controller(schema, pg).controller
    let diff = engine.generate_migration_diff(ctrl)
    let _ = engine.migrate(
      ctrl,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(@migration.approve_migration_diff(diff, [])),
      ),
    )
    tic_check(pg, schema, ["code", "label"])
  })
}
