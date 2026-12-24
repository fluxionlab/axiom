// Whether two conditions can hold of one row at the same time. Only a no is certain: it is said
// where the conditions themselves show it. What is not looked into, such as a condition over a
// relation, may hold.

///|
/// What is said of one row: a condition, and whether it holds or does not.
type Said = (BoolExp, Bool)

///|
/// `type_of` is the type of a column of the row; `None` for what is not one.
fn can_hold_together(
  conditions : Array[BoolExp],
  type_of : (String) -> ScalarType?,
) -> Bool {
  can_all_be(conditions.map(it => (it, true)), [], type_of, Ref(2000))
}

///|
/// `known` has the conditions that are taken apart no further. `steps` bounds the work: a condition
/// with more cases than that is taken to be possible.
fn can_all_be(
  said : Array[Said],
  known : Array[Said],
  type_of : (String) -> ScalarType?,
  steps : Ref[Int32],
) -> Bool {
  if steps.val <= 0 {
    return true
  }
  steps.val -= 1
  let said = said.copy()
  let known = known.copy()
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
        return known_can_be(known, type_of) &&
          [a, b]
          .iter()
          .any(one => can_all_be([..said, (one, holds)], known, type_of, steps))
      (NotExists(target_entity~, join_pairs~, filter~), _) =>
        said.push((Exists(target_entity~, join_pairs~, filter~), !holds))
      _ => known.push((condition, holds))
    }
  }
  known_can_be(known, type_of)
}

///|
fn known_can_be(known : Array[Said], type_of : (String) -> ScalarType?) -> Bool {
  let columns : Map[String, Array[(MatchOp, Bool)]] = Map([])
  for i, one in known {
    if known[:i].iter().any(it => it.0 == one.0 && it.1 != one.1) {
      return false
    }
    if one.0 is Atom(atom) {
      columns.get_or_init(atom.key, () => []).push((atom.op, one.1))
    }
  }
  columns
  .iter()
  .all(column => {
    match type_of(column.0) {
      Some(type_) => column_can_be(column.1, type_)
      None => true
    }
  })
}

///|
/// Whether a column of the type can have a value, or none, of which all of `said` is true.
fn column_can_be(said : Array[(MatchOp, Bool)], type_ : ScalarType) -> Bool {
  if said.iter().all(it => none_can_be(it.0, it.1)) {
    return true
  }
  if said.iter().any(it => only_none(it.0, it.1)) {
    return false
  }
  let mut among : Array[Json]? = if type_ is Boolean {
    Some([Json::boolean(true), Json::boolean(false)])
  } else {
    None
  }
  for one in said {
    let values = match one {
      (Eq(value), true) | (Ne(value), false) => [value.to_json()]
      (In(values), true) | (NotIn(values), false) =>
        values.iter().map(it => it.to_json()).collect()
      _ => continue
    }
    if !values.contains(Json::null()) {
      among = Some(values)
      break
    }
  }
  match among {
    Some(values) =>
      values
      .iter()
      .any(value => said.iter().all(it => value_can_be(value, it, type_)))
    None => !bounds_cross(said, type_)
  }
}

///|
/// Whether a column without a value can be what is said. Of what does not hold it can: it may not
/// hold because there is no value.
fn none_can_be(op : MatchOp, holds : Bool) -> Bool {
  match (op, holds) {
    (IsNull, _) => holds
    (IsNotNull, _) => !holds
    (_, false) | (Ne(_) | NotIn(_), true) => true
    (Eq(value), true) => value.to_json() is Null
    (In(values), true) => values.iter().any(it => it.to_json() is Null)
    (
      Gt(_)
      | Gte(_)
      | Lt(_)
      | Lte(_)
      | Contains(_)
      | StartsWith(_)
      | EndsWith(_),
      true,
    ) => false
  }
}

///|
fn only_none(op : MatchOp, holds : Bool) -> Bool {
  match (op, holds) {
    (IsNull, true) | (IsNotNull, false) => true
    (Eq(value), true) => value.to_json() is Null
    _ => false
  }
}

///|
/// Whether it is not known to be otherwise.
fn value_can_be(
  value : Json,
  said : (MatchOp, Bool),
  type_ : ScalarType,
) -> Bool {
  let order = (other : JsonLiteral) => {
    order_of_values(value, other.to_json(), type_)
  }
  let is_one_of = fn(values : ReadOnlyArray[JsonLiteral]) -> Bool? {
    let orders = values.iter().map(order).collect()
    if orders.contains(Some(0)) {
      Some(true)
    } else if orders.contains(None) {
      None
    } else {
      Some(false)
    }
  }
  let holds : Bool? = match said.0 {
    Eq(other) => order(other).map(it => it == 0)
    Ne(other) => order(other).map(it => it != 0)
    In(others) => is_one_of(others)
    NotIn(others) => is_one_of(others).map(it => !it)
    Gt(other) if type_ != String && type_ != Id =>
      order(other).map(it => it > 0)
    Gte(other) if type_ != String && type_ != Id =>
      order(other).map(it => it >= 0)
    Lt(other) if type_ != String && type_ != Id =>
      order(other).map(it => it < 0)
    Lte(other) if type_ != String && type_ != Id =>
      order(other).map(it => it <= 0)
    IsNull => Some(false)
    IsNotNull => Some(true)
    _ => None
  }
  holds != Some(!said.1)
}

///|
/// Whether the values have to be above one bound and below another that leave none between them.
fn bounds_cross(said : Array[(MatchOp, Bool)], type_ : ScalarType) -> Bool {
  let above = []
  let below = []
  for one in said {
    match one {
      (Gt(value), true) => above.push((value, true))
      (Gte(value), true) => above.push((value, false))
      (Lt(value), false) => above.push((value, false))
      (Lte(value), false) => above.push((value, true))
      (Lt(value), true) => below.push((value, true))
      (Lte(value), true) => below.push((value, false))
      (Gte(value), false) => below.push((value, true))
      (Gt(value), false) => below.push((value, false))
      _ => ()
    }
  }
  above
  .iter()
  .any(low => {
    below
    .iter()
    .any(high => {
      match order_of_values(low.0.to_json(), high.0.to_json(), type_) {
        Some(0) => low.1 || high.1
        // Texts are ordered by the collation of the database.
        Some(order) => order > 0 && type_ != String && type_ != Id
        None => false
      }
    })
  })
}

///|
/// How two literals compare as values of a column of the type; `None` where that is not known from
/// how they are written. Of texts only 0 says which way.
fn order_of_values(a : Json, b : Json, type_ : ScalarType) -> Int32? {
  match (type_, a, b) {
    (String | Id, String(a), String(b)) => Some(a.compare(b))
    (Boolean, True, True) | (Boolean, False, False) => Some(0)
    (Boolean, True, False) => Some(1)
    (Boolean, False, True) => Some(-1)
    (Int | Float | Timestamp, Number(a, ..), Number(b, ..)) =>
      if is_exact(a) && is_exact(b) {
        Some(a.compare(b))
      } else {
        None
      }
    (Decimal(scale~, ..), Number(a, ..), Number(b, ..)) =>
      if is_on_scale(a, scale) && is_on_scale(b, scale) {
        Some(a.compare(b))
      } else {
        None
      }
    _ => None
  }
}

///|
/// A larger number may have been written with digits it does not keep.
fn is_exact(number : Double) -> Bool {
  number.abs() <= 9007199254740992.0
}

///|
/// Whether the column keeps the number as it is written; others are rounded, and two of them may
/// become one.
fn is_on_scale(number : Double, scale : Int32) -> Bool {
  let mut units = number
  for _ in 0..<scale {
    units *= 10.0
  }
  is_exact(units) && (units - units.round()).abs() < 0.000001
}
