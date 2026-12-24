// `ERStorage::upsert_by_key_in_tx` with `insert_only_fields`: the values are
// part of the row when the call inserts it, and never part of the update of a
// row that already exists under the natural key.

///|
fn uiof_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn uiof_int(i : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(i)
}

///|
fn uiof_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("uiof_mod", entities=[
      @core.Entity::new(
        "Slot",
        properties=[
          @core.Property::string("code"),
          @core.Property::string("title"),
          @core.Property::string("status"),
          @core.Property::int("version"),
          @core.Property::int("stamp"),
          @core.Property::string("note", nullable=true),
        ],
        constraints=[@core.UniqueConstraint::new("uq_uiof_slot_code", ["code"])],
      ),
    ]),
  ])
}

///|
/// Renders `code:title:status:version:stamp:note` of a record.
fn uiof_row(r : @storage.Record) -> String {
  let show = fn(k : String) {
    match r.get(k) {
      None | Some(@driver.SqlValue::Null) => "NULL"
      Some(@driver.SqlValue::Text(s)) => s
      Some(@driver.SqlValue::Int(i)) => i.to_string()
      Some(_) => "<other>"
    }
  }
  [
    show("code"),
    show("title"),
    show("status"),
    show("version"),
    show("stamp"),
    show("note"),
  ].join(":")
}

///|
fn uiof_outcome(o : @storage.UpsertOutcome) -> String {
  match o {
    @storage.UpsertOutcome::Inserted(r) => "Inserted(" + uiof_row(r) + ")"
    @storage.UpsertOutcome::Updated(r) => "Updated(" + uiof_row(r) + ")"
    @storage.UpsertOutcome::Unchanged(r) => "Unchanged(" + uiof_row(r) + ")"
  }
}

///|
fn uiof_kind(k : @core.MutationEventKind) -> String {
  match k {
    @core.MutationEventKind::Create => "Create"
    @core.MutationEventKind::Update => "Update"
    @core.MutationEventKind::Delete => "Delete"
    @core.MutationEventKind::Any => "Any"
  }
}

///|
/// Renders the events as `Kind[changed keys](row)`.
fn uiof_events(events : Array[@storage.RecordMutationEvent]) -> String {
  events
  .map(fn(e) {
    let keys = e.changed_keys.copy()
    keys.sort()
    uiof_kind(e.kind) +
    "[" +
    keys.join(",") +
    "](" +
    (match e.record {
      Some(r) => uiof_row(r)
      None => "<no record>"
    }) +
    ")"
  })
  .join(";")
}

///|
async fn uiof_run(drv : &@driver.DatabaseDriver) -> Unit {
  let storage = @storage.ERStorage::new(uiof_schema(), drv.dialect())
  storage.setup(drv)
  // The values an insert-time resolution would add for a new row.
  let insert_only = fn(stamp : Int64) -> Map[String, @driver.SqlValue] {
    Map([
      ("status", uiof_text("open")),
      ("version", uiof_int(0L)),
      ("stamp", uiof_int(stamp)),
    ])
  }
  let upsert = async fn(
    fields : Map[String, @driver.SqlValue],
    insert_only_fields : Map[String, @driver.SqlValue],
  ) -> (String, String) {
    let events : Array[@storage.RecordMutationEvent] = []
    let out = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      storage.upsert_by_key_in_tx(
        @kernel.Cap::mint(),
        tx,
        "Slot",
        ["code"],
        fields,
        events,
        insert_only_fields~,
      )
    }) catch {
      err => fail("upsert_by_key_in_tx raised: " + err.to_string())
    }
    (uiof_outcome(out), uiof_events(events))
  }
  let stored = async fn(code : String) -> String {
    match
      storage.find_one(
        drv,
        "Slot",
        @storage.MatchExp::Eq("code", uiof_text(code)),
      ) {
      Some(r) => uiof_row(r)
      None => "<missing>"
    }
  }

  // Insert: the insert-only values are part of the inserted row and of its
  // `Create` event.
  let (o1, e1) = upsert(
    Map([("code", uiof_text("a")), ("title", uiof_text("first"))]),
    insert_only(1000L),
  )
  assert_eq(o1, "Inserted(a:first:open:0:1000:NULL)")
  assert_eq(
    e1, "Create[id,code,stamp,title,status,version](a:first:open:0:1000:NULL)",
  )

  // The existing row moves on, as a state machine would move it.
  let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
    storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      "Slot",
      @storage.MatchExp::Eq("code", uiof_text("a")),
      Map([("status", uiof_text("closed")), ("version", uiof_int(1L))]),
      [],
    )
  })
  assert_eq(stored("a"), "a:first:closed:1:1000:NULL")

  // Conflict: the caller's keys are updated; the clock column, the state and
  // the version keep their values.
  let (o2, e2) = upsert(
    Map([("code", uiof_text("a")), ("title", uiof_text("second"))]),
    insert_only(2000L),
  )
  assert_eq(o2, "Updated(a:second:closed:1:1000:NULL)")
  assert_eq(e2, "Update[title](a:second:closed:1:1000:NULL)")
  assert_eq(stored("a"), "a:second:closed:1:1000:NULL")

  // Conflict with no difference in the caller's keys: no write, no event,
  // although the insert-only values differ from the stored ones.
  let (o3, e3) = upsert(
    Map([("code", uiof_text("a")), ("title", uiof_text("second"))]),
    insert_only(3000L),
  )
  assert_eq(o3, "Unchanged(a:second:closed:1:1000:NULL)")
  assert_eq(e3, "")

  // A key present in both maps: the insert-only value is inserted, and on
  // conflict the caller's explicit value is the one compared and written.
  let (o4, _) = upsert(
    Map([
      ("code", uiof_text("b")),
      ("title", uiof_text("t")),
      ("note", @driver.SqlValue::Null),
    ]),
    Map([
      ("status", uiof_text("open")),
      ("version", uiof_int(0L)),
      ("stamp", uiof_int(1000L)),
      ("note", uiof_text("initial")),
    ]),
  )
  assert_eq(o4, "Inserted(b:t:open:0:1000:initial)")
  let (o5, e5) = upsert(
    Map([("code", uiof_text("b")), ("note", @driver.SqlValue::Null)]),
    Map([("note", uiof_text("initial"))]),
  )
  assert_eq(o5, "Updated(b:t:open:0:1000:NULL)")
  assert_eq(e5, "Update[note](b:t:open:0:1000:NULL)")
  let (o6, e6) = upsert(
    Map([("code", uiof_text("b")), ("note", @driver.SqlValue::Null)]),
    Map([("note", uiof_text("initial"))]),
  )
  assert_eq(o6, "Unchanged(b:t:open:0:1000:NULL)")
  assert_eq(e6, "")
  assert_eq(stored("b"), "b:t:open:0:1000:NULL")

  // Without insert-only values the call behaves as before.
  let (o7, _) = upsert(
    Map([
      ("code", uiof_text("c")),
      ("title", uiof_text("plain")),
      ("status", uiof_text("open")),
      ("version", uiof_int(0L)),
      ("stamp", uiof_int(5L)),
    ]),
    Map([]),
  )
  assert_eq(o7, "Inserted(c:plain:open:0:5:NULL)")
}

///|
async test "upsert_by_key_in_tx insert-only fields: inserted, never written on conflict (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  uiof_run(drv)
  drv.close()
}

///|
async test "upsert_by_key_in_tx insert-only fields: inserted, never written on conflict (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("uiof", async fn(pg) {
    uiof_run(pg)
  })
}
