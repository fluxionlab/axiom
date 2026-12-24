// The words of a SQL statement as SQLite or PostgreSQL reads them.

///|
/// A lexical unit of a SQL statement: characters `start` to `end` of its text.
priv struct SqlToken {
  kind : SqlTokenKind
  start : Int32
  end : Int32
}

///|
priv enum SqlTokenKind {
  /// Letters, digits, `_`, `$` and whatever is not ASCII: a keyword, a name or a
  /// number.
  Word(String)
  /// A name in double quotes, and in SQLite in backquotes or brackets, without
  /// them.
  Quoted(String)
  /// Text in single quotes, without them.
  Literal(String)
  Symbol(Char)
}

///|
fn sql_text(chars : ArrayView[Char]) -> String {
  let out = StringBuilder()
  for c in chars {
    out.write_char(c)
  }
  out.to_string()
}

///|
/// The tokens of a statement; comments are between them. `None` if a quotation or
/// a comment does not end. Nothing else in this package may look for quotations,
/// comments or parentheses in SQL by itself.
fn sql_tokens(
  chars : Array[Char],
  dialect~ : @driver.Dialect = Sqlite,
) -> Array[SqlToken]? {
  let n = chars.length()
  let out : Array[SqlToken] = []
  let is_word = c => is_ident_char(c) || c == '$' || c.to_int() >= 0x80
  let sqlite = dialect is Sqlite
  let mut i = 0
  while i < n {
    let c = chars[i]
    let start = i
    if c is (' ' | '\t' | '\n' | '\r' | '\u{0C}') {
      i = i + 1
    } else if c == '-' && i + 1 < n && chars[i + 1] == '-' {
      while i < n && chars[i] != '\n' {
        i = i + 1
      }
    } else if c == '/' && i + 1 < n && chars[i + 1] == '*' {
      i = i + 2
      while i + 1 < n && !(chars[i] == '*' && chars[i + 1] == '/') {
        i = i + 1
      }
      guard i + 1 < n else { return None }
      i = i + 2
    } else if !sqlite && c is ('E' | 'e') && i + 1 < n && chars[i + 1] == '\'' {
      // PostgreSQL text with backslashes.
      let text = StringBuilder()
      i = i + 2
      while i < n {
        if chars[i] == '\\' && i + 1 < n {
          i = i + 1
          text.write_char(
            match chars[i] {
              'n' => '\n'
              'r' => '\r'
              't' => '\t'
              other => other
            },
          )
        } else if chars[i] == '\'' {
          guard i + 1 < n && chars[i + 1] == '\'' else { break }
          i = i + 1
          text.write_char('\'')
        } else {
          text.write_char(chars[i])
        }
        i = i + 1
      }
      guard i < n else { return None }
      i = i + 1
      out.push({ kind: Literal(text.to_string()), start, end: i, })
    } else if c is ('\'' | '"') || (sqlite && c is ('`' | '[')) {
      let close = if c == '[' { ']' } else { c }
      let text = StringBuilder()
      i = i + 1
      while i < n {
        if chars[i] == close {
          if close != ']' && i + 1 < n && chars[i + 1] == close {
            i = i + 1
          } else {
            break
          }
        }
        text.write_char(chars[i])
        i = i + 1
      }
      guard i < n else { return None }
      i = i + 1
      let text = text.to_string()
      let kind = if c == '\'' { Literal(text) } else { Quoted(text) }
      out.push({ kind, start, end: i, })
    } else if is_word(c) {
      while i < n && is_word(chars[i]) {
        i = i + 1
      }
      out.push({ kind: Word(sql_text(chars[start:i])), start, end: i, })
    } else {
      i = i + 1
      out.push({ kind: Symbol(c), start, end: i, })
    }
  }
  Some(out)
}

///|
fn SqlToken::is_keyword(self : SqlToken, keywords : Array[String]) -> Bool {
  self.kind is Word(word) && keywords.contains(ascii_to_upper(word))
}

///|
/// The name a token can be, in lower case: SQLite does not tell names apart by
/// the case of ASCII letters, and takes text in single quotes for a name in some
/// places.
fn SqlToken::name(self : SqlToken) -> String? {
  match self.kind {
    Word(name) | Quoted(name) | Literal(name) => Some(ascii_to_lower(name))
    Symbol(_) => None
  }
}

///|
/// Whether one of `names`, in lower case, is among `tokens`.
fn sql_mentions(tokens : ArrayView[SqlToken], names : Array[String]) -> Bool {
  tokens.iter().any(token => token.name() is Some(name) && names.contains(name))
}

///|
/// Whether `tokens` are the keywords `words` and nothing else.
fn sql_is_keywords(tokens : ArrayView[SqlToken], words : Array[String]) -> Bool {
  tokens.length() == words.length() &&
  (0).until(words.length()).all(i => tokens[i].is_keyword([words[i]]))
}

///|
/// Where the parenthesis that `tokens[open]` opens is closed.
fn sql_group_end(tokens : ArrayView[SqlToken], open : Int32) -> Int32? {
  let mut depth = 0
  for i in open..<tokens.length() {
    match tokens[i].kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      _ => ()
    }
    if depth == 0 {
      return if i > open { Some(i) } else { None }
    }
  }
  None
}

///|
/// Whether `tokens`, from `(` on, end where that parenthesis closes.
fn sql_is_one_group(tokens : ArrayView[SqlToken]) -> Bool {
  !tokens.is_empty() && sql_group_end(tokens, 0) == Some(tokens.length() - 1)
}

///|
/// Where the first of `keywords` is that is in no parentheses, from `from` on.
fn sql_find_keyword(
  tokens : ArrayView[SqlToken],
  keywords : Array[String],
  from~ : Int32 = 0,
) -> Int32? {
  let mut depth = 0
  for i, token in tokens {
    match token.kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      _ =>
        if depth == 0 && i >= from && token.is_keyword(keywords) {
          return Some(i)
        }
    }
  }
  None
}

///|
/// `tokens` where commas in no parentheses part them.
fn sql_split_at_commas(
  tokens : ArrayView[SqlToken],
) -> Array[ArrayView[SqlToken]] {
  let out : Array[ArrayView[SqlToken]] = []
  let mut depth = 0
  let mut start = 0
  for i, token in tokens {
    match token.kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      Symbol(',') if depth == 0 => {
        out.push(tokens[start:i])
        start = i + 1
      }
      _ => ()
    }
  }
  if start < tokens.length() {
    out.push(tokens[start:])
  }
  out.filter(part => !part.is_empty())
}

///|
/// The words that end the type of a column: each begins a constraint of it.
let sql_column_constraint_words : Array[String] = [
  "CONSTRAINT", "DEFAULT", "NULL", "NOT", "PRIMARY", "UNIQUE", "CHECK", "REFERENCES",
  "DEFERRABLE", "COLLATE", "GENERATED", "AS", "AUTO_INCREMENT", "AUTOINCREMENT",
]

///|
/// Whether the statement that makes an index makes a unique one.
fn sql_index_is_unique(definition : String, dialect : @driver.Dialect) -> Bool {
  sql_tokens(definition.to_array(), dialect~) is Some([_, second, ..]) &&
  second.is_keyword(["UNIQUE"])
}
