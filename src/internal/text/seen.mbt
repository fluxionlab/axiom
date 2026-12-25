///|
/// Nothing of it is seen: spaces of every kind, and characters that only steer how others are shown.
pub fn is_blank(text : String) -> Bool {
  text.iter().all(c => is_unseen(c))
}

///|
/// A name or a value that stands in one line, is seen, and shows everything that is in it.
pub fn is_plain(text : String) -> Bool {
  !is_blank(text) && !has_half_pair(text) && !text.iter().any(hides)
}

///|
/// `text` between two of `quote`, in one line: whoever wrote it cannot make it look as if it had ended
/// or as if a new line had begun, and what cannot be seen is told by its number.
pub fn quoted(text : String, quote~ : Char = '"') -> String {
  escaped(text, c => c == quote || c == '\\') |> between(quote)
}

///|
/// `text` in one line, with what cannot be seen told by its number.
pub fn one_line(text : String) -> String {
  escaped(text, _ => false)
}

///|
fn between(text : String, quote : Char) -> String {
  "\{quote}\{text}\{quote}"
}

///|
fn escaped(text : String, ends : (Char) -> Bool) -> String {
  let out = StringBuilder()
  for i in 0..<text.length() {
    if is_half_pair_at(text, i) {
      out.write_string("\\u{\{hex(text.code_unit_at(i).to_int())}}")
      continue
    }
    guard text.get_char(i) is Some(c) else { continue }
    if ends(c) {
      out.write_char('\\')
      out.write_char(c)
    } else if c == '\n' {
      out.write_string("\\n")
    } else if hides(c) {
      out.write_string("\\u{\{hex(c.to_int())}}")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn hex(n : Int32) -> String {
  n.to_string(radix=16)
}

///|
fn is_unseen(c : Char) -> Bool {
  hides(c) ||
  (match c {
    ' ' | '\u{A0}' | '\u{1680}' | '\u{2000}'..<='\u{200A}' => true
    '\u{200C}'..<='\u{200D}' | '\u{202F}' | '\u{205F}' => true
    '\u{2800}' | '\u{3000}' => true
    _ => false
  })
}

///|
/// It breaks the line, or changes how what stands around it is shown without being seen itself. The
/// two joiners do not count: some words and signs are spelt with them.
fn hides(c : Char) -> Bool {
  match c {
    '\u{0}'..<='\u{1F}' | '\u{7F}'..<='\u{9F}' | '\u{AD}' | '\u{34F}' => true
    '\u{61C}' | '\u{115F}'..<='\u{1160}' | '\u{17B4}'..<='\u{17B5}' => true
    '\u{180B}'..<='\u{180E}' | '\u{200B}' | '\u{200E}'..<='\u{200F}' => true
    '\u{2028}'..<='\u{202E}' | '\u{2060}'..<='\u{206F}' | '\u{3164}' => true
    '\u{FEFF}' | '\u{FFA0}' | '\u{FFF9}'..<='\u{FFFB}' => true
    '\u{E0000}'..<='\u{E007F}' => true
    _ => false
  }
}
