///|
/// Whether `text` has half of a surrogate pair without the other half. Such
/// text has no form in UTF-8, so no database holds it, and `@utf8.encode` ends
/// a native process on it.
#cfg(target="js")
pub fn has_half_pair(text : String) -> Bool {
  !js_is_well_formed(text)
}

///|
#cfg(target="js")
extern "js" fn js_is_well_formed(text : String) -> Bool =
  #| (text) => text.isWellFormed()

///|
/// Whether `text` has half of a surrogate pair without the other half. Such
/// text has no form in UTF-8, so no database holds it, and `@utf8.encode` ends
/// a native process on it.
#cfg(not(target="js"))
pub fn has_half_pair(text : String) -> Bool {
  let end = text.length()
  for i = 0; i < end; {
    if !text.unsafe_get(i).is_surrogate() {
      continue i + 1
    }
    if !is_pair_at(text, i) {
      return true
    }
    continue i + 2
  }
  false
}

///|
/// Whether a whole surrogate pair begins at `i`.
fn is_pair_at(text : String, i : Int32) -> Bool {
  i >= 0 &&
  i + 1 < text.length() &&
  text.unsafe_get(i).is_leading_surrogate() &&
  text.unsafe_get(i + 1).is_trailing_surrogate()
}

///|
/// Whether the code unit at `i` is half of a surrogate pair without the other.
pub fn is_half_pair_at(text : String, i : Int32) -> Bool {
  text.unsafe_get(i).is_surrogate() &&
  !is_pair_at(text, i) &&
  !is_pair_at(text, i - 1)
}

///|
/// `text` with U+FFFD for each half of a surrogate pair. For the text of an
/// error, which is written to logs and to the database to tell what happened;
/// never for a value, which would become another.
pub fn without_half_pairs(text : String) -> String {
  if !has_half_pair(text) {
    return text
  }
  let out = StringBuilder()
  let mut from = 0
  for i in 0..<text.length() {
    if is_half_pair_at(text, i) {
      out.write_string(text.unsafe_substring(start=from, end=i))
      out.write_char('\u{FFFD}')
      from = i + 1
    }
  }
  out.write_string(text.unsafe_substring(start=from, end=text.length()))
  out.to_string()
}
