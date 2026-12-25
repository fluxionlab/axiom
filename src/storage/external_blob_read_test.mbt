///|
/// Store whose `get` always fails, used to observe the `Store` error branch of
/// `ERStorage::read_external_blob`.
priv struct FailingGetBlobStore {
  inner : @storage.InMemoryBlobStore
}

///|
impl @storage.ExternalBlobStore for FailingGetBlobStore with fn put(
  self,
  uri,
  data,
) {
  @storage.ExternalBlobStore::put(self.inner, uri, data)
}

///|
impl @storage.ExternalBlobStore for FailingGetBlobStore with fn get(_self, _uri) {
  raise @storage.StorageError::Unsupported("blob store get failed")
}

///|
impl @storage.ExternalBlobStore for FailingGetBlobStore with fn delete(
  self,
  uri,
) {
  @storage.ExternalBlobStore::delete(self.inner, uri)
}

///|
fn external_blob_read_payload(tag : String, len : Int32) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while buf.to_string().length() < len {
    buf.write_string(tag + "-" + i.to_string() + ";")
    i = i + 1
  }
  buf.to_string()
}

///|
fn external_blob_read_schema() -> @core.Schema raise {
  let doc = @core.Entity::new("BlobReadDoc", properties=[
    @core.Property::string("code"),
    @core.Property::string(
      "body",
      nullable=true,
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=32),
    ),
    @core.Property::bytes(
      "raw",
      nullable=true,
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
    ),
  ])
  @core.Schema::new(entities=[doc])
}

///|
fn external_blob_read_descriptor(
  rec : @storage.Record,
  field : String,
) -> @storage.ExternalBlobDescriptor raise {
  let text = match rec.get(field) {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Bytes(b)) =>
      match @storage.utf8_decode_bytes(b) {
        Some(s) => s
        None => fail("descriptor bytes in \{field} are not UTF-8")
      }
    other =>
      fail("expected an offloaded descriptor in \{field}, got \{other is None}")
  }
  match @storage.ExternalBlobDescriptor::parse(text) {
    Some(d) => d
    None => fail("value of \{field} is not a blob descriptor: \{text}")
  }
}

///|
/// `ERStorage::read_external_blob` on payloads the storage engine itself put while
/// offloading a create: the result equals the original bytes and equals what the
/// bound store returns for the descriptor's URI; a missing URI, an unbound store
/// and a failing store each raise their typed error, and reading never binds a store.
async fn verify_external_blob_read_entry(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let d = driver.dialect()
  let schema = external_blob_read_schema()
  // No store passed: the storage engine binds its own InMemoryBlobStore, so the
  // only references to that store are the ones the kernel holds.
  let storage = @storage.ERStorage::new(schema, d)
  storage.setup(driver)
  let body = external_blob_read_payload("body", 200)
  let raw = @storage.utf8_encode_string(external_blob_read_payload("raw", 90))
  let evs : Array[@storage.RecordMutationEvent] = []
  let rec = storage.create(
    @kernel.Cap::mint(),
    driver,
    "BlobReadDoc",
    Map([
      ("code", @driver.SqlValue::Text("doc-1")),
      ("body", @driver.SqlValue::Text(body)),
      ("raw", @driver.SqlValue::Bytes(raw)),
    ]),
    evs,
  )
  let stored = storage
    .find_one(
      driver,
      "BlobReadDoc",
      @storage.MatchExp::Eq("id", rec.get("id").unwrap()),
    )
    .unwrap()
  let store = storage.blob_store(@kernel.Cap::mint()).unwrap()
  for pair in [("body", @storage.utf8_encode_string(body)), ("raw", raw)] {
    let (field, original) = pair
    let desc = external_blob_read_descriptor(stored, field)
    // Before the store has it, and after
    assert_eq(storage.read_external_blob(driver, desc), original)
    finish_blobs(storage, driver)
    let read = storage.read_external_blob(driver, desc)
    assert_eq(read, original)
    assert_eq(read, @storage.ExternalBlobStore::get(store, desc.uri).unwrap())
    assert_eq(read.length(), desc.byte_length)
    assert_eq(@storage.sha256_bytes_hex(read), desc.sha256)
  }

  // A descriptor whose URI the bound store does not hold.
  let absent = @storage.ExternalBlobDescriptor::new(
    uri=@storage.external_blob_uri_prefix + @core.sha256_hex("never stored"),
    sha256=@core.sha256_hex("never stored"),
    byte_length=12,
  )
  let absent_uri = try storage.read_external_blob(driver, absent) catch {
    @storage.ExternalBlobReadError::NotFound(uri~) => uri
    @storage.ExternalBlobReadError::Store(e) =>
      fail(
        "unexpected store error: \{e is @storage.StorageError::Unsupported(_)}",
      )
    @storage.ExternalBlobReadError::ContentMismatch(..) =>
      fail("unexpected ContentMismatch")
  } noraise {
    _ => fail("reading an absent URI must raise NotFound")
  }
  assert_eq(absent_uri, absent.uri)

  // A storage engine with no store bound: NotFound, and the read does not bind one.
  let plain_schema = @core.Schema::new(entities=[
    @core.Entity::new("PlainDoc", properties=[@core.Property::string("code")]),
  ])
  let unbound = @storage.ERStorage::new(plain_schema, d)
  assert_true(unbound.blob_store(@kernel.Cap::mint()) is None)
  let unbound_uri = try unbound.read_external_blob(driver, absent) catch {
    @storage.ExternalBlobReadError::NotFound(uri~) => uri
    @storage.ExternalBlobReadError::Store(e) =>
      fail(
        "unexpected store error: \{e is @storage.StorageError::Unsupported(_)}",
      )
    @storage.ExternalBlobReadError::ContentMismatch(..) =>
      fail("unexpected ContentMismatch")
  } noraise {
    _ => fail("reading without a bound store must raise NotFound")
  }
  assert_eq(unbound_uri, absent.uri)
  assert_true(unbound.blob_store(@kernel.Cap::mint()) is None)

  // The bound store fails on get: the store's error is carried unchanged.
  let failing_store : FailingGetBlobStore = {
    inner: @storage.InMemoryBlobStore::new(),
  }
  let failing = @storage.ERStorage::with_blob_store(schema, d, failing_store)
  let carried = try failing.read_external_blob(driver, absent) catch {
    @storage.ExternalBlobReadError::Store(e) => e
    @storage.ExternalBlobReadError::NotFound(uri~) =>
      fail("unexpected NotFound \{uri}")
    @storage.ExternalBlobReadError::ContentMismatch(..) =>
      fail("unexpected ContentMismatch")
  } noraise {
    _ => fail("a failing store must raise Store")
  }
  assert_true(
    carried is @storage.StorageError::Unsupported("blob store get failed"),
  )
}

///|
async test "ERStorage::read_external_blob reads kernel-offloaded payloads by descriptor with typed errors (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_external_blob_read_entry(sqlite)
  @driver.DatabaseDriver::close(sqlite)
  @driver.with_isolated_pg_db("blob_read_entry", max_connections=4, async fn(
    pg,
  ) {
    verify_external_blob_read_entry(pg)
  })
}

///|
async test "ERStorage::read_external_blob tells what the store holds instead of the content" {
  let store = @storage.InMemoryBlobStore::new()
  let storage = @storage.ERStorage::with_blob_store(
    external_blob_read_schema(),
    Sqlite,
    store,
  )
  let held = @storage.utf8_encode_string("what the store holds")
  let db = @driver.SqliteDriver::open_memory()
  storage.setup(db)
  let put = @storage.ExternalBlobDescriptor::new(
    uri="axiom-blob://held",
    sha256=@storage.sha256_bytes_hex(held),
    byte_length=held.length(),
  )
  @storage.ExternalBlobStore::put(store, put.uri, held)
  assert_eq(storage.read_external_blob(db, put), held)
  for
    asked in [
      { ..put, sha256: @core.sha256_hex("something else"), },
      { ..put, byte_length: held.length() + 1, },
    ] {
    try storage.read_external_blob(db, asked) catch {
      ContentMismatch(descriptor~, actual_sha256~, actual_byte_length~) => {
        assert_eq(descriptor, asked)
        assert_eq(actual_sha256, put.sha256)
        assert_eq(actual_byte_length, held.length())
      }
      NotFound(..) | Store(_) => fail("another error")
    } noraise {
      _ => fail("handed out")
    }
  }
  @driver.DatabaseDriver::close(db)
}
