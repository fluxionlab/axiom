// An integer that a declaration writes is the one the rows are compared with, or get: the default
// of a column, a constraint, a condition. No `Double` between them makes another of it, as it
// does with most integers beyond 2^53.

///|
/// Among them neighbours that are one and the same `Double`.
let bid_values : Array[Int64] = [
  7L, 9007199254740991L, 9007199254740992L, 9007199254740993L, -9007199254740993L,
  123456789012345678L, 1152921504606846976L, 1152921504606846977L, 9223372036854775806L,
  9223372036854775807L, -9223372036854775808L,
]

///|
/// Each of `bid_values`, and those next to it.
fn bid_rows() -> Array[Int64] {
  let rows : Array[Int64] = []
  for v in bid_values {
    for
      near in [
        if v == -9223372036854775808L {
          v
        } else {
          v - 1L
        },
        v,
        if v == 9223372036854775807L {
          v
        } else {
          v + 1L
        },
      ] {
      if !rows.contains(near) {
        rows.push(near)
      }
    }
  }
  rows
}

///|
/// The integers that a `Decimal(18, 0)` holds.
fn bid_is_short(n : Int64) -> Bool {
  n > -1000000000000000000L && n < 1000000000000000000L
}

///|
/// `n` as JSON, with the text it is written in.
fn bid_json(n : Int64, suffix~ : String = "") -> Json {
  Json::number(n.to_double(), repr=n.to_string() + suffix)
}

///|
let bid_ops : Array[(String, (Json) -> @core.MatchOp, (Int64, Int64) -> Bool)] = [
  ("eq", j => @core.MatchOp::eq(j), (a, b) => a == b),
  ("ne", j => @core.MatchOp::ne(j), (a, b) => a != b),
  ("gt", j => @core.MatchOp::gt(j), (a, b) => a > b),
  ("gte", j => @core.MatchOp::gte(j), (a, b) => a >= b),
  ("lt", j => @core.MatchOp::lt(j), (a, b) => a < b),
  ("lte", j => @core.MatchOp::lte(j), (a, b) => a <= b),
  ("in", j => @core.MatchOp::in_([j]), (a, b) => a == b),
  ("not in", j => @core.MatchOp::not_in([j]), (a, b) => a != b),
]

///|
async fn bid_on_sqlite(
  body : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body(db)
  db.close()
}

///|
fn bid_decimal(text : String) -> @driver.SqlValue raise Error {
  Decimal(@core.DecimalValue::from_string(text))
}

///|
fn bid_text(value : @driver.SqlValue?) -> String {
  match value {
    Some(Int(n)) => "Int \{n}"
    Some(Decimal(d)) => "Decimal \{d.to_string()}"
    Some(Float(f)) => "Float \{f}"
    Some(Text(s)) => "Text \{s}"
    None | Some(Null) => "Null"
    Some(other) => @debug.to_string(other)
  }
}

///|
fn bid_schema(
  entities : Array[@core.Entity],
  interactions~ : Array[@core.Interaction] = [],
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("bid", entities~, interactions~),
  ])
}

///|
/// A storage of `entities`, set up.
async fn bid_storage(
  db : &@driver.DatabaseDriver,
  entities : Array[@core.Entity],
) -> @storage.ERStorage raise Error {
  let storage = @storage.ERStorage::new(bid_schema(entities), db.dialect())
  storage.setup(db)
  storage
}

///|
async fn bid_create(
  storage : @storage.ERStorage,
  db : &@driver.DatabaseDriver,
  entity : String,
  fields : Array[(String, @driver.SqlValue)],
) -> @storage.Record raise Error {
  storage.create(@kernel.Cap::mint(), db, entity, Map::from_array(fields), [])
}

///|
async fn bid_conditions(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let storage = bid_storage(db, [
    @core.Entity::new("Row", properties=[
      @core.Property::int("n"),
      @core.Property::decimal("d", precision=18, scale=0, nullable=true),
    ]),
  ])
  let rows = bid_rows()
  for r in rows {
    let _ = bid_create(storage, db, "Row", [
      ("id", Text(r.to_string())),
      ("n", Int(r)),
      ("d", if bid_is_short(r) { bid_decimal(r.to_string()) } else { Null }),
    ])
  }
  let wrong : Array[String] = []
  for column in ["n", "d"] {
    let rows = if column == "d" { rows.filter(bid_is_short) } else { rows }
    for v in bid_values {
      if column == "d" && !bid_is_short(v) {
        continue
      }
      for op in bid_ops {
        for suffix in ["", ".0"] {
          let asked = @core.BoolExp::atom(column, (op.1)(bid_json(v, suffix~)))
          let found = storage
            .find(db, "Row", match_exp=@storage.bool_exp_to_match_exp(asked))
            .map(row => row.id().unwrap())
          found.sort()
          let want = rows.filter(r => (op.2)(r, v)).map(r => r.to_string())
          want.sort()
          if found != want {
            wrong.push("\{column} \{op.0} \{v}\{suffix}")
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a condition finds the rows of the integer it writes (SQLite)" {
  bid_on_sqlite(bid_conditions)
}

///|
async test "a condition finds the rows of the integer it writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_conditions", async fn(db) {
    bid_conditions(db)
  })
}

///|
/// A decimal that no `Float` holds, before and after the point.
async fn bid_decimals(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let storage = bid_storage(db, [
    @core.Entity::new("Row", properties=[
      @core.Property::decimal("d", precision=18, scale=2),
      @core.Property::float("f", nullable=true),
    ]),
  ])
  for text in ["1234567890123456.77", "1234567890123456.78"] {
    let _ = bid_create(storage, db, "Row", [
      ("id", Text(text)),
      ("d", bid_decimal(text)),
      ("f", Float(0.1)),
    ])
  }
  let find = async fn(column : String, op : @core.MatchOp) raise Error {
    let found = storage
      .find(
        db,
        "Row",
        match_exp=@storage.bool_exp_to_match_exp(
          @core.BoolExp::atom(column, op),
        ),
      )
      .map(row => row.id().unwrap())
    found.sort()
    found
  }
  let literal = Json::number(1234567890123456.78, repr="1234567890123456.78")
  assert_eq(find("d", @core.MatchOp::eq(literal)), ["1234567890123456.78"])
  assert_eq(find("d", @core.MatchOp::lt(literal)), ["1234567890123456.77"])
  assert_eq(find("d", @core.MatchOp::in_([literal])), ["1234567890123456.78"])
  // A column of floats is asked for the float that the number is read as.
  let tenth = Json::number(0.1, repr="0.1000000000000000000001")
  assert_eq(find("f", @core.MatchOp::eq(tenth)).length(), 2)
}

///|
async test "a condition on a decimal keeps the digits it writes (SQLite)" {
  bid_on_sqlite(bid_decimals)
}

///|
async test "a condition on a decimal keeps the digits it writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_decimals", async fn(db) { bid_decimals(db) })
}

///|
let bid_default_decimal : String = "1234567890123456.78"

///|
fn bid_default(json : Json) -> @core.DefaultValueSpec? {
  Some(@core.DefaultValueSpec::literal(json))
}

///|
/// A column of each kind whose default is a number, and what a row gets.
fn bid_defaults(
  prefix : String,
  shared~ : Bool = false,
) -> Array[(@core.Property, String)] {
  let out : Array[(@core.Property, String)] = []
  for i, v in bid_values {
    // The columns of a table for two entities are there for both.
    let nullable = shared
    out.push(
      (
        @core.Property::int(
          "\{prefix}int_\{i}",
          nullable~,
          default_value=bid_default(bid_json(v)),
        ),
        "Int \{v}",
      ),
    )
    out.push(
      (
        @core.Property::timestamp(
          "\{prefix}time_\{i}",
          nullable~,
          default_value=bid_default(bid_json(v, suffix=".0")),
        ),
        "Int \{v}",
      ),
    )
    out.push(
      (
        @core.Property::decimal(
          "\{prefix}whole_\{i}",
          precision=if bid_is_short(v) { 18 } else { 19 },
          scale=0,
          nullable~,
          default_value=bid_default(bid_json(v)),
        ),
        "Decimal \{v}",
      ),
    )
    out.push(
      (
        @core.Property::string(
          "\{prefix}text_\{i}",
          nullable~,
          default_value=bid_default(bid_json(v)),
        ),
        "Text \{v}",
      ),
    )
    out.push(
      (
        @core.Property::json(
          "\{prefix}json_\{i}",
          nullable~,
          default_value=bid_default(bid_json(v)),
        ),
        "Text \{v}",
      ),
    )
    out.push(
      (
        @core.Property::custom(
          "\{prefix}custom_\{i}",
          @core.CustomPropertyTypeDesc::new(
            "bid_counter",
            sqlite_type="INTEGER",
            postgres_type="BIGINT",
          ),
          nullable~,
          default_value=bid_default(bid_json(v)),
        ),
        "Int \{v}",
      ),
    )
  }
  out.push(
    (
      @core.Property::decimal(
        "\{prefix}money",
        precision=18,
        scale=2,
        nullable=shared,
        default_value=bid_default(
          Json::number(1234567890123456.78, repr=bid_default_decimal),
        ),
      ),
      "Decimal \{bid_default_decimal}",
    ),
  )
  out
}

///|
/// The columns of `row` that are not what `defaults` say.
fn bid_not_default(
  what : String,
  row : @storage.Record,
  defaults : Array[(@core.Property, String)],
) -> Array[String] {
  let wrong : Array[String] = []
  for item in defaults {
    let has = bid_text(row.get(item.0.name))
    if has != item.1 {
      wrong.push("\{what} \{item.0.name}: \{has}, not \{item.1}")
    }
  }
  wrong
}

///|
/// SQLite holds a decimal in 18 digits.
fn bid_defaults_on(
  db : &@driver.DatabaseDriver,
  prefix : String,
  shared~ : Bool = false,
) -> Array[(@core.Property, String)] {
  bid_defaults(prefix, shared~).filter(item => {
    db.dialect() == Postgres ||
    !(item.0.kind is Scalar(Decimal(precision=19, ..)))
  })
}

///|
async fn bid_created_defaults(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let defaults = bid_defaults_on(db, "")
  let own = bid_defaults_on(db, "own_", shared=true)
  let common = bid_defaults_on(db, "all_", shared=true)
  let storage = bid_storage(db, [
    @core.Entity::new(
      "Row",
      properties=[
        @core.Property::string("label"),
        ..defaults.map(item => item.0),
      ],
    ),
    @core.Entity::new(
      "Part",
      properties=[@core.Property::string("label"), ..own.map(item => item.0)],
    ),
    @core.Entity::merged(
      "Whole",
      input_entities=["Part"],
      common_properties=common.map(item => item.0),
    ),
  ])
  let wrong : Array[String] = []
  let look = async fn(
    what : String,
    entity : String,
    defaults : Array[(@core.Property, String)],
  ) raise Error {
    let row = storage.find_one(db, entity, Eq("label", Text(what))).unwrap()
    wrong.append(bid_not_default(what, row, defaults))
  }
  let given = (label : String) => {
    let fields : Map[String, @driver.SqlValue] = { "label": Text(label) }
    fields
  }
  let one = storage.create(@kernel.Cap::mint(), db, "Row", given("one"), [])
  wrong.append(bid_not_default("answered", one, defaults))
  look("one", "Row", defaults)
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    db,
    "Row",
    [given("first"), given("second")],
    [],
  )
  look("first", "Row", defaults)
  look("second", "Row", defaults)
  let _ = storage.create(@kernel.Cap::mint(), db, "Part", given("part"), [])
  look("part", "Part", own)
  look("part", "Part", common)
  assert_eq(wrong, [])
}

///|
async test "a row gets the number that the default of a column writes (SQLite)" {
  bid_on_sqlite(bid_created_defaults)
}

///|
async test "a row gets the number that the default of a column writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_defaults", async fn(db) {
    bid_created_defaults(db)
  })
}

///|
/// The rows that were there before a column get its default from the migration that adds it.
async fn bid_migrated_defaults(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let defaults = bid_defaults_on(db, "")
  let schema = (more : Array[@core.Property]) => {
    bid_schema([
      @core.Entity::new(
        "Row",
        properties=[@core.Property::string("label"), ..more],
      ),
    ])
  }
  let engine = @migration.MigrationEngine::new()
  let before = @axiom.new_managed_controller(schema([]), db).controller
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  let _ = before
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Row", { "label": Text("old") })
  let after = @axiom.new_managed_controller(
      schema(defaults.map(item => item.0)),
      db,
    ).controller
  let diff = engine.generate_migration_diff(after)
  let _ = engine.migrate(
    after,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, [])),
    ),
  )
  let row = after.find_one("Row", All).unwrap()
  assert_eq(bid_not_default("old", row, defaults), [])
}

///|
async test "a migration gives the rows the number that a default writes (SQLite)" {
  bid_on_sqlite(bid_migrated_defaults)
}

///|
async test "a migration gives the rows the number that a default writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_migrated", async fn(db) {
    bid_migrated_defaults(db)
  })
}

///|
/// A column of floats is asked for the float that a number is read as: by the constraint, by a
/// query, and where a row is looked at in memory.
async fn bid_floats(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let written : Array[Json] = [
    bid_json(9007199254740993L),
    bid_json(1152921504606846977L),
    Json::number(1.0e19, repr="10000000000000000001"),
    Json::number(1234567890123456800000.0, repr="1234567890123456789012"),
    Json::number(0.1, repr="0.1000000000000000000001"),
    Json::number(-2.5, repr="-2.50"),
  ]
  let entities : Array[@core.Entity] = []
  let cases : Array[(String, Double, @core.MatchOp, (Int64, Int64) -> Bool)] = []
  for i, json in written {
    guard json is Number(f, ..) else { fail("no number") }
    for j, op in bid_ops {
      let name = "F\{i}_\{j}"
      let match_op = (op.1)(json)
      cases.push((name, f, match_op, op.2))
      if op.0 == "not in" {
        continue
      }
      let one = @core.UniqueConstraint::new(
        "one",
        ["k"],
        where_clause=Some(@core.BoolExp::atom("f", match_op)),
        violation_code=Some("ONE"),
      )
      let other = @core.UniqueConstraint::new(
        "other",
        ["k"],
        where_clause=Some(
          @core.BoolExp::not_(@core.BoolExp::atom("f", match_op)),
        ),
        violation_code=Some("OTHER"),
      )
      let of = (name, constraints) => {
        @core.Entity::new(
          name,
          properties=[@core.Property::string("k"), @core.Property::float("f")],
          constraints~,
        )
      }
      entities.push(of(name, [one]))
      // SQLite says only which columns, so that the conditions are asked of the row.
      entities.push(of("\{name}_both", [other, one]))
    }
  }
  entities.push(
    @core.Entity::new("Row", properties=[@core.Property::float("f")]),
  )
  let storage = bid_storage(db, entities)
  let wrong : Array[String] = []
  for item in cases {
    let (name, f, op, holds) = item
    // A float and its neighbours, by how they are ordered.
    let near = [
      (-1L, f - f.abs() / 1.0e15),
      (0L, f),
      (1L, f + f.abs() / 1.0e15),
    ]
    for row in near {
      let (order, value) = row
      let want = holds(order, 0L)
      let id = "\{name} \{order}"
      let _ = bid_create(storage, db, "Row", [
        ("id", Text(id)),
        ("f", Float(value)),
      ])
      let found = storage
        .find(
          db,
          "Row",
          match_exp=@storage.bool_exp_to_match_exp(
            @core.BoolExp::and_(
              @core.BoolExp::atom("id", @core.MatchOp::eq(Json::string(id))),
              @core.BoolExp::atom("f", op),
            ),
          ),
        )
        .length()
      if (found == 1) != want {
        wrong.push("query: \{id}")
      }
      if op is NotIn(_) {
        continue
      }
      let told = async fn(entity : String) raise Error {
        let add = async fn() raise Error {
          let _ = bid_create(storage, db, entity, [
            ("k", Text(id)),
            ("f", Float(value)),
          ])
        }
        add()
        try {
          add()
          "nothing"
        } catch {
          @storage.StorageError::UniqueConstraintViolation(violation_code~, ..) =>
            violation_code.unwrap_or("no code")
          error => raise error
        }
      }
      let index = told(name)
      if index != (if want { "ONE" } else { "nothing" }) {
        wrong.push("index: \{id} \{index}")
      }
      let named = told("\{name}_both")
      if named != (if want { "ONE" } else { "OTHER" }) {
        wrong.push("named: \{id} \{named}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a condition on a float asks for the float that its number is read as (SQLite)" {
  bid_on_sqlite(bid_floats)
}

///|
async test "a condition on a float asks for the float that its number is read as (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_floats", async fn(db) { bid_floats(db) })
}

///|
/// The entity `name`, of whose rows with one `k` only one may be as `op` asks.
fn bid_one_of(
  name : String,
  column : String,
  ops : Array[@core.MatchOp],
) -> @core.Entity {
  @core.Entity::new(
    name,
    properties=[
      @core.Property::string("k"),
      @core.Property::int("n", nullable=true),
      @core.Property::decimal("d", precision=18, scale=0, nullable=true),
    ],
    constraints=ops.mapi((i, op) => {
      @core.UniqueConstraint::new(
        "one_\{i}",
        ["k"],
        where_clause=Some(@core.BoolExp::atom(column, op)),
        violation_code=Some("CODE_\{i}"),
      )
    }),
  )
}

///|
async fn bid_unique(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let entities : Array[@core.Entity] = []
  let cases : Array[(String, String, Int64, (Int64, Int64) -> Bool)] = []
  for i, v in bid_values {
    for j, op in bid_ops {
      for column in ["n", "d"] {
        if (column == "d" && !bid_is_short(v)) || op.0 == "not in" {
          continue
        }
        let name = "U\{column}\{i}_\{j}"
        entities.push(bid_one_of(name, column, [(op.1)(bid_json(v))]))
        cases.push((name, column, v, op.2))
      }
    }
  }
  let storage = bid_storage(db, entities)
  let wrong : Array[String] = []
  for item in cases {
    let (name, column, v, holds) = item
    for r in bid_rows() {
      // Those next to the integer are the ones that are taken for it.
      if (r - v).abs() > 1L || (column == "d" && !bid_is_short(r)) {
        continue
      }
      let value : @driver.SqlValue = if column == "n" {
        Int(r)
      } else {
        bid_decimal(r.to_string())
      }
      let add = async fn() raise Error {
        let _ = bid_create(storage, db, name, [
          ("k", Text(r.to_string())),
          (column, value),
        ])
      }
      add()
      let refused = try {
        add()
        false
      } catch {
        @storage.StorageError::UniqueConstraintViolation(..) => true
        error => raise error
      }
      if refused != holds(r, v) {
        wrong.push("\{name} \{v}: \{r} refused \{refused}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a unique constraint holds for the rows its condition writes (SQLite)" {
  bid_on_sqlite(bid_unique)
}

///|
async test "a unique constraint holds for the rows its condition writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_unique", async fn(db) { bid_unique(db) })
}

///|
/// Of two constraints on the same columns the one that is violated is named. SQLite says only
/// which columns, so that the conditions are asked of the row.
async fn bid_which_unique(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let entities : Array[@core.Entity] = []
  let cases : Array[(String, String, Int64)] = []
  for i, v in bid_values {
    for column in ["n", "d"] {
      if v == 9223372036854775807L || (column == "d" && !bid_is_short(v)) {
        continue
      }
      let written = bid_json(v)
      for
        pair in [
          (
            "eq",
            [@core.MatchOp::eq(written), @core.MatchOp::eq(bid_json(v + 1L))],
          ),
          ("lt", [@core.MatchOp::lte(written), @core.MatchOp::gt(written)]),
          (
            "in",
            [
              @core.MatchOp::in_([written]),
              @core.MatchOp::gte(bid_json(v + 1L)),
            ],
          ),
        ] {
        let name = "W\{column}\{i}_\{pair.0}"
        entities.push(bid_one_of(name, column, pair.1))
        cases.push((name, column, v))
      }
    }
  }
  let storage = bid_storage(db, entities)
  let wrong : Array[String] = []
  for item in cases {
    let (name, column, v) = item
    for i, r in [v, v + 1L] {
      let value : @driver.SqlValue = if column == "n" {
        Int(r)
      } else {
        bid_decimal(r.to_string())
      }
      let add = async fn() raise Error {
        let _ = bid_create(storage, db, name, [
          ("k", Text(r.to_string())),
          (column, value),
        ])
      }
      add()
      let told = try {
        add()
        "nothing"
      } catch {
        @storage.StorageError::UniqueConstraintViolation(violation_code~, ..) =>
          violation_code.unwrap_or("no code")
        error => raise error
      }
      if told != "CODE_\{i}" {
        wrong.push("\{name} \{r}: \{told}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "the unique constraint that a row violates is the one named (SQLite)" {
  bid_on_sqlite(bid_which_unique)
}

///|
async test "the unique constraint that a row violates is the one named (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_which", async fn(db) { bid_which_unique(db) })
}

///|
/// A database whose index was made from the condition as a `Double` holds it: the migration
/// lists the index, and makes it anew, or leaves everything as it was.
async fn bid_old_index(
  db : &@driver.DatabaseDriver,
  twice~ : Bool,
  unique~ : Bool = true,
) -> Unit raise Error {
  let schema = (more : Array[@core.Property]) => {
    bid_schema([
      @core.Entity::new(
        "Row",
        properties=[
          @core.Property::string("k"),
          @core.Property::int("n"),
          ..more,
        ],
        indexes=[
          @core.IndexSpec::new(
            "one_big",
            ["k"],
            unique~,
            where_clause=Some(
              @core.BoolExp::atom(
                "n",
                @core.MatchOp::eq(bid_json(9007199254740993L)),
              ),
            ),
          ),
        ],
      ),
    ])
  }
  let engine = @migration.MigrationEngine::new()
  let before = @axiom.new_managed_controller(schema([]), db).controller
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  // Nothing is to be changed in what was just made.
  assert_eq(engine.generate_migration_diff(before).changes.length(), 0)
  let index = before
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .managed_indexes()[0]
  let quoted = (name : String) => db.dialect().quote_identifier(name)
  let kind = if unique { "UNIQUE INDEX" } else { "INDEX" }
  let _ = db.execute("DROP INDEX \{quoted(index.physical_name)}", [])
  let _ = db.execute(
    "CREATE \{kind} \{quoted(index.physical_name)} ON \{quoted(index.table_name)} (\"k\") WHERE \"n\" = 9007199254740992",
    [],
  )
  let add = async fn(
    controller : @runtime.Controller,
    k : String,
    n : Int64,
  ) raise Error {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Row", { "k": Text(k), "n": Int(n) })
  }
  add(before, "a", 9007199254740993L)
  if twice {
    add(before, "a", 9007199254740993L)
  }
  let listed = (diff : @migration.MigrationDiff) => {
    diff.changes
    .filter(change => {
      change is Storage(change_type=Changed, data_context=[.. "index:", ..], ..)
    })
    .length()
  }
  // The same declaration, or one with something else to do in batches of its own.
  let added = if twice {
    [@core.Property::int("more", nullable=true, default_value=bid_default(5))]
  } else {
    []
  }
  let after = @axiom.new_managed_controller(schema(added), db).controller
  let migrated = try {
    let diff = engine.generate_migration_diff(after)
    assert_eq(listed(diff), 1)
    let _ = engine.migrate(
      after,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(@migration.approve_migration_diff(diff, [])),
        batch_size=Some(1),
      ),
    )
    true
  } catch {
    error if twice => {
      assert_true(error is @migration.MigrationError::RowsAgainstSchema(..))
      false
    }
    error => raise error
  }
  assert_eq(migrated, !twice)
  if twice {
    // Two rows that the condition writes: the index cannot be made. The old one is there, and
    // the migration has not begun: it was to add a column.
    let there = db.query(
      if db.dialect() is Sqlite {
        "SELECT sql AS made FROM sqlite_master WHERE name = '\{index.physical_name}'"
      } else {
        "SELECT indexdef AS made FROM pg_indexes WHERE indexname = '\{index.physical_name}'"
      },
      [],
    )
    assert_true(
      there is [row] &&
      row.get("made") is Some(Text(made)) &&
      made.contains("9007199254740992"),
    )
    let rows = db.query("SELECT * FROM \{quoted(index.table_name)}", [])
    assert_eq(rows.map(row => row.get("more") is None), [true, true])
    return
  }
  assert_eq(engine.generate_migration_diff(after).changes.length(), 0)
  add(after, "b", 9007199254740992L)
  add(after, "b", 9007199254740992L)
  let refused = try {
    add(after, "a", 9007199254740993L)
    false
  } catch {
    _ => true
  }
  assert_eq(refused, unique)
  // One that is gone is listed as well.
  let _ = db.execute("DROP INDEX \{quoted(index.physical_name)}", [])
  let gone = engine.generate_migration_diff(after).changes
  assert_eq(gone.length(), 1)
  assert_true(gone[0] is Storage(change_type=Added, ..))
}

///|
async test "a migration makes an index anew whose condition is another one (SQLite)" {
  bid_on_sqlite(db => bid_old_index(db, twice=false))
  bid_on_sqlite(db => bid_old_index(db, twice=false, unique=false))
}

///|
async test "a migration makes an index anew whose condition is another one (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_old_index", async fn(db) {
    bid_old_index(db, twice=false)
  })
  @driver.with_isolated_pg_db("bid_old_plain_index", async fn(db) {
    bid_old_index(db, twice=false, unique=false)
  })
}

///|
async test "rows that the condition of an index refuses stop the migration (SQLite)" {
  bid_on_sqlite(db => bid_old_index(db, twice=true))
}

///|
async test "rows that the condition of an index refuses stop the migration (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_two_rows", async fn(db) {
    bid_old_index(db, twice=true)
  })
}

///|
/// Checks of a column `n`, which values pass, and for which the integers of 64 bits do not
/// suffice. Those are refused: PostgreSQL computes with no others.
fn bid_checks() -> Array[
  (String, @core.ScalarExpr, (Int64) -> Bool, (Int64) -> Bool),
] raise Error {
  let n = @core.ScalarExpr::col("n")
  let int = v => @core.ScalarExpr::int(v)
  let zero = int(0L)
  let out : Array[(String, @core.ScalarExpr, (Int64) -> Bool, (Int64) -> Bool)] = []
  let never = (_ : Int64) => false
  for v in bid_values {
    out.push(("n = \{v}", n.eq(int(v)), r => r == v, never))
    out.push(("n <> \{v}", n.ne(int(v)), r => r != v, never))
    out.push(("n > \{v}", n.gt(int(v)), r => r > v, never))
    out.push(("n <= \{v}", n.lte(int(v)), r => r <= v, never))
    if bid_is_short(v) {
      let decimal = @core.ScalarExpr::decimal(@core.DecimalValue::from_int64(v))
      out.push(("n >= decimal \{v}", n.gte(decimal), r => r >= v, never))
    }
  }
  // A float is the integer it is, not the one of its shortest text.
  for f in [9007199254740992L, 1152921504606846976L, 123456789012345680L] {
    let float = @core.ScalarExpr::float(f.to_double())
    out.push(("n = float \{f}", n.eq(float), r => r == f, never))
    out.push(("n > float \{f}", n.gt(float), r => r > f, never))
    out.push(("float \{f} > n", float.gt(n), r => f > r, never))
  }
  let largest = 9223372036854775807L
  let smallest = -9223372036854775808L
  let less = n.sub(int(1L))
  let more = n.add(int(1L))
  let twice = n.mul(int(2L))
  let is_beyond = (r : Int64) => {
    r > 4611686018427387903L || r < -4611686018427387904L
  }
  for
    item in [
      ("n - 1 < 0", less.lt(zero), r => r < 1L, r => r == smallest),
      ("n + 1 > 0", more.gt(zero), r => r > -1L, r => r == largest),
      (
        "n + 1 is not null",
        @core.ScalarExpr::IsNotNull(more),
        _ => true,
        r => r == largest,
      ),
      ("n * 2 > 0", twice.gt(zero), r => r > 0L, is_beyond),
      ("n / -1 < 0", n.div(int(-1L)).lt(zero), r => r > 0L, r => r == smallest),
      (
        "-n < 0",
        @core.ScalarExpr::Neg(n).lt(zero),
        r => r > 0L,
        r => r == smallest,
      ),
      (
        "abs n >= 0",
        @core.ScalarExpr::Abs(n).gte(zero),
        _ => true,
        r => r == smallest,
      ),
      // What need not be computed is not.
      (
        "n < 0 or n - 1 >= 0",
        n.lt(zero).or_(less.gte(zero)),
        r => r != 0L,
        _ => false,
      ),
      (
        "n > 0 and n - 1 >= 0",
        n.gt(zero).and_(less.gte(zero)),
        r => r > 0L,
        _ => false,
      ),
    ] {
    out.push(item)
  }
  out
}

///|
async fn bid_check(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let checks = bid_checks()
  let storage = bid_storage(
    db,
    checks.mapi((i, check) => {
      @core.Entity::new("C\{i}", properties=[@core.Property::int("n")], check_constraints=[
        @core.CheckConstraint::new("c", check.1),
      ])
    }),
  )
  let wrong : Array[String] = []
  for i, check in checks {
    let table = db.dialect().quote_identifier("C\{i}")
    for r in bid_rows() {
      let beyond = (check.3)(r)
      let want = (check.2)(r) && !beyond
      let passes = try {
        let _ = bid_create(storage, db, "C\{i}", [("n", Int(r))])
        "true"
      } catch {
        @storage.StorageError::CheckConstraintViolation(..) => "false"
        error => bid_beyond(error)
      }
      // The constraint of the table alone.
      let kept = try {
        let _ = db.execute(
          "INSERT INTO \{table} (id, n) VALUES (\{db.dialect().placeholder(1)}, \{db.dialect().placeholder(2)})",
          [Text("raw \{r}"), Int(r)],
        )
        "true"
      } catch {
        error => bid_beyond(error)
      }
      // SQLite computes the most of them with floats.
      if passes != want.to_string() || (!beyond && kept != want.to_string()) {
        wrong.push("\{check.0}, \{r}: \{passes}, the table \{kept}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
fn bid_beyond(error : Error) -> String {
  let said = @debug.to_string(error)
  if said.contains("bigint out of range") || said.contains("integer overflow") {
    "beyond"
  } else if said.to_lower().contains("check constraint") {
    "false"
  } else {
    said
  }
}

///|
async test "a check constraint compares with the number it writes (SQLite)" {
  bid_on_sqlite(bid_check)
}

///|
async test "a check constraint compares with the number it writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_check", async fn(db) { bid_check(db) })
}

///|
async fn bid_pages(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let storage = bid_storage(db, [
    @core.Entity::new("Row", properties=[@core.Property::int("n")]),
  ])
  let rows = bid_rows()
  for r in rows {
    let _ = bid_create(storage, db, "Row", [("n", Int(r))])
  }
  rows.sort()
  for descending in [false, true] {
    let want = if descending { rows.rev() } else { rows }
    let seen : Array[Int64] = []
    let mut cursor : String? = None
    for _ in 0..<=rows.length() {
      let page = storage.find_page(
        db,
        "Row",
        order_by=[
          if descending {
            @storage.OrderBy::desc("n")
          } else {
            @storage.OrderBy::asc("n")
          },
        ],
        page=Keyset(limit=1, cursor~),
      )
      for row in page.items {
        guard row.get("n") is Some(Int(n)) else { fail("no integer") }
        seen.push(n)
      }
      cursor = page.next_cursor
      if cursor is None {
        break
      }
    }
    assert_eq(seen, want)
  }
}

///|
async test "pages by an integer leave none out and repeat none (SQLite)" {
  bid_on_sqlite(bid_pages)
}

///|
async test "pages by an integer leave none out and repeat none (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_pages", async fn(db) { bid_pages(db) })
}

///|
/// An interaction for every condition: which rows a read shows, which payload passes, and which
/// rows are locked.
async fn bid_interactions(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let interactions : Array[@core.Interaction] = []
  let decimal = @core.PayloadItem::new(
    "d",
    Scalar(Decimal(precision=18, scale=0)),
  )
  let payload = @core.Payload::new([
    @core.PayloadItem::new("n", Scalar(Int)),
    decimal,
  ])
  let asked : Array[(String, Int64, (Int64, Int64) -> Bool)] = []
  for i, v in bid_values {
    for j, op in bid_ops {
      let name = "\{i}_\{j}"
      let exp = @core.BoolExp::atom("n", (op.1)(bid_json(v)))
      asked.push((name, v, op.2))
      interactions.push(
        @core.Interaction::public(
          name="read_\{name}",
          action=@core.Action::new("read", kind=Get),
          data=Some(
            @core.Data::new(
              "Row",
              policy=Some(@core.DataPolicy::new(match_exp=Some(exp))),
            ),
          ),
        ),
      )
      let on = if bid_is_short(v) {
        @core.BoolExp::and_(
          exp,
          @core.BoolExp::atom("payload.d", (op.1)(bid_json(v))),
        )
      } else {
        exp
      }
      interactions.push(
        @core.Interaction::public(
          name="pay_\{name}",
          action=@core.Action::new("pay_\{name}"),
          payload=Some(payload),
          conditions=Some(
            @core.Conditions::Single(
              @core.Condition::new("c", predicate=Some(on)),
            ),
          ),
        ),
      )
      interactions.push(
        @core.Interaction::public(
          name="lock_\{name}",
          action=@core.Action::new("lock_\{name}"),
          conditions=Some(
            @core.Conditions::Single(
              @core.Condition::new("seen", handler_name=Some("seen")),
            ),
          ),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              MatchLock(record_name="Row", match_exp=exp, attribute_query=["n"]),
            ]),
          ),
        ),
      )
    }
  }
  let schema = bid_schema(
    [@core.Entity::new("Row", properties=[@core.Property::int("n")])],
    interactions~,
  )
  let ctrl = @computations.new_controller(schema, db)
  for item in asked {
    ctrl.register_action("pay_\{item.0}", (_, _) => ())
    ctrl.register_action("lock_\{item.0}", (_, _) => ())
  }
  let locked : Array[String] = []
  ctrl.register_condition("seen", ctx => {
    locked.clear()
    locked.append(ctx.snapshot().get_all("Row").map(row => row.id().unwrap()))
    true
  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let rows = bid_rows()
  for r in rows {
    let _ = writer.create_fact("Row", { "id": Text(r.to_string()), "n": Int(r) })
  }
  let wrong : Array[String] = []
  for item in asked {
    let (name, v, holds) = item
    let want = rows.filter(r => holds(r, v)).map(r => r.to_string())
    want.sort()
    let read = ctrl.dispatch("read_\{name}", @runtime.InteractionContext::new())
    let shown = read.data.map(row => row.id().unwrap())
    shown.sort()
    if shown != want {
      wrong.push("read \{name} \{v}")
    }
    let _ = ctrl.dispatch("lock_\{name}", @runtime.InteractionContext::new())
    locked.sort()
    if locked != want {
      wrong.push("lock \{name} \{v}")
    }
    for r in rows {
      if (r - v).abs() > 1L {
        continue
      }
      let passes = try {
        let _ = ctrl.dispatch(
          "pay_\{name}",
          @runtime.InteractionContext::new(payload={
            "n": Int(r),
            "d": if bid_is_short(r) {
              bid_decimal(r.to_string())
            } else {
              Null
            },
          }),
        )
        true
      } catch {
        @runtime.RuntimeError::AdmissionDenied(..) => false
        error => raise error
      }
      if passes != holds(r, v) && (bid_is_short(r) || !bid_is_short(v)) {
        wrong.push("pay \{name} \{v}: \{r}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "an interaction asks for the integer that its conditions write (SQLite)" {
  bid_on_sqlite(bid_interactions)
}

///|
async test "an interaction asks for the integer that its conditions write (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_interactions", async fn(db) {
    bid_interactions(db)
  })
}

///|
/// The row to lock is named by an integer in the JSON of the payload.
async fn bid_locked_row(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let schema = bid_schema([@core.Entity::new("Row", properties=[])], interactions=[
    @core.Interaction::public(
      name="Ask",
      action=@core.Action::new("ask"),
      payload=Some(
        @core.Payload::new([@core.PayloadItem::new("doc", Scalar(Json))]),
      ),
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new("seen", handler_name=Some("seen")),
        ),
      ),
      admission_snapshot=Some(
        @core.AdmissionSnapshot::new([
          RecordLock(record_name="Row", id_path="payload.doc.id", attribute_query=[
            "id",
          ]),
        ]),
      ),
    ),
  ])
  let ctrl = @computations.new_controller(schema, db)
  ctrl.register_action("Ask", (_, _) => ())
  let locked : Array[String] = []
  ctrl.register_condition("seen", ctx => {
    locked.append(ctx.snapshot().get_all("Row").map(row => row.id().unwrap()))
    true
  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let ids = bid_rows().map(r => r.to_string())
  for id in ids {
    let _ = writer.create_fact("Row", { "id": Text(id) })
  }
  for id in ids {
    let _ = ctrl.dispatch(
      "Ask",
      @runtime.InteractionContext::new(payload={ "doc": Text("{\"id\":\{id}}") }),
    )
  }
  assert_eq(locked, ids)
}

///|
async test "the row that an integer of the payload names is the one locked (SQLite)" {
  bid_on_sqlite(bid_locked_row)
}

///|
async test "the row that an integer of the payload names is the one locked (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_locked", async fn(db) { bid_locked_row(db) })
}

///|
/// The key of a request, and the subject to erase after it, are integers in the JSON of the
/// payload.
async fn bid_request_and_subject(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = bid_schema(
    [
      @core.Entity::new("Row", properties=[
        @core.Property::string("subject"),
        @core.Property::string(
          "note",
          nullable=true,
          sensitivity=Pii(subject_kind="Owner", subject_key_path="subject"),
        ),
      ]),
    ],
    interactions=[
      @core.Interaction::public(
        name="Ask",
        action=@core.Action::new("ask"),
        payload=Some(
          @core.Payload::new([@core.PayloadItem::new("doc", Scalar(Json))]),
        ),
        idempotency=Some(@core.IdempotencySpec::new("payload.doc.id")),
        auto_erase_subject=Some(
          @core.AutoEraseSubjectSpec::new(
            subject_kind="Owner",
            subject_id_path="payload.doc.id",
          ),
        ),
      ),
    ],
  )
  let ctrl = @computations.new_controller(schema, db)
  let mut done = 0
  ctrl.register_action("Ask", (_, _) => done += 1)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let ids = bid_rows().map(r => r.to_string())
  for id in ids {
    let _ = writer.create_fact("Row", {
      "id": Text(id),
      "subject": Text(id),
      "note": Text("n"),
    })
  }
  for i, id in ids {
    let _ = ctrl.dispatch(
      "Ask",
      @runtime.InteractionContext::new(payload={ "doc": Text("{\"id\":\{id}}") }),
    )
    assert_eq((id, done), (id, i + 1))
    let left = ctrl
      .storage(@kernel.Cap::mint())
      .find(db, "Row")
      .filter(row => row.get("note") is Some(Text("n")))
      .map(row => row.id().unwrap())
    let expected = ids[i + 1:].to_owned()
    left.sort()
    expected.sort()
    assert_eq(left, expected)
  }
}

///|
async test "requests and subjects that integers of the payload name are told apart (SQLite)" {
  bid_on_sqlite(bid_request_and_subject)
}

///|
async test "requests and subjects that integers of the payload name are told apart (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_request", async fn(db) {
    bid_request_and_subject(db)
  })
}

///|
/// One key with two integers in the JSON of the payload is two requests, and with one integer the
/// same again. JSON with a secret in it is written anew without it before it is compared.
async fn bid_payload_of_key(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let schema = bid_schema([], interactions=[
    @core.Interaction::public(
      name="Ask",
      action=@core.Action::new("ask"),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new("key", Scalar(String)),
          @core.PayloadItem::new("doc", Scalar(Json)),
          @core.PayloadItem::new("pin", Scalar(String), sensitivity=Secret),
        ]),
      ),
      idempotency=Some(@core.IdempotencySpec::new("payload.key")),
    ),
  ])
  let ctrl = @computations.new_controller(schema, db)
  ctrl.setup()
  let said = async fn(key : String, doc : String) -> String {
    let ctx = @runtime.InteractionContext::new(payload={
      "key": Text(key),
      "doc": Text(doc),
      "pin": Text("1234"),
    })
    try ctrl.dispatch("Ask", ctx) catch {
      @runtime.RuntimeError::Idempotency(code=PayloadMismatch, ..) => "another"
      err => raise err
    } noraise {
      { outcome: Some(Applied), .. } => "applied"
      { outcome: Some(Replayed), .. } => "the same"
      { outcome: None, .. } => "no key"
    }
  }
  let rows = bid_rows()
  for rest in ["", ",\"pin\":\"1234\""] {
    for first in rows {
      let key = "\{first}\{rest}"
      assert_eq((key, said(key, "{\"n\":\{first}\{rest}}")), (key, "applied"))
      for n in rows {
        let expected = if n == first { "the same" } else { "another" }
        assert_eq(
          (key, n, said(key, "{\"n\":\{n}\{rest}}")),
          (key, n, expected),
        )
      }
    }
  }
}

///|
async test "a key with another integer in the payload is another request (SQLite)" {
  bid_on_sqlite(bid_payload_of_key)
}

///|
async test "a key with another integer in the payload is another request (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_payload", async fn(db) {
    bid_payload_of_key(db)
  })
}

///|
/// For each operation a timer, a message, a process that starts and one that settles where it
/// holds.
async fn bid_timers_and_processes(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let wrong : Array[String] = []
  let value = 9007199254740993L
  let rows : Array[Int64] = [
    value - 2L,
    value - 1L,
    value,
    value + 1L,
    -value,
    7L,
    9223372036854775807L,
  ]
  let properties = [@core.Property::int("n"), @core.Property::timestamp("due")]
  let timers : Array[@core.ScheduledTriggerSpec] = []
  let processes : Array[@core.ExternalProcessSpec] = []
  let outboxes : Array[@core.OutboxSpec] = []
  for i, op in bid_ops {
    let on = Some(@core.BoolExp::atom("n", (op.1)(bid_json(value))))
    let fence = name => {
      @core.Property::int(name, default_value=bid_default(Json::number(0.0)))
    }
    properties.push(fence("a\{i}"))
    properties.push(fence("b\{i}"))
    timers.push(
      @core.ScheduledTriggerSpec::new(
        name="t\{i}",
        host_entity="Row",
        due_at_property="due",
        match_exp=on,
        target_interaction=Some("Ring"),
      ),
    )
    outboxes.push(
      @core.OutboxSpec::new(
        name="o\{i}",
        topic="o\{i}",
        source_record="Row",
        match_exp=on,
      ),
    )
    processes.push(
      @core.ExternalProcessSpec::new(
        name="starts\{i}",
        host_entity="Row",
        attempt_fence_property="a\{i}",
        outbox_topic="starts\{i}",
        trigger_match=on,
      ),
    )
    processes.push(
      @core.ExternalProcessSpec::new(
        name="settles\{i}",
        host_entity="Row",
        attempt_fence_property="b\{i}",
        outbox_topic="settles\{i}",
        settle_host_match=on,
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "bid",
      entities=[@core.Entity::new("Row", properties~)],
      interactions=[
        @core.Interaction::internal(
          name="Ring",
          action=@core.Action::new("ring"),
        ),
        @core.Interaction::public(name="Add", action=@core.Action::new("add")),
      ],
      outboxes~,
      scheduled_triggers=timers,
      external_processes=processes,
    ),
  ])
  let managed = @axiom.new_managed_controller(
    schema,
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  managed.setup()
  let ctrl = managed.controller
  ctrl.register_action("Add", async fn(writer, _) {
    for n in rows {
      let _ = writer.create_fact("Row", {
        "id": Text(n.to_string()),
        "n": Int(n),
        "due": Int(5000L),
      })
    }
  })
  let _ = ctrl.dispatch("Add", @runtime.InteractionContext::new())
  let timed = db
    .query(
      "SELECT \"spec_name\", \"record_id\" FROM \"_ScheduledTrigger_\" WHERE \"status\" = 'pending'",
      [],
    )
    .map(row => {
      bid_text(row.get("spec_name")) + " " + bid_text(row.get("record_id"))
    })
  let sent = db
    .query("SELECT \"spec_name\", \"record_id\" FROM \"_Outbox_\"", [])
    .map(row => {
      bid_text(row.get("spec_name")) + " " + bid_text(row.get("record_id"))
    })
  for row in ctrl.storage(@kernel.Cap::mint()).find(db, "Row") {
    guard row.get("n") is Some(Int(n)) else { fail("no n") }
    for i, op in bid_ops {
      let holds = (op.2)(n, value)
      if timed.contains("Text t\{i} Text \{n}") != holds {
        wrong.push("timer: \{n} \{op.0}")
      }
      if sent.contains("Text o\{i} Text \{n}") != holds {
        wrong.push("message: \{n} \{op.0}")
      }
      if (row.get("a\{i}") is Some(Int(1L))) != holds {
        wrong.push("start: \{n} \{op.0}")
      }
      let settled = @async_computations.settle_external_process(
        ctrl,
        "settles\{i}",
        n.to_string(),
        1L,
        Completed(Map([])),
      )
      match settled {
        Applied(..) if holds => ()
        HostConditionUnsatisfied(..) if !holds => ()
        _ => wrong.push("settle: \{n} \{op.0}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "timers, messages and processes ask for the integer that their conditions write (SQLite)" {
  bid_on_sqlite(bid_timers_and_processes)
}

///|
async test "timers, messages and processes ask for the integer that their conditions write (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_timers", async fn(db) {
    bid_timers_and_processes(db)
  })
}

///|
/// The rows that a computation counts, while they are written and when a migration computes it
/// anew: by a column, by JSON in a column, and by a column of the row at the end of a link.
async fn bid_counted(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let value = 9007199254740993L
  let rows = [value - 2L, value - 1L, value, value + 1L, 7L]
  let totals : Array[(String, @core.ComputationSpec, Int64)] = []
  for op in bid_ops {
    let written = (op.1)(bid_json(value))
    let count = rows.filter(r => (op.2)(r, value)).length().to_int64()
    for path in [("Row", "n"), ("Row", "j.n"), ("Link", "target.n")] {
      let (record_name, key) = path
      totals.push(
        (
          "\{record_name} \{key} \{op.0}",
          Count(
            @core.CountSpec::new(
              record_name~,
              match_exp=Some(@core.BoolExp::atom(key, written)),
            ),
          ),
          count,
        ),
      )
    }
  }
  let schema = (version : String) => {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "bid",
        entities=[
          @core.Entity::new("Host", properties=[@core.Property::string("k")]),
          @core.Entity::new("Row", properties=[
            @core.Property::int("n"),
            @core.Property::json("j"),
          ]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Link"),
            source="Host",
            source_property="rows",
            target="Row",
            target_property="hosts",
            cardinality=ManyToMany,
          ),
        ],
        dictionaries=totals.mapi((i, total) => {
          @core.RealDictionary::new(
            "total\{i}",
            Int,
            computation=Some(total.1),
            computation_version=Some(version),
          )
        }),
      ),
    ])
  }
  let wrong : Array[String] = []
  let look = async fn(when : String, ctrl : @runtime.Controller) raise Error {
    for i, total in totals {
      let said = ctrl.get_global_value("total\{i}")
      if !(said is Some(Int(n)) && n == total.2) {
        wrong.push("\{when}: \{total.0}, \{bid_text(said)} for \{total.2}")
      }
    }
  }
  let engine = @migration.MigrationEngine::new()
  let before = @axiom.new_managed_controller(schema("1"), db).controller
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  let writer = before.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact("Host", { "id": Text("h"), "k": Text("k") })
  for n in rows {
    let _ = writer.create_fact("Row", {
      "id": Text("\{n}"),
      "n": Int(n),
      "j": Text("{\"n\":\{n}}"),
    })
    let _ = writer.create_relation("Link", "h", "\{n}")
  }
  look("written", before)
  let after = @axiom.new_managed_controller(schema("2"), db).controller
  let diff = engine.generate_migration_diff(after)
  let decisions : Array[@migration.MigrationDecision] = diff.required_decisions.map(needed => {
      match needed {
        Computation(id~, data_context~, reason~, ..) =>
          Computation(id~, data_context~, decision=Changed, reason~)
        other => fail(@debug.to_string(other))
      }
    },
  )
  let _ = engine.migrate(
    after,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, decisions)),
    ),
  )
  look("computed anew", after)
  assert_eq(wrong, [])
}

///|
async test "a computation counts the rows of the integer that its condition writes (SQLite)" {
  bid_on_sqlite(bid_counted)
}

///|
async test "a computation counts the rows of the integer that its condition writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_counted", async fn(db) { bid_counted(db) })
}

///|
/// The conditions of a state machine: where a row begins, which event moves it, and which row
/// is moved.
async fn bid_states(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let value = 9007199254740993L
  let rows = [value - 2L, value - 1L, value, value + 1L, 7L]
  let entities = [
    @core.Entity::new("Go", properties=[
      @core.Property::string("host"),
      @core.Property::int("n"),
      @core.Property::json("j"),
    ]),
  ]
  let machines : Array[@core.ComputationBinding] = []
  for i, op in bid_ops {
    for key in ["n", "j.n"] {
      let on = @core.BoolExp::atom(key, (op.1)(bid_json(value)))
      for kind in ["begins", "event", "host"] {
        let name = "\{kind}_\{i}_\{key.length()}"
        entities.push(
          @core.Entity::new(name, properties=[
            @core.Property::string("state"),
            @core.Property::int("n"),
            @core.Property::json("j"),
          ]),
        )
        machines.push(
          @core.ComputationBinding::new(
            target=Property(record=name, property="state"),
            spec=RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="state",
                states=[
                  @core.StateNodeSpec::new("no"),
                  @core.StateNodeSpec::new("yes"),
                  @core.StateNodeSpec::new("over"),
                ],
                initial_state="no",
                initial_state_rules=if kind == "begins" {
                  [(on, "yes")]
                } else {
                  []
                },
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="no",
                    next=if kind == "begins" { "over" } else { "yes" },
                    trigger_record="Go",
                    target_id_path="host",
                    trigger_match=match kind {
                      "event" => Some(on)
                      "begins" => Some(@core.BoolExp::False)
                      _ => None
                    },
                    host_match=if kind == "host" { Some(on) } else { None },
                  ),
                ],
              ),
            ),
          ),
        )
      }
    }
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("bid", entities~, computation_bindings=machines),
  ])
  let ctrl = @computations.new_controller(schema, db)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let names = entities.filter(e => e.name != "Go").map(e => e.name)
  let states = async fn() raise Error {
    let out : Map[String, @driver.SqlValue?] = Map([])
    for name in names {
      for row in ctrl.find_records(name) {
        out["\{name} \{row.id().unwrap()}"] = row.get("state")
      }
    }
    out
  }
  for n in rows {
    let fields : Map[String, @driver.SqlValue] = {
      "id": Text("\{n}"),
      "n": Int(n),
      "j": Text("{\"n\":\{n}}"),
    }
    for name in names {
      let _ = writer.create_fact(name, fields.copy())
    }
  }
  let begun = states()
  for n in rows {
    let _ = writer.create_fact("Go", {
      "host": Text("\{n}"),
      "n": Int(n),
      "j": Text("{\"n\":\{n}}"),
    })
  }
  let moved = states()
  let wrong : Array[String] = []
  for i, op in bid_ops {
    for n in rows {
      let want = if (op.2)(n, value) { "Text yes" } else { "Text no" }
      for key in ["n", "j.n"] {
        for kind in ["begins", "event", "host"] {
          let row = "\{kind}_\{i}_\{key.length()} \{n}"
          let state = (if kind == "begins" { begun } else { moved }).get(row)
          if bid_text(state.unwrap_or(None)) != want {
            wrong.push("\{kind} by \{key}: \{n} \{op.0}")
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a state machine asks for the integer that its conditions write (SQLite)" {
  bid_on_sqlite(bid_states)
}

///|
async test "a state machine asks for the integer that its conditions write (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_states", async fn(db) { bid_states(db) })
}

///|
/// What a computation gives where there is nothing to compute from: a column whose pointer
/// leads nowhere, on a row that is made and on one that a migration fills.
async fn bid_nothing_there(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let columns : Array[(@core.Property, Json, String)] = []
  for i, v in bid_values {
    columns.push(
      (@core.Property::int("int_\{i}", nullable=true), bid_json(v), "Int \{v}"),
    )
    columns.push(
      (
        @core.Property::string("text_\{i}", nullable=true),
        bid_json(v),
        "Text \{v}",
      ),
    )
    columns.push(
      (
        @core.Property::json("json_\{i}", nullable=true),
        bid_json(v),
        "Text \{v}",
      ),
    )
    columns.push(
      (
        @core.Property::custom(
          "custom_\{i}",
          @core.CustomPropertyTypeDesc::new(
            "bid_counter",
            sqlite_type="INTEGER",
            postgres_type="BIGINT",
          ),
          nullable=true,
        ),
        bid_json(v),
        "Int \{v}",
      ),
    )
  }
  columns.push(
    (
      @core.Property::json("json_inside", nullable=true),
      { "n": bid_json(9007199254740993L) },
      "Text {\"n\":9007199254740993}",
    ),
  )
  columns.push(
    (
      @core.Property::decimal("d", precision=18, scale=2, nullable=true),
      Json::number(1234567890123456.8, repr=bid_default_decimal),
      "Decimal \{bid_default_decimal}",
    ),
  )
  // A migration fills columns of these kinds with one statement, a row with any other in turn.
  let hosts = [
    ("Host", columns),
    (
      "Together",
      columns.filter(c => {
        !c.0.name.has_prefix("text_") && !c.0.name.has_prefix("custom_")
      }),
    ),
  ]
  let schema = (version : String) => {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "bid",
        entities=[
          @core.Entity::new("From", properties=columns.map(c => c.0)),
          ..hosts.map(host => {
            @core.Entity::new(
              host.0,
              properties=[
                @core.Property::string("from", nullable=true),
                ..host.1.map(c => c.0),
              ],
            )
          }),
        ],
        computation_bindings=hosts.map(host => {
          @core.ComputationBinding::new(
            target=Properties(
              record=host.0,
              properties=ReadOnlyArray::from_array(host.1.map(c => c.0.name)),
            ),
            version=Some(version),
            spec=Lookup(
              @core.LookupSpec::new(
                pointer_property="from",
                target_entity="From",
                projections=host.1.map(c => {
                  @core.LookupProjectionField::new(
                    host_property=c.0.name,
                    target_property=c.0.name,
                    default_value=Some(c.1),
                  )
                }),
              ),
            ),
          )
        }),
      ),
    ])
  }
  let wrong : Array[String] = []
  let look = async fn(when : String, ctrl : @runtime.Controller) raise Error {
    for host in hosts {
      let row = ctrl.find_one(host.0, All).unwrap()
      for column in host.1 {
        // PostgreSQL writes a space into its JSON.
        let said = bid_text(row.get(column.0.name)).replace_all(
          old="\": ",
          new="\":",
        )
        if said != column.2 {
          wrong.push(
            "\{when}: \{host.0}.\{column.0.name}, \{said} for \{column.2}",
          )
        }
      }
    }
  }
  let engine = @migration.MigrationEngine::new()
  let before = @axiom.new_managed_controller(schema("1"), db).controller
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  let writer = before.test_writer(@test_support.TestCap::mint())
  for host in hosts {
    let _ = writer.create_fact(host.0, { "id": Text("h") })
  }
  look("written", before)
  let after = @axiom.new_managed_controller(schema("2"), db).controller
  let diff = engine.generate_migration_diff(after)
  let decisions : Array[@migration.MigrationDecision] = diff.required_decisions.map(needed => {
      match needed {
        Computation(id~, data_context~, reason~, ..) =>
          Computation(id~, data_context~, decision=Changed, reason~)
        other => fail(@debug.to_string(other))
      }
    },
  )
  let _ = engine.migrate(
    after,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, decisions)),
    ),
  )
  look("computed anew", after)
  assert_eq(wrong, [])
}

///|
async test "a computation with nothing to compute from gives the number that is written (SQLite)" {
  bid_on_sqlite(bid_nothing_there)
}

///|
async test "a computation with nothing to compute from gives the number that is written (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_nothing", async fn(db) {
    bid_nothing_there(db)
  })
}

///|
/// A message is sent for a row by an integer inside its JSON.
async fn bid_inside_json(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let value = 9007199254740993L
  let rows = [value - 2L, value - 1L, value, value + 1L, 7L]
  let outboxes : Array[@core.OutboxSpec] = []
  for i, op in bid_ops {
    let written = (op.1)(bid_json(value))
    outboxes.push(
      @core.OutboxSpec::new(
        name="o\{i}",
        topic="o\{i}",
        source_record="Row",
        match_exp=Some(@core.BoolExp::atom("j.n", written)),
      ),
    )
  }
  let managed = @axiom.new_managed_controller(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "bid",
        entities=[
          @core.Entity::new("Row", properties=[@core.Property::json("j")]),
        ],
        interactions=[
          @core.Interaction::public(name="Add", action=@core.Action::new("add")),
        ],
        outboxes~,
      ),
    ]),
    db,
  )
  managed.setup()
  let ctrl = managed.controller
  ctrl.register_action("Add", async fn(writer, _) {
    for n in rows {
      let _ = writer.create_fact("Row", {
        "id": Text("\{n}"),
        "j": Text("{\"n\":\{n}}"),
      })
    }
  })
  let _ = ctrl.dispatch("Add", @runtime.InteractionContext::new())
  let sent = db
    .query("SELECT \"spec_name\", \"record_id\" FROM \"_Outbox_\"", [])
    .map(row => {
      bid_text(row.get("spec_name")) + " " + bid_text(row.get("record_id"))
    })
  let wrong : Array[String] = []
  for i, op in bid_ops {
    for n in rows {
      if sent.contains("Text o\{i} Text \{n}") != (op.2)(n, value) {
        wrong.push("message: \{n} \{op.0}")
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a message is sent for the integer inside JSON that its condition writes (SQLite)" {
  bid_on_sqlite(bid_inside_json)
}

///|
async test "a message is sent for the integer inside JSON that its condition writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_inside_json", async fn(db) {
    bid_inside_json(db)
  })
}

///|
/// A dictionary gives its default where no row is left for the computation that is bound to it.
async fn bid_dictionary_of_none(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let value = 9007199254740993L
  let whole = bid_json(value)
  let decimal = Json::number(1234567890123456.78, repr=bid_default_decimal)
  let kinds : Array[
    (@core.Property, @core.ScalarType, Json, @driver.SqlValue, String),
  ] = [
    (@core.Property::int("int"), Int, whole, Int(5L), "Int \{value}"),
    (
      @core.Property::timestamp("time"),
      Timestamp,
      whole,
      Int(5L),
      "Int \{value}",
    ),
    (@core.Property::string("text"), String, whole, Text("5"), "Text \{value}"),
    (@core.Property::json("json"), Json, whole, Text("5"), "Text \{value}"),
    (
      @core.Property::decimal("decimal", precision=18, scale=2),
      Decimal(precision=18, scale=2),
      decimal,
      Decimal(@core.DecimalValue::from_int64(5L)),
      "Decimal \{bid_default_decimal}",
    ),
  ]
  let managed = @axiom.new_managed_controller(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "bid",
        entities=[
          @core.Entity::new("Row", properties=kinds.map(kind => kind.0)),
        ],
        dictionaries=kinds.map(kind => {
          @core.RealDictionary::new(
            "most_\{kind.0.name}",
            kind.1,
            default_value=bid_default(kind.2),
          )
        }),
        computation_bindings=kinds.map(kind => {
          @core.ComputationBinding::new(
            target=Global("most_\{kind.0.name}"),
            spec=Max(
              @core.MaxSpec::new(record_name="Row", value_field=kind.0.name),
            ),
          )
        }),
      ),
    ]),
    db,
  )
  managed.setup()
  let ctrl = managed.controller
  let wrong : Array[String] = []
  let look = async fn(when : String) raise Error {
    for kind in kinds {
      let said = bid_text(ctrl.get_global_value("most_\{kind.0.name}"))
      if said != kind.4 {
        wrong.push("\{when}: \{kind.0.name}, \{said} for \{kind.4}")
      }
    }
  }
  look("at first")
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let row : Map[String, @driver.SqlValue] = { "id": Text("r") }
  for kind in kinds {
    row[kind.0.name] = kind.3
  }
  let _ = writer.create_fact("Row", row)
  assert_eq(bid_text(ctrl.get_global_value("most_int")), "Int 5")
  let _ = writer.delete_fact("Row", @storage.MatchExp::Eq("id", Text("r")))
  look("with the row gone")
  assert_eq(wrong, [])
}

///|
async test "a dictionary with no row to compute from gives the number that its default writes (SQLite)" {
  bid_on_sqlite(bid_dictionary_of_none)
}

///|
async test "a dictionary with no row to compute from gives the number that its default writes (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_dictionary", async fn(db) {
    bid_dictionary_of_none(db)
  })
}

///|
/// A unique constraint, two indexes and a check for each of `written`, on a column of floats.
fn bid_number_entity(
  written : Array[Double],
  more : Array[@core.Property],
) -> @core.Entity {
  let constraints : Array[@core.UniqueConstraint] = []
  let indexes : Array[@core.IndexSpec] = []
  let checks : Array[@core.CheckConstraint] = []
  for i, number in written {
    let json = Json::number(number)
    let f = @core.ScalarExpr::col("f")
    let literal = @core.ScalarExpr::float(number)
    constraints.push(
      @core.UniqueConstraint::new(
        "one_\{i}",
        ["k"],
        where_clause=Some(@core.BoolExp::atom("f", @core.MatchOp::eq(json))),
      ),
    )
    indexes.push(
      @core.IndexSpec::new(
        "some_\{i}",
        ["k"],
        where_clause=Some(@core.BoolExp::atom("f", @core.MatchOp::lt(json))),
      ),
    )
    indexes.push(
      @core.IndexSpec::new(
        "either_\{i}",
        ["k"],
        where_clause=Some(
          @core.BoolExp::atom("f", @core.MatchOp::in_([json, 1.5])),
        ),
      ),
    )
    checks.push(
      @core.CheckConstraint::new("not_\{i}", f.ne(literal).or_(f.gt(literal))),
    )
  }
  @core.Entity::new(
    "Row",
    properties=[
      @core.Property::string("k"),
      @core.Property::float("f", nullable=true),
      ..more,
    ],
    constraints~,
    indexes~,
    check_constraints=checks,
  )
}

///|
/// PostgreSQL gives `1e25` back as `10000000000000000000000000`: the number is the same.
async fn bid_number_there(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let written = [
    1.0e25, -1.0e25, 1.0e-7, -1.5e-7, 1.0e300, 2.5e-300, 0.1, -3.0, 0.0,
  ]
  let schema = (more : Array[@core.Property]) => {
    bid_schema([bid_number_entity(written, more)])
  }
  let engine = @migration.MigrationEngine::new()
  let before = @axiom.new_managed_controller(schema([]), db).controller
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  let listed = (diff : @migration.MigrationDiff) => {
    diff.changes.map(change => {
      match change {
        Storage(data_context~, ..) | Property(data_context~, ..) => data_context
        other => @debug.to_string(other)
      }
    })
  }
  assert_eq(listed(engine.generate_migration_diff(before)), [])
  // Something else to do, after which what is there is compared with what is declared.
  let after = @axiom.new_managed_controller(
      schema([@core.Property::int("more", nullable=true)]),
      db,
    ).controller
  let diff = engine.generate_migration_diff(after)
  assert_eq(listed(diff), ["Row.more", "property:Row.more"])
  let _ = engine.migrate(
    after,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, [])),
    ),
  )
  assert_eq(listed(engine.generate_migration_diff(after)), [])
}

///|
async test "what was just made with a number is not listed as changed (SQLite)" {
  bid_on_sqlite(bid_number_there)
}

///|
async test "what was just made with a number is not listed as changed (PostgreSQL)" {
  @driver.with_isolated_pg_db("bid_there", async fn(db) { bid_number_there(db) })
}
