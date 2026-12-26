///|
/// What is found of `asked` in rows that have `texts`.
async fn ebh_held(
  db : &@driver.DatabaseDriver,
  texts : ArrayView[@driver.SqlValue],
  asked : ArrayView[String],
) -> Array[String] {
  let place = (i : Int32) => db.dialect().placeholder(i)
  ignore(db.execute("DROP TABLE IF EXISTS \"T\"", []))
  ignore(db.execute("CREATE TABLE \"T\" (\"id\" INTEGER, \"value\" TEXT)", []))
  for i, text in texts {
    ignore(
      db.execute("INSERT INTO \"T\" VALUES (\{place(1)}, \{place(2)})", [
        Int(i.to_int64()),
        text,
      ]),
    )
  }
  let sql = @storage.external_blob_uris_held_sql(
    db.dialect(),
    "\"T\"",
    "\"value\"",
    asked.mapi((i, _) => place(i + 1)).join(", "),
  )
  let rows = db.query(
    sql + " AND \"T\".\"id\" >= 0",
    asked.map(uri => @driver.SqlValue::Text(uri)),
  )
  let held = rows.map(row => {
    match row.get("held") {
      Some(Text(uri)) => uri
      other => Debug::to_repr(other).to_string()
    }
  })
  held.sort()
  held
}

///|
async fn ebh_check(db : &@driver.DatabaseDriver) -> Unit {
  let uri = (digit : String) => {
    @storage.external_blob_uri_prefix + digit.repeat(32)
  }
  let quoted = (text : String) => Json::string(text).stringify()
  let one = "{\"uri\":\"\{uri("1")}\"}"
  let two = "{\"a\":{\"uri\":\"\{uri("2")}\"},\"b\":[\"\\n\",\"\{uri("3")}\"]}"
  // Text within text, as where a column of a row is told in JSON
  let inner = "{\"text\":\{quoted("{\"uri\":\"\{uri("4")}\",\"of\":\{quoted(uri("5"))}}")}}"
  let texts : Array[@driver.SqlValue] = [
    Null,
    Text(""),
    Text("{\"text\":\"no content, but a \\\"quote\\\" and a \\\\\"}"),
    Text(one),
    Text(one),
    Text(two),
    Text(inner),
    Text(uri("6")),
    // Not all of one
    Text("{\"uri\":\"\{@storage.external_blob_uri_prefix}777\"}"),
  ]
  let all = ["1", "2", "3", "4", "5", "6", "7", "8"].map(uri)
  assert_eq(ebh_held(db, texts, all), all[:6].to_owned())
  for asked in all {
    assert_eq(
      ebh_held(db, texts, [asked]),
      if asked == uri("7") || asked == uri("8") {
        []
      } else {
        [asked]
      },
    )
  }
}

///|
async test "every reference in a text is found, however many are looked for (SQLite)" {
  let db = @driver.SqliteDriver::open_memory()
  ebh_check(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "every reference in a text is found, however many are looked for (PostgreSQL)" {
  @driver.with_isolated_pg_db("blob_uris_held", async fn(pg) { ebh_check(pg) })
}
