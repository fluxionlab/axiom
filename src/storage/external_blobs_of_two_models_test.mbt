///|
/// A model whose `Doc` has the text `first` outside the database, and `second` too if `newer`.
fn two_models_storage(
  store : @storage.InMemoryBlobStore,
  dialect : @driver.Dialect,
  newer : Bool,
) -> @storage.ERStorage raise Error {
  let kept = (name : String) => {
    @core.Property::string(
      name,
      nullable=true,
      storage_mode=ExternalBlobRef(max_inline_bytes=8),
    )
  }
  let properties = if newer {
    [kept("first"), kept("second")]
  } else {
    [kept("first")]
  }
  @storage.ERStorage::with_blob_store(
    @core.Schema::new(entities=[@core.Entity::new("Doc", properties~)]),
    dialect,
    store,
  )
}

///|
async fn two_models_run(driver : &@driver.DatabaseDriver) -> String raise Error {
  let store = @storage.InMemoryBlobStore::new()
  let older = two_models_storage(store, driver.dialect(), false)
  let newer = two_models_storage(store, driver.dialect(), true)
  newer.setup(driver)
  let cap = @kernel.Cap::mint()
  let at = @storage.MatchExp::Eq("id", Text("d"))
  let set = async fn(storage : @storage.ERStorage, patch) {
    ignore(
      storage.update(
        cap,
        driver,
        "Doc",
        at,
        patch,
        [],
        old_record_policy=PlanDriven,
      ),
    )
  }
  ignore(
    newer.create(
      cap,
      driver,
      "Doc",
      Map([("id", Text("d")), ("first", Text("a text that is long"))]),
      [],
    ),
  )
  let row = newer.find_one(driver, "Doc", at).unwrap()
  set(newer, Map([("second", row.get("first").unwrap())]))
  let seen : Array[String] = []
  let mut now_ms = 1000L
  let look = async fn(what : String) {
    for _ in 0..<3 {
      ignore(
        older.maintain_external_blobs(cap, driver, now_ms, 100, (_, _) => []),
      )
      now_ms += 10_000_000L
    }
    let rows = driver.query("SELECT * FROM \"_ExternalBlob_\"", [])
    let with_content = rows.filter(row => {
      !(row.get("content") is (None | Some(Null)))
    })
    seen.push(
      "\{what}: \{store.len()} in the store, \{rows.length()} noted, \{with_content.length()} still in the database",
    )
  }
  look("copied")
  set(older, Map([("first", Text("short"))]))
  look("the older one lets go")
  set(newer, Map([("second", Text("short"))]))
  look("the newer one lets go")
  seen.join("\n")
}

///|
/// While a new version of an application is rolled out, processes of two models work on one
/// database. That of the older one does not know the column that the newer one refers from.
async test "external contents: a process of an older model leaves what only a newer one declares" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let on_sqlite = two_models_run(sqlite)
  @driver.DatabaseDriver::close(sqlite)
  let wanted =
    #|copied: 1 in the store, 1 noted, 0 still in the database
    #|the older one lets go: 1 in the store, 1 noted, 0 still in the database
    #|the newer one lets go: 0 in the store, 0 noted, 0 still in the database
  assert_eq(on_sqlite, wanted)
  @driver.with_isolated_pg_db("blobs_two_models", async fn(pg) {
    assert_eq(two_models_run(pg), wanted)
  })
}

///|
/// A queue is noted by every setup of a process. That writes a row the first time, and again only if
/// the version of the process knows other statuses that end an entry.
async test "a queue is noted once, and again when its statuses are others" {
  let run = async fn(driver : &@driver.DatabaseDriver) -> String {
    ignore(
      driver.execute(
        "CREATE TABLE \"Bob's queue\" (\"status\" TEXT, \"args\" TEXT, \"result\" TEXT)",
        [],
      ),
    )
    let told : Array[String] = []
    for finished in [["done"], ["done"], ["done", "it's off"]] {
      let mut written = 0L
      for
        sql in @storage.external_blob_queue_statements(
          driver.dialect(),
          "Bob's queue",
          ["args", "result"],
          finished~,
        ) {
        if sql.has_prefix("INSERT") {
          written += driver.execute(sql, []).rows_affected
        } else {
          ignore(driver.execute(sql, []))
        }
      }
      let rows = driver.query(
        "SELECT * FROM \"_ExternalBlobPlace_\" ORDER BY \"column_name\"",
        [],
      )
      let noted = rows.map(row => {
        ["table_name", "column_name", "finished"]
        .map(name => {
          row.get(name).bind(@driver.SqlValue::as_text).unwrap_or("?")
        })
        .join("/")
      })
      told.push("\{written} written: \{noted.join(" ")}")
    }
    told.join("\n")
  }
  let wanted =
    #|2 written: Bob's queue/args/done Bob's queue/result/done
    #|0 written: Bob's queue/args/done Bob's queue/result/done
    #|2 written: Bob's queue/args/done,it's off Bob's queue/result/done,it's off
  let sqlite = @driver.SqliteDriver::open_memory()
  assert_eq(run(sqlite), wanted)
  @driver.DatabaseDriver::close(sqlite)
  @driver.with_isolated_pg_db("queue_noted_once", async fn(pg) {
    assert_eq(run(pg), wanted)
  })
}
