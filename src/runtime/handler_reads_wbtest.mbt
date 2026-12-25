///|
/// What is noted of three reads of one content, and what an error then tells of it.
async fn hrw_noted(
  entities : Array[@core.Entity],
  items : Array[@core.PayloadItem],
) -> (Bool, String) raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("hrw", entities~, interactions=[
      @core.Interaction::public(
        name="Go",
        action=@core.Action::new("Go"),
        payload=Some(@core.Payload::new(items)),
      ),
    ]),
  ])
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(
    schema,
    db.dialect(),
    blob_store=Some(@storage.InMemoryBlobStore::new()),
  )
  let paper = storage.put_external_blob(@kernel.Cap::mint(), b"the paper")
  let memo = storage.put_external_blob(@kernel.Cap::mint(), b"the memo")
  let noted = @secret_values.SecretValues::new()
  for _ in 0..<3 {
    ignore(read_noted_blob(storage, paper, noted))
  }
  ignore(read_noted_blob(storage, memo, noted))
  let none = noted.is_empty()
  noted.add(Text(paper.to_json_string()))
  (none, noted.redact("the paper, the memo"))
}

///|
async test "a content kept elsewhere is noted only where something may be a secret" {
  let plain = @core.Entity::new("Doc", properties=[@core.Property::string("a")])
  let secret = @core.Entity::new("Vault", properties=[
    @core.Property::string("pin", sensitivity=Secret),
  ])
  let item = sensitivity => {
    @core.PayloadItem::new("given", Scalar(String), sensitivity~)
  }
  assert_eq(hrw_noted([plain], [item(Public)]), (true, "the paper, the memo"))
  assert_eq(
    hrw_noted([plain, secret], [item(Public)]),
    (false, "[REDACTED], the memo"),
  )
  // No column is a secret, and what is given to the interaction is.
  assert_eq(hrw_noted([plain], [item(Secret)]), (false, "[REDACTED], the memo"))
}
