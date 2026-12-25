// Whether conditions show by themselves that one row can meet them all. Only a yes is certain: it is
// said where values are found for the columns of the row with which every condition holds. What
// cannot be told from the declaration, such as a condition over a relation, is no yes.

///|
/// What is said of one row: a condition, and whether it holds or does not.
type Said = (BoolExp, Bool)

///|
/// Of the conditions `terms` one is to hold, or not to hold: those before `next` have been tried.
/// `said` is what else is left to look at, and `known` what is said of each column so far.
priv struct Choice {
  terms : Array[BoolExp]
  holds : Bool
  mut next : Int32
  said : Array[Said]
  known : Map[String, Array[(MatchOp, Bool)]]
}

///|
/// How much is looked at, in conditions and in values tried: conditions with more choices than that
/// show nothing.
const MOST_WORK = 1000000

///|
/// `column` is the declaration of a column of the row; `None` for what is not one. A list of
/// conditions may have any length, so the choices are kept here, not in calls.
fn show_a_row_of_all(
  conditions : Array[BoolExp],
  column : (String) -> Property?,
) -> Bool {
  let work = Ref(MOST_WORK)
  let choices = [
    {
      terms: [True],
      holds: true,
      next: 0,
      said: conditions.map(it => (it, true)),
      known: Map([]),
    },
  ]
  while choices.last() is Some(choice) {
    if choice.next >= choice.terms.length() {
      let _ = choices.pop()
      continue
    }
    let term = choice.terms[choice.next]
    choice.next += 1
    let said = [..choice.said, (term, choice.holds)]
    let known = choice.known.map((_, ops) => {
      work.val -= ops.length()
      ops.copy()
    })
    work.val -= said.length()
    if work.val <= 0 {
      return false
    }
    let outcome = next_choice(said, known)
    // What cannot be met already is not gone on with.
    if outcome is Unmet ||
      !known
      .iter()
      .all(one => {
        column(one.0) is Some(property) &&
        a_value_is_shown(one.1, property, work)
      }) {
      continue
    }
    match outcome {
      Open(terms, holds) =>
        choices.push({ terms, holds, next: 0, said, known, })
      _ => return true
    }
  }
  false
}

///|
priv enum Outcome {
  /// One of these is to hold, or not to hold.
  Open(Array[BoolExp], Bool)
  /// All there was to look at is in `known`.
  Settled
  /// It cannot be met, or that is not known.
  Unmet
}

///|
/// Takes what has to be from `said` to `known`, up to the first choice.
fn next_choice(
  said : Array[Said],
  known : Map[String, Array[(MatchOp, Bool)]],
) -> Outcome {
  while said.pop() is Some((condition, holds)) {
    match (condition, holds) {
      (True, true) | (False, false) => ()
      (True, false) | (False, true) => return Unmet
      (Not(inner), _) => said.push((inner, !holds))
      (And(_, _), true) | (Or(_, _), false) =>
        for term in condition.terms() {
          said.push((term, holds))
        }
      (And(_, _), false) | (Or(_, _), true) =>
        return Open(condition.terms(), holds)
      (Atom(atom), _) =>
        known.get_or_init(atom.key, () => []).push((atom.op, holds))
      _ => return Unmet
    }
  }
  Settled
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
fn a_value_is_shown(
  said : Array[(MatchOp, Bool)],
  property : Property,
  work : Ref[Int32],
) -> Bool {
  guard property is { kind: Scalar(type_), collection: false, .. } else {
    return false
  }
  let is_one = fn(value : ColumnValue) -> Bool {
    for one in said {
      let (op, holds) = one
      work.val -= if op is (In(others) | NotIn(others)) {
        others.length() + 1
      } else {
        1
      }
      if work.val <= 0 || op.holds_of(value, type_) != Some(holds) {
        return false
      }
    }
    true
  }
  (property.nullable && is_one(Missing)) || a_value_to_try(said, type_, is_one)
}

///|
/// Whether `is_one` is true of a value next to those that are named, or of one that is not.
fn a_value_to_try(
  said : Array[(MatchOp, Bool)],
  type_ : ScalarType,
  is_one : (ColumnValue) -> Bool,
) -> Bool {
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
    Boolean => is_one(Flag(true)) || is_one(Flag(false))
    String | Id => {
      let mut longest = 0
      for value in named {
        if value is String(text) {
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
      let before = start.to_string() + middle.to_string()
      let end = end.to_string()
      is_one(Word(before + "~".repeat(longest + 1) + end)) ||
      is_one(Word(before + end)) ||
      named.iter().any(value => value is String(text) && is_one(Word(text)))
    }
    Int | Timestamp => an_amount_to_try(named, type_, 0, is_one)
    Decimal(scale~, ..) => an_amount_to_try(named, type_, scale, is_one)
    Float => an_amount_to_try(named, type_, 6, is_one)
    _ => is_one(Something)
  }
}

///|
/// The amounts the column keeps that are named, and one unit of `scale` and a whole one beside them.
fn an_amount_to_try(
  named : Array[Json],
  type_ : ScalarType,
  scale : Int32,
  is_one : (ColumnValue) -> Bool,
) -> Bool {
  try {
    let unit = DecimalValue::from_unscaled_int64(1L, scale)
    let one = DecimalValue::from_int64(1L)
    let zero = DecimalValue::from_int64(0L)
    let beside = [zero, unit.neg(), unit, one.neg(), one]
    let next_to = fn(amount : DecimalValue) -> Bool {
      beside
      .iter()
      .any(step => {
        let value = amount.add(step)
        let kept = match type_ {
          Float => true
          Decimal(precision~, scale~) => value.fits_precision(precision, scale)
          _ => value.fits_precision(15, 0)
        }
        kept && is_one(Amount(value))
      })
    }
    next_to(zero) ||
    named
    .iter()
    .any(value => amount_of(value, type_) is Some(it) && next_to(it))
  } catch {
    _ => false
  }
}

///|
/// `None` for what the declaration does not say the amount of.
fn amount_of(value : Json, type_ : ScalarType) -> DecimalValue? {
  let text = match (value, type_) {
    (String(text), Decimal(..)) => text
    // Such a column is compared with the number that is written, not with the float nearest to it.
    (Number(number, repr~), Decimal(..)) =>
      match @text.without_exponent(@text.number_text(number, repr)) {
        Some(text) => text
        None => return None
      }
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
