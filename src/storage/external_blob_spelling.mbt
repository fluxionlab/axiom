// What stands for a content outside the database is found by its URI before the content is deleted.
// JSON can write the same URI in many ways ("\/", "\u002f", a JSON text within a JSON text). So that
// it is found, it is stored in one way alone, and what tells it in another one is refused.

///|
/// How often a text is taken for the inside of a JSON string, and read, at most. Nobody writes JSON
/// texts that are that deep in each other.
let most_escapings : Int32 = 40

///|
/// The text that a JSON string has which is written as `text`, or as much of it as is written so. A
/// character that no URI has stands for whatever is no such escape. What is between two escapes is
/// copied as it is, and an escape is longer than what it stands for: to read a text again and again
/// is work on each of its escapes once.
fn unescaped_json(text : String) -> String {
  let out = StringBuilder()
  let length = text.length()
  let mut copied = 0
  let mut i = 0
  while i < length {
    if text.code_unit_at(i) != '\\' || i + 1 == length {
      i += 1
      continue
    }
    out.write_view(text.clamped_view(start=copied, end=i))
    let next = text.code_unit_at(i + 1).to_int()
    i += 2
    let stands_for = match next {
      // u
      117 => {
        let mut code = 0
        let mut digits = 0
        while digits < 4 && i + digits < length {
          let digit = match text.code_unit_at(i + digits).to_int() {
            48..<=57 as c => c - 48
            65..<=70 as c => c - 55
            97..<=102 as c => c - 87
            _ => break
          }
          code = code * 16 + digit
          digits += 1
        }
        if digits == 4 {
          i += 4
          code
        } else {
          32
        }
      }
      // b, f, n, r, t
      98 | 102 | 110 | 114 | 116 => 32
      0xD800..<=0xDBFF => {
        if i < length && text.code_unit_at(i).to_int() is (0xDC00..<=0xDFFF) {
          i += 1
        }
        32
      }
      other => other
    }
    out.write_char(
      if stands_for < 128 {
        stands_for.unsafe_to_char()
      } else {
        ' '
      },
    )
    copied = i
  }
  out.write_view(text.clamped_view(start=copied))
  out.to_string()
}

///|
/// The URIs of external contents that `text` tells however it writes them: to whoever reads it as it
/// is, as JSON, or reads the JSON texts in it.
fn blob_uris_told(text : String) -> Array[String] raise StorageError {
  // One is written out up to its first "/", or has an escape for one of its characters
  guard text.contains("axiom-blob:") || text.contains("\\u00") else {
    return []
  }
  let found = external_blob_uris_in(text)
  let mut text = text
  for _ in 0..<most_escapings {
    guard text.contains("\\") else { return found }
    let next = unescaped_json(text)
    guard next != text else { return found }
    text = next
    for uri in external_blob_uris_in(text) {
      if !found.contains(uri) {
        found.push(uri)
      }
    }
  }
  raise StorageError::InvalidRecord(
    "a text has JSON texts more than \{most_escapings} deep in each other, and it cannot be told whether it refers to an external content",
  )
}

///|
/// As `blob_uris_told`. In bytes, only what is ASCII is read, whatever else is in them.
fn blob_uris_told_by(
  value : @driver.SqlValue,
) -> Array[String] raise StorageError {
  match value {
    Text(text) => blob_uris_told(text)
    Bytes(bytes) => {
      guard bytes.find(b"axiom-blob:") is Some(_) ||
        bytes.find(b"\\u00") is Some(_) else {
        return []
      }
      let text = StringBuilder()
      for byte in bytes {
        text.write_char(byte.to_char())
      }
      blob_uris_told(text.to_string())
    }
    _ => []
  }
}

///|
/// The external content that `value`, which is to be stored in `field`, stands for, where that is
/// declared `ExternalBlobRef`. It is to be stored as `ExternalBlobDescriptor` writes it, not as
/// `value` does. A value that refers to one but is not just that is refused: a field refers to one
/// content or none, and nobody looks for others before they are deleted.
pub fn external_blob_reference(
  field : String,
  value : @driver.SqlValue,
) -> ExternalBlobDescriptor? raise StorageError {
  let text = match value {
    Text(text) => Some(text)
    Bytes(bytes) => utf8_decode_bytes(bytes)
    _ => None
  }
  if text.bind(ExternalBlobDescriptor::parse) is Some(descriptor) {
    return Some(descriptor)
  }
  if blob_uris_told_by(value) is [uri, ..] {
    raise StorageError::InvalidRecord(
      "'\{field}' refers to the external content '\{uri}' within something else: what stands for a content can only be the whole value of a field declared ExternalBlobRef",
    )
  }
  None
}

///|
/// Refuses the text `what`, which goes into a queue, if it refers to an external content and does not
/// write the URI out as the framework does ("\/" instead of "/"): an entry that refers to a content
/// keeps it, and is found by that.
pub fn refuse_blob_uri_written_otherwise(
  what : String,
  text : String,
) -> Unit raise StorageError {
  let written_out = external_blob_uris_in(text)
  for uri in blob_uris_told(text) {
    if !written_out.contains(uri) {
      raise StorageError::InvalidRecord(
        "\{what} refers to the external content '\{uri}' and has escapes in the URI, by which it is not found before the content is deleted: write it as it was read",
      )
    }
  }
}

///|
/// What JSON has for `bytes` that stand for an external content: the text of the descriptor, as for a
/// column of texts. As a list of numbers or in hexadecimal digits the URI is not found.
pub fn external_blob_reference_text(bytes : Bytes) -> String? {
  utf8_decode_bytes(bytes)
  .bind(ExternalBlobDescriptor::parse)
  .map(descriptor => descriptor.to_json_string())
}
