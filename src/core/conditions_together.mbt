// Whether conditions show by themselves that one row can meet them all. Only a yes is certain: it is
// said where values are found for the columns of the row with which every condition holds. What
// cannot be told from the declaration, such as a condition over a relation, is no yes.

///|
/// What is said of one row: a condition, and whether it holds or does not.
type Said = (BoolExp, Bool)

///|
/// `column` is the declaration of a column of the row; `None` for what is not one.
fn show_a_row_of_all(
  conditions : Array[BoolExp],
  column : (String) -> Property?,
) -> Bool {
  a_row_is_shown(conditions.map(it => (it, true)), Map([]), column, Ref(2000))
}

///|
/// `known` has what is said of each column so far. `steps` bounds the work: with more cases than that
/// nothing is shown.
fn a_row_is_shown(
  said : Array[Said],
  known : Map[String, Array[(MatchOp, Bool)]],
  column : (String) -> Property?,
  steps : Ref[Int32],
) -> Bool {
  if steps.val <= 0 {
    return false
  }
  steps.val -= 1
  let said = said.copy()
  let known = known.map((_, ops) => ops.copy())
  while said.pop() is Some((condition, holds)) {
    match (condition, holds) {
      (True, true) | (False, false) => ()
      (True, false) | (False, true) => return false
      (Not(inner), _) => said.push((inner, !holds))
      (And(a, b), true) | (Or(a, b), false) => {
        said.push((a, holds))
        said.push((b, holds))
      }
      (And(a, b), false) | (Or(a, b), true) =>
        return [a, b]
          .iter()
          .any(one => {
            a_row_is_shown([..said, (one, holds)], known, column, steps)
          })
      (Atom(atom), _) =>
        known.get_or_init(atom.key, () => []).push((atom.op, holds))
      _ => return false
    }
  }
  known
  .iter()
  .all(one => {
    column(one.0) is Some(property) && a_value_is_shown(one.1, property)
  })
}

///|
/// What a column may have.
priv enum ColumnValue {
  Missing
  Word(String)
  Flag(Bool)
  Amount(DecimalValue)
  /// Some value, of a type whose values are not looked into.
  Something
}

///|
/// Whether there is a value of the column of which all of `said` is true.
fn a_value_is_shown(said : Array[(MatchOp, Bool)], property : Property) -> Bool {
  guard property is { kind: Scalar(type_), collection: false, .. } else {
    return false
  }
  let values = values_to_try(said, type_)
  if property.nullable {
    values.push(Missing)
  }
  values
  .iter()
  .any(value => said.iter().all(it => it.0.holds_of(value, type_) == Some(it.1)))
}

///|
/// The values next to those that are named, and one that is not.
fn values_to_try(
  said : Array[(MatchOp, Bool)],
  type_ : ScalarType,
) -> Array[ColumnValue] {
  let named : Array[Json] = []
  for one in said {
    match one.0 {
      Eq(value) | Ne(value) | Gt(value) | Gte(value) | Lt(value) | Lte(value) =>
        named.push(value.to_json())
      In(values) | NotIn(values) =>
        for value in values {
          named.push(value.to_json())
        }
      _ => ()
    }
  }
  match type_ {
    Boolean => [Flag(true), Flag(false)]
    String | Id => {
      let out = []
      let mut longest = 0
      for value in named {
        if value is String(text) {
          out.push(Word(text))
          longest = longest.max(text.length())
        }
      }
      let (start, middle, end) = (
        StringBuilder(),
        StringBuilder(),
        StringBuilder(),
      )
      for one in said {
        match one {
          (StartsWith(part), true) => start.write_string(part)
          (Contains(part), true) => middle.write_string(part)
          (EndsWith(part), true) => end.write_string(part)
          _ => ()
        }
      }
      let parts = start.to_string() + middle.to_string() + end.to_string()
      out.push(Word(parts))
      out.push(
        Word(
          start.to_string() +
          middle.to_string() +
          "~".repeat(longest + 1) +
          end.to_string(),
        ),
      )
      out
    }
    Int | Timestamp => amounts_to_try(named, type_, 0)
    Decimal(scale~, ..) => amounts_to_try(named, type_, scale)
    Float => amounts_to_try(named, type_, 6)
    _ => [Something]
  }
}

///|
/// The amounts the column keeps that are named, and one unit of `scale` and a whole one beside them.
fn amounts_to_try(
  named : Array[Json],
  type_ : ScalarType,
  scale : Int32,
) -> Array[ColumnValue] {
  try {
    let unit = DecimalValue::from_unscaled_int64(1L, scale)
    let one = DecimalValue::from_int64(1L)
    let near = [DecimalValue::from_int64(0L)]
    for value in named {
      if amount_of(value, type_) is Some(amount) {
        near.push(amount)
      }
    }
    let out = []
    for amount in near {
      for
        value in [
          amount,
          amount.sub(unit),
          amount.add(unit),
          amount.sub(one),
          amount.add(one),
        ] {
        let kept = match type_ {
          Float => true
          Decimal(precision~, scale~) => value.fits_precision(precision, scale)
          _ => value.fits_precision(15, 0)
        }
        if kept {
          out.push(Amount(value))
        }
      }
    }
    out
  } catch {
    _ => []
  }
}

///|
/// `None` for what the declaration does not say the amount of.
fn amount_of(value : Json, type_ : ScalarType) -> DecimalValue? {
  let text = match (value, type_) {
    (String(text), Decimal(..)) => text
    // A larger number may have been written with digits it does not keep.
    (Number(number, ..), _) if number.abs() <= 9007199254740992.0 =>
      number.to_string()
    _ => return None
  }
  Some(DecimalValue::from_string(text)) catch {
    _ => None
  }
}

///|
/// Whether the condition holds of the value; `None` where that is up to the database, or not known.
fn MatchOp::holds_of(
  self : MatchOp,
  value : ColumnValue,
  type_ : ScalarType,
) -> Bool? {
  let is_ = (other : JsonLiteral) => {
    order_to(value, other.to_json(), type_).map(it => it == 0)
  }
  let is_one_of = fn(others : ReadOnlyArray[JsonLiteral]) -> Bool? {
    let answers = others.iter().map(is_).collect()
    if answers.contains(Some(true)) {
      Some(true)
    } else if answers.contains(None) {
      None
    } else {
      Some(false)
    }
  }
  // Texts are ordered by the collation of the database.
  let ordered = fn(other : JsonLiteral, wanted : (Int32) -> Bool) -> Bool? {
    guard value is Amount(_) else { return None }
    order_to(value, other.to_json(), type_).map(wanted)
  }
  // Whether two texts that differ in case alone are told apart is up to the database.
  let has_part = fn(is_in : (String, String) -> Bool, part : String) -> Bool? {
    guard value is Word(text) else { return None }
    if is_in(text, part) {
      Some(true)
    } else if is_in(text.to_lower(), part.to_lower()) {
      None
    } else {
      Some(false)
    }
  }
  match self {
    IsNull => Some(value is Missing)
    IsNotNull => Some(!(value is Missing))
    Eq(other) => is_(other)
    Ne(other) => is_(other).map(it => !it)
    In(others) => is_one_of(others)
    NotIn(others) => is_one_of(others).map(it => !it)
    Gt(other) => ordered(other, it => it > 0)
    Gte(other) => ordered(other, it => it >= 0)
    Lt(other) => ordered(other, it => it < 0)
    Lte(other) => ordered(other, it => it <= 0)
    Contains(part) => has_part((text, part) => text.contains(part), part)
    StartsWith(part) => has_part((text, part) => text.has_prefix(part), part)
    EndsWith(part) => has_part((text, part) => text.has_suffix(part), part)
  }
}

///|
/// How the value compares with a literal; of texts and flags only whether it is 0 means anything.
fn order_to(value : ColumnValue, other : Json, type_ : ScalarType) -> Int32? {
  match (value, other) {
    (Missing, Null) => Some(0)
    (Word(a), String(b)) => Some(a.compare(b))
    (Flag(a), True) => Some(if a { 0 } else { -1 })
    (Flag(a), False) => Some(if a { 1 } else { 0 })
    (Amount(a), _) => amount_of(other, type_).map(b => a.compare(b))
    _ => None
  }
}
