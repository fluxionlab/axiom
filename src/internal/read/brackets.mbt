// How one expression is put into another. Whatever is printed comes in brackets of its own, unless it
// is one word, so nobody has to know what binds tighter than what: the two databases do not agree.

///|
/// In brackets, unless it is one word or has them already.
fn closed(shown : String) -> String {
  if !shown.contains(" ") || in_brackets(shown) {
    shown
  } else {
    "(\{shown})"
  }
}

///|
/// Whether the first bracket is closed by the last. What stands between quotes are no brackets.
fn in_brackets(shown : String) -> Bool {
  guard shown.has_prefix("(") else { return false }
  let mut open = 0
  let mut quote : UInt16? = None
  for i, c in shown.code_units() {
    match quote {
      Some(q) => if c == q { quote = None }
      None =>
        match c {
          '\'' | '"' => quote = Some(c)
          '(' => open += 1
          ')' => {
            open -= 1
            if open == 0 {
              return i == shown.length() - 1
            }
          }
          _ => ()
        }
    }
  }
  false
}

///|
/// A truth. SQLite has no word for one: it takes a column that is called `true` before that.
fn Print::truth(self : Print, b : Bool) -> String {
  match (self.dialect, b) {
    (Postgres, true) => "TRUE"
    (Postgres, false) => "FALSE"
    (Sqlite, true) => "1"
    (Sqlite, false) => "0"
  }
}

///|
/// Whether it holds: a condition that comes to nothing does not. This is never null.
fn Print::holds(self : Print, cond : String) -> String {
  "(\{closed(cond)} IS \{self.truth(true)})"
}

///|
fn Print::fails(self : Print, cond : String) -> String {
  "(\{closed(cond)} IS NOT \{self.truth(true)})"
}

///|
fn negated(cond : String) -> String {
  "(NOT \{closed(cond)})"
}

///|
/// All of these.
fn Print::all(self : Print, conds : ArrayView[String]) -> String {
  self.joined(conds, " AND ", true)
}

///|
/// At least one of these.
fn Print::any(self : Print, conds : ArrayView[String]) -> String {
  self.joined(conds, " OR ", false)
}

///|
/// `none`: what it comes to where there are none.
///
/// A database reads a row of them as one in the other, a thousand deep where there are a thousand,
/// and SQLite goes no deeper than that. Halves of halves are ten deep.
fn Print::joined(
  self : Print,
  conds : ArrayView[String],
  by : String,
  none : Bool,
) -> String {
  match conds {
    [] => self.truth(none)
    [one] => closed(one)
    _ if conds.length() > 32 => {
      let half = conds.length() / 2
      "(\{self.joined(conds[:half], by, none)}\{by}\{self.joined(conds[half:], by, none)})"
    }
    _ => "(\{conds.iter().map(closed).join(by)})"
  }
}
