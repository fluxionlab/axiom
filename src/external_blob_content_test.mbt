///|
/// A store that can be made to answer with something else than it was given.
priv struct EbcStore {
  held : Map[String, Bytes]
  mut read_as : (Bytes) -> Bytes
}

///|
fn EbcStore::new() -> EbcStore {
  { held: Map([]), read_as: b => b, }
}

///|
impl @storage.ExternalBlobStore for EbcStore with fn put(self, uri, data) {
  self.held.set(uri, data)
}

///|
impl @storage.ExternalBlobStore for EbcStore with fn get(self, uri) {
  self.held.get(uri).map(self.read_as)
}

///|
impl @storage.ExternalBlobStore for EbcStore with fn delete(self, uri) {
  let held = self.held.contains(uri)
  self.held.remove(uri)
  held
}

///|
/// An entity that keeps a large text and large bytes elsewhere, and an
/// interaction that does so with an item of its payload and stores no record.
async fn ebc_runtime(
  store : EbcStore,
  driver : &@driver.DatabaseDriver,
) -> @axiom.ManagedRuntime {
  let elsewhere = @core.StorageMode::ExternalBlobRef(max_inline_bytes=8)
  let act = fn(name : String, items : Array[@core.PayloadItem]) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload=Some(@core.Payload::new(items)),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "blobs",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("body", nullable=true, storage_mode=elsewhere),
          @core.Property::bytes("raw", nullable=true, storage_mode=elsewhere),
        ]),
      ],
      interactions=[
        act("Text", [@core.PayloadItem::new("text", Scalar(String))]),
        act("Bytes", [@core.PayloadItem::new("text", Scalar(String))]),
        act("Told", [
          @core.PayloadItem::new("text", Scalar(String), storage_mode=elsewhere),
        ]),
      ],
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, driver, blob_store=Some(store))
  rt.setup()
  let text_of = fn(x : @runtime.InteractionContext) {
    guard x.payload.get("text") is Some(Text(text)) else { "" }
    text
  }
  rt.controller.register_action("Text", async fn(w, x) {
    ignore(w.create_fact("Doc", Map([("body", Text(text_of(x)))])))
  })
  rt.controller.register_action("Bytes", async fn(w, x) {
    let raw = @storage.utf8_encode_string(text_of(x))
    ignore(w.create_fact("Doc", Map([("raw", Bytes(raw))])))
  })
  rt.controller.register_action("Told", fn(_w, _x) { () })
  rt
}

///|
fn ebc_payload() -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    payload=Map([("text", @driver.SqlValue::Text("a text that is long enough"))]),
  )
}

///|
/// The ways in which what a store answers with is not what it was given.
let ebc_changes : Array[(String, (Bytes) -> Bytes)] = [
  (
    "one byte is another",
    b => {
      let bytes = b.to_array()
      bytes[3] = bytes[3] ^ b'\x01'
      Bytes::from_array(bytes)
    },
  ),
  (
    "cut short",
    b => Bytes::from_array(b.to_array()[:b.length() - 1].to_owned()),
  ),
  ("empty", _ => b""),
  ("another content", _ => b"another text of whatever length"),
]

///|
async test "external blob: content that is not what the descriptor says is not handed out" {
  let store = EbcStore::new()
  let rt = ebc_runtime(store, @driver.SqliteDriver::open_memory())
  ignore(rt.dispatch("Text", ebc_payload()))
  guard rt.controller.find_records("Doc")[0].get("body") is Some(Text(kept)) &&
    @storage.ExternalBlobDescriptor::parse(kept) is Some(descriptor) else {
    fail("the text is not kept elsewhere")
  }
  let whole = @storage.utf8_encode_string("a text that is long enough")
  assert_eq(rt.controller.read_external_blob(descriptor), whole)
  for change in ebc_changes {
    let (name, read_as) = change
    store.read_as = read_as
    let refused = try {
      ignore(rt.controller.read_external_blob(descriptor))
      false
    } catch {
      _ => true
    }
    if !refused {
      fail("handed out: " + name)
    }
  }
  store.read_as = b => b
  // The digits of a digest are hexadecimal: `A` is `a`.
  let upper = @storage.ExternalBlobDescriptor::new(
    uri=descriptor.uri,
    sha256=descriptor.sha256.to_upper(),
    byte_length=descriptor.byte_length,
  )
  assert_eq(rt.controller.read_external_blob(upper), whole)
}
