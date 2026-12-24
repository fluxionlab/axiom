// Clock-resolved column defaults (`DefaultValueSpec::NowMs`) of the row-insert
// entry on the forms that can meet an existing row: the natural-key upsert and
// the natural-key ensure. The resolved clock value is insert-only: a row that
// already exists keeps its clock column. The entry never mutates the caller's
// fields.

///|
fn ricd_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn ricd_schema() -> @core.Schema raise @core.SchemaError {
  let slot = @core.Entity::new(
    "ClockSlot",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("title"),
      @core.Property::int(
        "stamped_at",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("uq_ricd_slot_code", ["code"])],
  )
  @core.Schema::compile([@core.SchemaModule::new("ricd_mod", entities=[slot])])
}

///|
fn ricd_row(r : @storage.Record) -> String {
  let show = fn(k : String) {
    match r.get(k) {
      None | Some(@driver.SqlValue::Null) => "NULL"
      Some(@driver.SqlValue::Text(s)) => s
      Some(@driver.SqlValue::Int(i)) => i.to_string()
      Some(_) => "<other>"
    }
  }
  [show("code"), show("title"), show("stamped_at")].join(":")
}

///|
fn ricd_outcome(o : @storage.UpsertOutcome) -> String {
  match o {
    @storage.UpsertOutcome::Inserted(r) => "Inserted(" + ricd_row(r) + ")"
    @storage.UpsertOutcome::Updated(r) => "Updated(" + ricd_row(r) + ")"
    @storage.UpsertOutcome::Unchanged(r) => "Unchanged(" + ricd_row(r) + ")"
  }
}

///|
async fn ricd_run(drv : &@driver.DatabaseDriver) -> Unit {
  let storage = @storage.ERStorage::new(ricd_schema(), drv.dialect())
  storage.setup(drv)
  let upsert = async fn(
    code : String,
    fields : Map[String, @driver.SqlValue],
    now_ms : Int64,
  ) -> String {
    @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      fields.set("code", ricd_text(code))
      let before = fields.copy()
      let out = upsert_entity_row_by_key_in_tx(
        storage,
        tx,
        "ClockSlot",
        ["code"],
        fields,
        [],
        now_ms,
      )
      // The caller's fields are not mutated by the entry.
      assert_eq(fields, before)
      ricd_outcome(out)
    })
  }
  let ensure = async fn(code : String, now_ms : Int64) -> String {
    @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      let fields : Map[String, @driver.SqlValue] = Map([
        ("code", ricd_text(code)),
      ])
      let (rec, created) = ensure_entity_row_by_key_in_tx(
        storage,
        tx,
        "ClockSlot",
        ["code"],
        fields,
        [],
        now_ms,
      )
      assert_eq(fields.contains("stamped_at"), false)
      (if created { "Created(" } else { "Existing(" }) + ricd_row(rec) + ")"
    })
  }
  // A new key is inserted with the clock value of the write.
  assert_eq(
    upsert("a", Map([("title", ricd_text("first"))]), 1_000L),
    "Inserted(a:first:1000)",
  )
  // On the existing key only the caller's fields are written; the clock column
  // keeps the value of the insert.
  assert_eq(
    upsert("a", Map([("title", ricd_text("second"))]), 2_000L),
    "Updated(a:second:1000)",
  )
  assert_eq(
    upsert("a", Map([("title", ricd_text("second"))]), 3_000L),
    "Unchanged(a:second:1000)",
  )
  // A clock column the caller supplies is the caller's field: it is written on
  // insert and on the existing key alike, explicit `Null` included.
  assert_eq(
    upsert(
      "b",
      Map([
        ("title", ricd_text("given")),
        ("stamped_at", @driver.SqlValue::Int(42L)),
      ]),
      4_000L,
    ),
    "Inserted(b:given:42)",
  )
  assert_eq(
    upsert(
      "b",
      Map([
        ("title", ricd_text("given")),
        ("stamped_at", @driver.SqlValue::Null),
      ]),
      5_000L,
    ),
    "Updated(b:given:NULL)",
  )
  // The natural-key ensure inserts a new key with the clock value and returns
  // an existing key unchanged.
  assert_eq(ensure("c", 6_000L), "Created(c:NULL:6000)")
  assert_eq(ensure("c", 7_000L), "Existing(c:NULL:6000)")
  assert_eq(ensure("a", 8_000L), "Existing(a:second:1000)")
}

///|
async test "row-insert entry: clock default is insert-only on natural-key upsert and ensure (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ricd_run(drv)
  drv.close()
}

///|
async test "row-insert entry: clock default is insert-only on natural-key upsert and ensure (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("ricd", async fn(pg) {
    ricd_run(pg)
  })
}
