// The foretold rows by what their columns may come to: whoever looks for those with a key need not go
// through all there are.

///|
/// It may name rows that are not looked for, and never leaves one out that is. So whoever asks still has to
/// look at each of them.
priv struct ByValue {
  /// How many rows there are, each by its number, and which number a row has.
  rows : Array[@plan.RowKey]
  nth : Map[@plan.RowKey, Int32]
  /// Those that may have this in the column. Under none are those of which that cannot be told.
  may : Map[(String, String, String?), Array[Int32]]
  /// The columns that stand in a key, by the entity: nothing else is looked for.
  columns : Map[String, Array[String]]
}

///|
fn ByValue::new() -> ByValue {
  { rows: [], nth: Map([]), may: Map([]), columns: Map([]), }
}

///|
fn ByValue::clear(self : ByValue) -> Unit {
  self.rows.clear()
  self.nth.clear()
  self.may.clear()
}

///|
/// What a value is found under: the same for two that are equal. None where it is of a kind of which that
/// is not said here.
fn word_of(value : @plan.Value) -> String? {
  match value {
    Null => Some("null")
    Text(s) => Some("text \{s}")
    Int(n) => Some("int \{n}")
    Bool(b) => Some("bool \{b}")
    _ => None
  }
}

///|
fn ByValue::keyed(
  self : ByValue,
  program : @plan.Program,
  entity : String,
) -> Array[String] {
  self.columns.get_or_init(entity, () => {
    let out = []
    if program.limits_of(entity) is Some(limits) {
      for key in limits.keys {
        for column in key.columns {
          if !out.contains(column) {
            out.push(column)
          }
        }
      }
    }
    out
  })
}

///|
/// One more row. `has`: all it may have now, or none where that is not known.
fn ByValue::add(
  self : ByValue,
  program : @plan.Program,
  row : @plan.RowKey,
  has : Array[@plan.Cells?],
) -> Unit {
  guard !self.nth.contains(row) else { return }
  self.nth[row] = self.rows.length()
  self.rows.push(row)
  for cells in has {
    self.has(program, row, cells)
  }
}

///|
/// The row may have these as well. One that is not among them is nobody's concern.
fn ByValue::has(
  self : ByValue,
  program : @plan.Program,
  row : @plan.RowKey,
  cells : @plan.Cells?,
) -> Unit {
  guard self.nth.contains(row) else { return }
  for column in self.keyed(program, row.entity) {
    self.comes_to(program, row, column, cells.bind(c => c.get(column)))
  }
}

///|
/// The column of the row may come to this, or, where there is none, to anything.
fn ByValue::comes_to(
  self : ByValue,
  program : @plan.Program,
  row : @plan.RowKey,
  column : String,
  value : @plan.Value?,
) -> Unit {
  guard self.nth.get(row) is Some(nth) &&
    self.keyed(program, row.entity).contains(column) else {
    return
  }
  let under = self.may.get_or_init((row.entity, column, value.bind(word_of)), () => {
    []
  })
  if under.last() != Some(nth) {
    under.push(nth)
  }
}

///|
/// Those that may have all of this, by their numbers, in the order they came. They are looked for by the
/// column that leaves the fewest.
fn ByValue::who_may(
  self : ByValue,
  entity : String,
  columns : Array[String],
  of : @plan.Cells,
) -> Array[Int32] {
  let mut best : (Array[Int32], Array[Int32])? = None
  for column in columns {
    let word = word_of(of.get(column).unwrap_or(Null))
    let under = (word : String?) => {
      self.may.get((entity, column, word)).unwrap_or([])
    }
    // One of a kind that is not told apart is under none, and so is whatever equals it.
    let told = if word is None { [] } else { under(word) }
    let untold = under(None)
    let many = told.length() + untold.length()
    if !(best is Some((a, b)) && a.length() + b.length() <= many) {
      best = Some((told, untold))
    }
  }
  guard best is Some((told, untold)) else {
    return Array::makei(self.rows.length(), i => i)
  }
  let out = [..told, ..untold]
  out.sort()
  out.dedup()
  out
}
