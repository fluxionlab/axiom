///|
/// Encodes a MoonBit UTF-16 `String` into UTF-8 bytes deterministically across native, js, and wasm-gc targets.
fn string_to_utf8_bytes(input : String) -> Array[Byte] {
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
  out
}

///|
fn rotr32(x : UInt32, n : Int32) -> UInt32 {
  (x >> n) | (x << (32 - n))
}

///|
fn uint32_to_hex8(v : UInt32) -> String {
  let hex = "0123456789abcdef"
  let buf = StringBuilder()
  for shift_idx = 7; shift_idx >= 0; shift_idx = shift_idx - 1 {
    let nibble = ((v >> (shift_idx * 4)) & 0xFU).reinterpret_as_int()
    buf.write_char(hex.code_unit_at(nibble).to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
/// Computes standard FIPS 180-4 SHA-256 over the UTF-8 encoding of `input`,
/// returning a 64-character lowercase hexadecimal digest. Pure MoonBit (zero FFI).
pub fn sha256_hex(input : String) -> String {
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
  let msg = string_to_utf8_bytes(input)
  let bit_len : UInt64 = msg.length().to_uint64() * 8UL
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
      let s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
      let s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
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
      let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = h + s1 + ch + k[i] + w[i]
      let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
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
  out.write_string(uint32_to_hex8(h0))
  out.write_string(uint32_to_hex8(h1))
  out.write_string(uint32_to_hex8(h2))
  out.write_string(uint32_to_hex8(h3))
  out.write_string(uint32_to_hex8(h4))
  out.write_string(uint32_to_hex8(h5))
  out.write_string(uint32_to_hex8(h6))
  out.write_string(uint32_to_hex8(h7))
  out.to_string()
}

///|
/// What is left to write, the next at the end.
priv enum CanonicalPart {
  Written(String)
  Value(Json)
}

///|
/// Without a call for each level: `value` may be of any depth.
fn write_canonical_json(buf : StringBuilder, value : Json) -> Unit {
  let rest = [Value(value)]
  while rest.pop() is Some(part) {
    match part {
      Written(text) => buf.write_string(text)
      Value(Array(items)) => {
        buf.write_char('[')
        rest.push(Written("]"))
        for i = items.length() - 1; i >= 0; i = i - 1 {
          rest.push(Value(items[i]))
          if i > 0 {
            rest.push(Written(","))
          }
        }
      }
      Value(Object(fields)) => {
        let sorted = fields.to_array()
        sorted.sort_by((a, b) => a.0.lexical_compare(b.0))
        buf.write_char('{')
        rest.push(Written("}"))
        for i = sorted.length() - 1; i >= 0; i = i - 1 {
          let (key, field) = sorted[i]
          rest.push(Value(field))
          rest.push(Written(":"))
          rest.push(Written(@text.json_text(Json::string(key))))
          if i > 0 {
            rest.push(Written(","))
          }
        }
      }
      Value(scalar) => write_canonical_scalar(buf, scalar)
    }
  }
}

///|
fn write_canonical_scalar(buf : StringBuilder, value : Json) -> Unit {
  match value {
    Null => buf.write_string("null")
    True => buf.write_string("true")
    False => buf.write_string("false")
    Number(n, ..) =>
      if n.is_nan() {
        buf.write_string("\"[NaN]\"")
      } else if n.is_inf() {
        if n > 0.0 {
          buf.write_string("\"[Infinity]\"")
        } else {
          buf.write_string("\"[-Infinity]\"")
        }
      } else if n == 0.0 {
        buf.write_string("0")
      } else if n.floor() == n &&
        n >= -9007199254740991.0 &&
        n <= 9007199254740991.0 {
        buf.write_string(n.to_int64().to_string())
      } else {
        buf.write_string(n.to_string())
      }
    String(s) => buf.write_string(@text.json_text(Json::string(s)))
    Array(_) | Object(_) => ()
  }
}

///|
/// Serializes a `Json` value into canonical compact JSON with lexicographically sorted
/// object keys and deterministic numeric formatting across `native`, `js`, and `wasm-gc` targets.
/// Half a surrogate pair is written as it is; a database refuses such text.
pub fn canonical_json_stringify(value : Json) -> String {
  let buf = StringBuilder()
  write_canonical_json(buf, value)
  buf.to_string()
}

///|
/// Computes the deterministic SHA-256 hex digest of a `Json` value's canonical representation.
pub fn sha256_canonical_json(value : Json) -> String {
  sha256_hex(canonical_json_stringify(value))
}
