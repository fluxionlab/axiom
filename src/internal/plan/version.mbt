// A version of a row as text: which row, and how often it was written. It goes out with a page and comes
// back with what was done there.

///|
pub fn version_text(id : String, version : Int32) -> String {
  "\{version}.\{id}"
}

///|
/// The row and its version; none where the text is not one that was handed out.
pub fn version_of(text : String) -> (String, Int32)? {
  guard text.find(".") is Some(at) else { return None }
  let id = text[at + 1:].to_owned()
  let version = @string.parse_int(text[:at], radix=10) catch {
    _ => return None
  }
  // Said in one way only: neither `+1` nor `01`.
  guard version > 0 && !id.is_empty() && version_text(id, version) == text else {
    return None
  }
  Some((id, version))
}
