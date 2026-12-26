///|
/// Setup hook that keeps the `ERStorage` it is handed, so the test can read
/// payloads through a storage handle obtained from a hook parameter.
priv struct StorageKeepingSetupHook {
  kept : Array[@storage.ERStorage]
}

///|
impl @runtime.SetupAcceptanceHook for StorageKeepingSetupHook with fn before_setup(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  @runtime.SetupAction::Proceed
}

///|
impl @runtime.SetupAcceptanceHook for StorageKeepingSetupHook with fn after_setup(
  self,
  _schema,
  storage,
  _driver,
  _mode,
) {
  self.kept.push(storage)
}

///|
fn blob_read_entry_payload(len : Int32) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while buf.to_string().length() < len {
    buf.write_string("snapshot-" + i.to_string() + ";")
    i = i + 1
  }
  buf.to_string()
}

///|
/// `Controller::read_external_blob` on a payload the kernel offloaded while a
/// dispatched interaction created a record: the controller holds the only
/// reference to its auto-provisioned store, and the read result equals the
/// original bytes and what the bound store returns for the descriptor's URI.
/// A storage handle received as a setup-hook parameter reads the same bytes.
async fn verify_controller_external_blob_read(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let doc = @core.Entity::new("SnapshotDoc", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "snapshot",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=48),
    ),
  ])
  let upload = @core.Interaction::public(
    name="upload_snapshot_doc",
    action=@core.Action::new(
      "upload_snapshot_doc",
      kind=@core.ActionKind::Create,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "name",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "snapshot",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(entities=[doc], interactions=[upload])
  // No blob store passed: the controller's storage engine provisions its own.
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let hook : StorageKeepingSetupHook = { kept: [], }
  ctrl.register_setup_hook(hook)
  ctrl.setup()
  ctrl.register_action("upload_snapshot_doc", async fn(wctx, ctx) {
    let name = match ctx.payload.get("name") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let snapshot = match ctx.payload.get("snapshot") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "SnapshotDoc",
      Map([
        ("name", @driver.SqlValue::Text(name)),
        ("snapshot", @driver.SqlValue::Text(snapshot)),
      ]),
    )
  })
  let big = blob_read_entry_payload(220)
  let _ = ctrl.dispatch(
    "upload_snapshot_doc",
    @runtime.InteractionContext::new(
      payload=Map([
        ("name", @driver.SqlValue::Text("big")),
        ("snapshot", @driver.SqlValue::Text(big)),
      ]),
    ),
  )
  let row = ctrl
    .find_one(
      "SnapshotDoc",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("big")),
    )
    .unwrap()
  let text = match row.get("snapshot") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected an offloaded descriptor in SnapshotDoc.snapshot")
  }
  let desc = match @storage.ExternalBlobDescriptor::parse(text) {
    Some(d) => d
    None => fail("SnapshotDoc.snapshot is not a blob descriptor: \{text}")
  }
  let read = ctrl.read_external_blob(desc)
  assert_eq(@storage.utf8_decode_bytes(read), Some(big))
  let store = ctrl.blob_store(@kernel.Cap::mint()).unwrap()
  assert_eq(read, @storage.ExternalBlobStore::get(store, desc.uri).unwrap())
  assert_eq(read.length(), desc.byte_length)
  assert_eq(@storage.sha256_bytes_hex(read), desc.sha256)

  // The storage handle a setup hook received reads the same payload.
  assert_eq(hook.kept.length(), 1)
  assert_eq(hook.kept[0].read_external_blob(driver, desc), read)

  // A URI the store does not hold raises the typed NotFound error.
  let absent = @storage.ExternalBlobDescriptor::new(
    uri=@storage.external_blob_uri_prefix + @core.sha256_hex("never stored"),
    sha256=@core.sha256_hex("never stored"),
    byte_length=12,
  )
  let absent_uri = try ctrl.read_external_blob(absent) catch {
    @storage.ExternalBlobReadError::NotFound(uri~) => uri
    @storage.ExternalBlobReadError::Store(_) =>
      fail("unexpected store error for an absent URI")
    @storage.ExternalBlobReadError::ContentMismatch(..) =>
      fail("unexpected ContentMismatch")
  } noraise {
    _ => fail("reading an absent URI must raise NotFound")
  }
  assert_eq(absent_uri, absent.uri)
}

///|
async test "Controller::read_external_blob reads kernel-offloaded payloads by descriptor (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_controller_external_blob_read(sqlite)
  @driver.DatabaseDriver::close(sqlite)
  @driver.with_isolated_pg_db("ctrl_blob_read_entry", max_connections=6, async fn(
    pg,
  ) {
    verify_controller_external_blob_read(pg)
  })
}
