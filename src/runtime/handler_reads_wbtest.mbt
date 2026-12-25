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
  let store = @storage.InMemoryBlobStore::new()
  let storage = @storage.ERStorage::new(
    schema,
    db.dialect(),
    blob_store=Some(store),
  )
  let kept = async fn(digit : String, content : Bytes) {
    let uri = @storage.external_blob_uri_prefix + digit.repeat(32)
    @storage.ExternalBlobStore::put(store, uri, content)
    @storage.ExternalBlobDescriptor::new(
      uri~,
      sha256=@storage.sha256_bytes_hex(content),
      byte_length=content.length(),
    )
  }
  let paper = kept("1", b"the paper")
  let memo = kept("2", b"the memo")
  let noted = @secret_values.SecretValues::new()
  // The database has neither: both are in the store.
  let read = async fn(descriptor : @storage.ExternalBlobDescriptor) {
    read_noted_blob(storage, (_, _) => [], descriptor, noted)
  }
  for _ in 0..<3 {
    ignore(read(paper))
  }
  ignore(read(memo))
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
