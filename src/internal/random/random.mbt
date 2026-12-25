///|
/// So many bytes from the source the system keeps for keys. At most 256 at a time.
pub fn bytes(length : Int32) -> Bytes {
  guard length >= 0 && length <= 256 else {
    abort("between 0 and 256 random bytes at a time")
  }
  let into = FixedArray::make(length, b'\x00')
  // Without randomness nothing can go on: ids would meet, and codes could be guessed.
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

///|
/// So many characters out of `among`, each as likely as any other. None where `among` has fewer than
/// two different ones, or one of them twice.
pub fn code(length : Int32, among : String) -> String? {
  let letters = among.to_array()
  let seen : Map[Char, Unit] = Map([])
  for c in letters {
    seen[c] = ()
  }
  guard length > 0 &&
    letters.length() >= 2 &&
    letters.length() <= 256 &&
    seen.length() == letters.length() else {
    return None
  }
  // Bytes beyond the last whole round are thrown away: else the first letters would come more often.
  let most = 256 - 256 % letters.length()
  let out = StringBuilder()
  let mut got = 0
  while got < length {
    for b in bytes(64) {
      if got < length && b.to_int() < most {
        out.write_char(letters[b.to_int() % letters.length()])
        got += 1
      }
    }
  }
  Some(out.to_string())
}
