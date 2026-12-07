///|
async test "ERStorage creates tables, executes CRUD with MatchExp, and emits mutation snapshots" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int("likes", nullable=true),
    @core.Property::string("author"),
  ])
  let schema = @core.Schema::new(entities=[post])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let events : Array[@storage.RecordMutationEvent] = []
  let created = @driver.with_transaction(driver, async fn(tx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("title", @driver.SqlValue::Text("Hello Axiom"))
    data.set("likes", @driver.SqlValue::Int(5L))
    data.set("author", @driver.SqlValue::Text("alice"))
    storage.create_in_tx(tx, "Post", data, events)
  })
  assert_eq(created.get("title"), Some(@driver.SqlValue::Text("Hello Axiom")))
  assert_eq(events.length(), 1)
  assert_eq(events[0].kind, @core.MutationEventKind::Create)
  assert_eq(events[0].record_name, "Post")
  assert_eq(events[0].old_record, None)

  let found = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::And(
      @storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
      @storage.MatchExp::Gte("likes", @driver.SqlValue::Int(5L)),
    ),
    query=@storage.AttributeQuery::Fields(["id", "title"]),
  )
  assert_eq(found.length(), 1)
  assert_eq(found[0].get("title"), Some(@driver.SqlValue::Text("Hello Axiom")))
  assert_eq(found[0].get("author"), None)

  let updated = @driver.with_transaction(driver, async fn(tx) {
    let patch : Map[String, @driver.SqlValue] = Map([])
    patch.set("title", @driver.SqlValue::Text("Updated Axiom"))
    storage.update_in_tx(
      tx,
      "Post",
      @storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
      patch,
      events,
    )
  })
  assert_eq(updated.length(), 1)
  assert_eq(events.length(), 2)
  assert_eq(events[1].kind, @core.MutationEventKind::Update)
  assert_eq(events[1].changed_keys, ["title"])
  assert_eq(
    events[1].old_record.bind(fn(r) { r.get("title") }),
    Some(@driver.SqlValue::Text("Hello Axiom")),
  )
  assert_eq(
    events[1].record.bind(fn(r) { r.get("title") }),
    Some(@driver.SqlValue::Text("Updated Axiom")),
  )

  let deleted = @driver.with_transaction(driver, async fn(tx) {
    storage.delete_in_tx(
      tx,
      "Post",
      @storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
      events,
    )
  })
  assert_eq(deleted.length(), 1)
  assert_eq(events.length(), 3)
  assert_eq(events[2].kind, @core.MutationEventKind::Delete)
  assert_eq(events[2].record, None)
  assert_eq(
    storage.find_one(
      driver,
      "Post",
      @storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
    ),
    None,
  )
  driver.close()
}

///|
async test "ERStorage rejects unknown entity and unknown property" {
  let schema = @core.Schema::new(entities=[
    @core.Entity::new("User", properties=[@core.Property::string("name")]),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let mut saw_unknown_entity = false
  try {
    let _ = storage.find(driver, "Ghost")
  } catch {
    @storage.StorageError::UnknownEntity(name) =>
      saw_unknown_entity = name == "Ghost"
    _ => ()
  }
  assert_true(saw_unknown_entity)

  let mut saw_unknown_prop = false
  try {
    let _ = storage.find(
      driver,
      "User",
      match_exp=@storage.MatchExp::Eq("nope", @driver.SqlValue::Int(1L)),
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_unknown_prop = entity == "User" && property == "nope"
    _ => ()
  }
  assert_true(saw_unknown_prop)
  driver.close()
}
