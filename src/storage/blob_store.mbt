///|
/// Canonical marker key identifying a serialized `ExternalBlobDescriptor` JSON object
/// persisted in place of an offloaded `@storageMode(ExternalBlobRef)` value.
pub let external_blob_ref_marker_key : String = "__axiom_blob_ref__"

///|
/// Canonical URI prefix used by the built-in content-addressed `InMemoryBlobStore`.
pub let external_blob_uri_prefix : String = "axiom-blob://sha256/"

///|
/// Reference descriptor persisted in place of an offloaded `@storageMode(ExternalBlobRef)`
/// entity/relation property value or `_InteractionEvent_` payload item.
#derive(Eq, Debug)
pub(all) struct ExternalBlobDescriptor {
  uri : String
  sha256 : String
  byte_length : Int32
}

///|
pub fn ExternalBlobDescriptor::new(
  uri~ : String,
  sha256~ : String,
  byte_length~ : Int32,
) -> ExternalBlobDescriptor {
  { uri, sha256, byte_length, }
}

///|
/// Serializes this descriptor to a `Json` object containing the canonical marker key.
pub fn ExternalBlobDescriptor::to_json(self : ExternalBlobDescriptor) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set(external_blob_ref_marker_key, Json::boolean(true))
  obj.set("uri", Json::string(self.uri))
  obj.set("sha256", Json::string(self.sha256))
  obj.set("byte_length", Json::number(self.byte_length.to_double()))
  Json::object(obj)
}

///|
/// Serializes this descriptor into deterministic canonical compact JSON:
/// `{"__axiom_blob_ref__":true,"uri":...,"sha256":...,"byte_length":...}`.
pub fn ExternalBlobDescriptor::to_json_string(
  self : ExternalBlobDescriptor,
) -> String {
  "{\"" +
  external_blob_ref_marker_key +
  "\":true,\"uri\":" +
  @text.json_text(Json::string(self.uri)) +
  ",\"sha256\":" +
  @text.json_text(Json::string(self.sha256)) +
  ",\"byte_length\":" +
  self.byte_length.to_string() +
  "}"
}

///|
fn is_hex64(s : String) -> Bool {
  if s.length() != 64 {
    return false
  }
  for i = 0; i < 64; i = i + 1 {
    let c = s.code_unit_at(i).to_int()
    let is_digit = c >= 48 && c <= 57
    let is_lower = c >= 97 && c <= 102
    let is_upper = c >= 65 && c <= 70
    if !(is_digit || is_lower || is_upper) {
      return false
    }
  }
  true
}

///|
/// Parses a `Json` value into an `ExternalBlobDescriptor` if it matches the canonical
/// external blob reference schema (structural check; immune to PostgreSQL JSONB key reordering).
pub fn ExternalBlobDescriptor::from_json(
  value : Json,
) -> ExternalBlobDescriptor? {
  match value {
    Object(map) => {
      if map.length() != 4 {
        return None
      }
      let is_ref = match map.get(external_blob_ref_marker_key) {
        Some(True) => true
        _ => false
      }
      if !is_ref {
        return None
      }
      let uri = match map.get("uri") {
        Some(String(s)) if s.length() > 0 => s
        _ => return None
      }
      let sha256 = match map.get("sha256") {
        Some(String(s)) if is_hex64(s) => s
        _ => return None
      }
      let byte_length = match map.get("byte_length") {
        Some(Number(n, ..)) => {
          let i = n.to_int()
          if i >= 0 && i.to_double() == n {
            i
          } else {
            return None
          }
        }
        _ => return None
      }
      Some({ uri, sha256, byte_length, })
    }
    _ => None
  }
}

///|
/// Parses a JSON string into an `ExternalBlobDescriptor` if it is a valid reference descriptor.
pub fn ExternalBlobDescriptor::parse(raw : String) -> ExternalBlobDescriptor? {
  if !raw.contains(external_blob_ref_marker_key) {
    return None
  }
  let parsed = @text.parse_json(raw) catch { _ => return None }
  ExternalBlobDescriptor::from_json(parsed)
}

///|
/// Encodes a MoonBit UTF-16 `String` into standard UTF-8 `Bytes` deterministically
/// across `native` and `js` targets.
pub fn utf8_encode_string(input : String) -> Bytes {
  let out : Array[Byte] = []
  let len = input.length()
  let mut i = 0
  while i < len {
    let unit = input.code_unit_at(i).to_int()
    let cp : Int32 = if unit >= 0xD800 && unit <= 0xDBFF && i + 1 < len {
      let low = input.code_unit_at(i + 1).to_int()
      if low >= 0xDC00 && low <= 0xDFFF {
        i = i + 2
        0x10000 + (((unit - 0xD800) << 10) | (low - 0xDC00))
      } else {
        i = i + 1
        unit
      }
    } else {
      i = i + 1
      unit
    }
    if cp <= 0x7F {
      out.push(cp.to_byte())
    } else if cp <= 0x7FF {
      out.push((0xC0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp <= 0xFFFF {
      out.push((0xE0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.push((0xF0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  Bytes::from_array(out)
}

///|
/// Decodes UTF-8 `Bytes` into a MoonBit `String`, returning `None` if `bytes` is not valid UTF-8.
pub fn utf8_decode_bytes(bytes : Bytes) -> String? {
  let len = bytes.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < len {
    let b0 = bytes[i].to_int()
    if b0 <= 0x7F {
      buf.write_char(b0.unsafe_to_char())
      i = i + 1
    } else if (b0 & 0xE0) == 0xC0 {
      if i + 1 >= len {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      if (b1 & 0xC0) != 0x80 {
        return None
      }
      let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      if cp < 0x80 {
        return None
      }
      buf.write_char(cp.unsafe_to_char())
      i = i + 2
    } else if (b0 & 0xF0) == 0xE0 {
      if i + 2 >= len {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        return None
      }
      let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      if cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF) {
        return None
      }
      buf.write_char(cp.unsafe_to_char())
      i = i + 3
    } else if (b0 & 0xF8) == 0xF0 {
      if i + 3 >= len {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      let b3 = bytes[i + 3].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        return None
      }
      let cp = ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F)
      if cp < 0x10000 || cp > 0x10FFFF {
        return None
      }
      buf.write_char(cp.unsafe_to_char())
      i = i + 4
    } else {
      return None
    }
  }
  Some(buf.to_string())
}

///|
fn blob_rotr32(x : UInt32, n : Int32) -> UInt32 {
  (x >> n) | (x << (32 - n))
}

///|
fn blob_uint32_to_hex8(v : UInt32) -> String {
  let hex = "0123456789abcdef"
  let buf = StringBuilder()
  for shift_idx = 7; shift_idx >= 0; shift_idx = shift_idx - 1 {
    let nibble = ((v >> (shift_idx * 4)) & 0xFU).reinterpret_as_int()
    buf.write_char(hex.code_unit_at(nibble).to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
/// Computes standard FIPS 180-4 SHA-256 directly over raw `Bytes`, returning a
/// 64-character lowercase hexadecimal digest (matches `@core.sha256_hex` for UTF-8 strings).
pub fn sha256_bytes_hex(bytes : Bytes) -> String {
  let k : FixedArray[UInt32] = [
    0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U,
    0x923f82a4U, 0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U,
    0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U,
    0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
    0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U,
    0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U,
    0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
    0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U,
    0x19a4c116U, 0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU,
    0x5b9cca4fU, 0x682e6ff3U, 0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U,
    0x90befffaU, 0xa4506cebU, 0xbef9a3f7U, 0xc67178f2U,
  ]
  let msg : Array[Byte] = []
  let orig_len = bytes.length()
  for i = 0; i < orig_len; i = i + 1 {
    msg.push(bytes[i])
  }
  let bit_len : UInt64 = orig_len.to_uint64() * 8UL
  msg.push(b'\x80')
  while msg.length() % 64 != 56 {
    msg.push(b'\x00')
  }
  for shift_idx = 7; shift_idx >= 0; shift_idx = shift_idx - 1 {
    let b = ((bit_len >> (shift_idx * 8)) & 0xFFUL).to_byte()
    msg.push(b)
  }

  let mut h0 : UInt32 = 0x6a09e667U
  let mut h1 : UInt32 = 0xbb67ae85U
  let mut h2 : UInt32 = 0x3c6ef372U
  let mut h3 : UInt32 = 0xa54ff53aU
  let mut h4 : UInt32 = 0x510e527fU
  let mut h5 : UInt32 = 0x9b05688cU
  let mut h6 : UInt32 = 0x1f83d9abU
  let mut h7 : UInt32 = 0x5be0cd19U

  let w : FixedArray[UInt32] = FixedArray::make(64, 0U)
  let mut offset = 0
  while offset < msg.length() {
    for i = 0; i < 16; i = i + 1 {
      let base = offset + i * 4
      let b0 = msg[base].to_uint()
      let b1 = msg[base + 1].to_uint()
      let b2 = msg[base + 2].to_uint()
      let b3 = msg[base + 3].to_uint()
      w[i] = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
    }
    for i = 16; i < 64; i = i + 1 {
      let s0 = blob_rotr32(w[i - 15], 7) ^
        blob_rotr32(w[i - 15], 18) ^
        (w[i - 15] >> 3)
      let s1 = blob_rotr32(w[i - 2], 17) ^
        blob_rotr32(w[i - 2], 19) ^
        (w[i - 2] >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }

    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7

    for i = 0; i < 64; i = i + 1 {
      let s1 = blob_rotr32(e, 6) ^ blob_rotr32(e, 11) ^ blob_rotr32(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = h + s1 + ch + k[i] + w[i]
      let s0 = blob_rotr32(a, 2) ^ blob_rotr32(a, 13) ^ blob_rotr32(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj

      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }

    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
    offset = offset + 64
  }

  let out = StringBuilder()
  out.write_string(blob_uint32_to_hex8(h0))
  out.write_string(blob_uint32_to_hex8(h1))
  out.write_string(blob_uint32_to_hex8(h2))
  out.write_string(blob_uint32_to_hex8(h3))
  out.write_string(blob_uint32_to_hex8(h4))
  out.write_string(blob_uint32_to_hex8(h5))
  out.write_string(blob_uint32_to_hex8(h6))
  out.write_string(blob_uint32_to_hex8(h7))
  out.to_string()
}

///|
/// Pluggable external object store trait backing `@storageMode(ExternalBlobRef)` offloading.
pub(open) trait ExternalBlobStore {
  async fn put(Self, Bytes) -> ExternalBlobDescriptor raise StorageError
  async fn get(Self, String) -> Bytes? raise StorageError
  async fn delete(Self, String) -> Bool raise StorageError
}

///|
/// Built-in zero-dependency content-addressed in-memory `ExternalBlobStore`.
/// Assigns deterministic URIs of the form `axiom-blob://sha256/<hex>`.
pub struct InMemoryBlobStore {
  priv blobs : Map[String, Bytes]
  priv mut puts : Int32
}

///|
pub fn InMemoryBlobStore::new() -> InMemoryBlobStore {
  { blobs: Map([]), puts: 0, }
}

///|
pub fn InMemoryBlobStore::len(self : InMemoryBlobStore) -> Int32 {
  self.blobs.length()
}

///|
pub fn InMemoryBlobStore::contains(
  self : InMemoryBlobStore,
  uri : String,
) -> Bool {
  self.blobs.contains(uri)
}

///|
pub fn InMemoryBlobStore::put_count(self : InMemoryBlobStore) -> Int32 {
  self.puts
}

///|
pub impl ExternalBlobStore for InMemoryBlobStore with fn put(self, data) {
  let digest = sha256_bytes_hex(data)
  let uri = external_blob_uri_prefix + digest
  self.blobs.set(uri, data)
  self.puts = self.puts + 1
  { uri, sha256: digest, byte_length: data.length(), }
}

///|
pub impl ExternalBlobStore for InMemoryBlobStore with fn get(self, uri) {
  self.blobs.get(uri)
}

///|
pub impl ExternalBlobStore for InMemoryBlobStore with fn delete(self, uri) {
  if self.blobs.contains(uri) {
    self.blobs.remove(uri)
    true
  } else {
    false
  }
}

///|
fn schema_declares_external_blob_ref(schema : @core.Schema) -> Bool {
  let plan = schema.plan()
  for rp in plan.record_plans {
    if rp.external_blob_columns.length() > 0 {
      return true
    }
  }
  for ip in plan.interaction_plans {
    if ip.external_blob_payload_items.length() > 0 {
      return true
    }
  }
  false
}

///|
fn ERStorage::collect_external_blob_thresholds(
  self : ERStorage,
  record_name : String,
  physical_name : String,
) -> Map[String, Int32] {
  let thresholds : Map[String, Int32] = Map([])
  let plan = self.schema.plan()
  let add_for = fn(name : String) -> Unit {
    match plan.find_record_plan(name) {
      Some(rp) =>
        for eb in rp.external_blob_columns {
          match thresholds.get(eb.column) {
            Some(prev) =>
              if eb.max_inline_bytes < prev {
                thresholds.set(eb.column, eb.max_inline_bytes)
              }
            None => thresholds.set(eb.column, eb.max_inline_bytes)
          }
        }
      None => ()
    }
  }
  add_for(record_name)
  if physical_name != record_name {
    add_for(physical_name)
  }
  thresholds
}

///|
/// Returns the active `&ExternalBlobStore` on this storage engine, auto-provisioning
/// an `InMemoryBlobStore` if none was explicitly bound.
pub fn ERStorage::ensure_blob_store(
  self : ERStorage,
  _cap : @kernel.Cap,
) -> &ExternalBlobStore {
  match self.blob_store {
    Some(s) => s
    None => {
      let s : &ExternalBlobStore = InMemoryBlobStore::new()
      self.blob_store = Some(s)
      s
    }
  }
}

///|
/// Errors raised by `ERStorage::read_external_blob` (and the forwarding
/// `Controller::read_external_blob`).
#derive(Debug)
pub(all) suberror ExternalBlobReadError {
  /// No payload is held at `uri`: either this storage engine has no
  /// `ExternalBlobStore` bound, or the bound store has nothing stored at `uri`.
  NotFound(uri~ : String)
  /// The bound `ExternalBlobStore` raised while reading; carries its error.
  Store(StorageError)
  /// What the store holds at the URI of `descriptor` is not the content the
  /// descriptor was made of; tells what it is instead.
  ContentMismatch(
    descriptor~ : ExternalBlobDescriptor,
    actual_sha256~ : String,
    actual_byte_length~ : Int32,
  )
}

///|
/// The digest of `content` where it is not the content `self` describes. A
/// length that differs says so as well, but the digest is told either way.
fn ExternalBlobDescriptor::digest_unless_of(
  self : ExternalBlobDescriptor,
  content : Bytes,
) -> String? {
  let actual = sha256_bytes_hex(content)
  // A descriptor may have been written with upper-case digits.
  if self.byte_length == content.length() && self.sha256.to_lower() == actual {
    None
  } else {
    Some(actual)
  }
}

///|
/// Puts `content` in the blob store and gives the descriptor to keep in its
/// place. A descriptor the content could not be read by again is refused: it
/// has no address, or `read_external_blob` would find that it is of something
/// else.
pub async fn ERStorage::put_external_blob(
  self : ERStorage,
  cap : @kernel.Cap,
  content : Bytes,
) -> ExternalBlobDescriptor raise StorageError {
  let descriptor = self.ensure_blob_store(cap).put(content)
  if descriptor.uri == "" || descriptor.digest_unless_of(content) is Some(_) {
    raise InvalidRecord(
      "the external blob store was given \{content.length()} bytes and answered with a descriptor that is not of them",
    )
  }
  descriptor
}

///|
/// Reads the payload that `descriptor` refers to from the `ExternalBlobStore`
/// bound to this storage engine, returning exactly the bytes the store's `get`
/// returns for `descriptor.uri`, once they are found to have the digest and the
/// length the descriptor tells.
///
/// This is a read-only entry: it never binds a store (unlike the internal
/// store provisioning used when offloading) and never hands the store out.
/// Raises `ExternalBlobReadError::NotFound` when no store is bound or the store
/// holds nothing at the URI, `ExternalBlobReadError::Store` when the store
/// itself fails, and `ExternalBlobReadError::ContentMismatch` when it holds
/// something else than what the descriptor was made of.
pub async fn ERStorage::read_external_blob(
  self : ERStorage,
  descriptor : ExternalBlobDescriptor,
) -> Bytes raise ExternalBlobReadError {
  match self.blob_store {
    None => raise ExternalBlobReadError::NotFound(uri=descriptor.uri)
    Some(store) => {
      let found = store.get(descriptor.uri) catch {
        err => raise ExternalBlobReadError::Store(err)
      }
      match found {
        Some(bytes) =>
          match descriptor.digest_unless_of(bytes) {
            None => bytes
            Some(actual_sha256) =>
              raise ExternalBlobReadError::ContentMismatch(
                descriptor~,
                actual_sha256~,
                actual_byte_length=bytes.length(),
              )
          }
        None => raise ExternalBlobReadError::NotFound(uri=descriptor.uri)
      }
    }
  }
}

///|
/// Offloads any field marked `@storageMode(ExternalBlobRef)` in Pass 4 whose UTF-8 or raw
/// byte length strictly exceeds `max_inline_bytes`, replacing it with its canonical JSON
/// `ExternalBlobDescriptor` while leaving values within threshold (or already-offloaded
/// descriptors) untouched.
async fn ERStorage::offload_external_blob_fields(
  self : ERStorage,
  record_name : String,
  physical_name : String,
  columns : Array[ColumnMapping],
  fields : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] raise StorageError {
  if fields.length() == 0 {
    return fields
  }
  let thresholds = self.collect_external_blob_thresholds(
    record_name, physical_name,
  )
  if thresholds.length() == 0 {
    return fields
  }
  let col_kind_by_prop : Map[String, ColumnLogicalKind] = Map([])
  for c in columns {
    col_kind_by_prop.set(c.property_name, c.logical_kind)
  }
  let out : Map[String, @driver.SqlValue] = Map([])
  let entries : Array[(String, @driver.SqlValue)] = []
  fields.each(fn(k, v) { entries.push((k, v)) })
  for entry in entries {
    let (k, v) = entry
    match thresholds.get(k) {
      None => out.set(k, v)
      Some(max_inline_bytes) => {
        let is_bytes_col = match col_kind_by_prop.get(k) {
          Some(ColumnLogicalKind::Bytes) => true
          _ => false
        }
        match v {
          @driver.SqlValue::Text(s) =>
            if ExternalBlobDescriptor::parse(s) is Some(_) {
              out.set(k, v)
            } else {
              // The text would go to the store, past the driver that refuses it.
              if @text.has_half_pair(s) {
                raise StorageError::InvalidRecord(
                  "field '\{k}' has half a surrogate pair, which cannot be stored",
                )
              }
              let raw = utf8_encode_string(s)
              if raw.length() > max_inline_bytes {
                let desc = self.put_external_blob(@kernel.Cap::mint(), raw)
                let desc_str = desc.to_json_string()
                if is_bytes_col {
                  out.set(
                    k,
                    @driver.SqlValue::Bytes(utf8_encode_string(desc_str)),
                  )
                } else {
                  out.set(k, @driver.SqlValue::Text(desc_str))
                }
              } else {
                out.set(k, v)
              }
            }
          @driver.SqlValue::Bytes(b) => {
            let already_desc = match utf8_decode_bytes(b) {
              Some(s) => ExternalBlobDescriptor::parse(s) is Some(_)
              None => false
            }
            if already_desc {
              out.set(k, v)
            } else if b.length() > max_inline_bytes {
              let desc = self.put_external_blob(@kernel.Cap::mint(), b)
              let desc_str = desc.to_json_string()
              if is_bytes_col {
                out.set(
                  k,
                  @driver.SqlValue::Bytes(utf8_encode_string(desc_str)),
                )
              } else {
                out.set(k, @driver.SqlValue::Text(desc_str))
              }
            } else {
              out.set(k, v)
            }
          }
          _ => out.set(k, v)
        }
      }
    }
  }
  out
}
