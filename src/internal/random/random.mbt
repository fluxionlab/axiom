///|
/// So many bytes from the source the system keeps for keys. At most 256 at a time.
pub fn bytes(length : Int32) -> Bytes {
  guard length >= 0 && length <= 256 else {
    abort("between 0 and 256 random bytes at a time")
  }
  let into = FixedArray::make(length, b'\x00')
  // Without randomness nothing can go on: ids would meet.
  guard fill(into) else { abort("the system gives no random bytes") }
  Bytes::from_array(into[:])
}

///|
/// The id of a new row: 128 random bits. It tells nothing, not even when it was made.
pub fn id() -> String {
  let digits = b"0123456789abcdef"
  let out = StringBuilder()
  for b in bytes(16) {
    out.write_char(digits[b.to_int() >> 4].to_char())
    out.write_char(digits[b.to_int() & 15].to_char())
  }
  out.to_string()
}
