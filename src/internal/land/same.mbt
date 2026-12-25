///|
/// Whether two values of this type are one. JSON is, whichever way its numbers are written and its
/// names are ordered; everything else as it stands.
fn same(ty : @plan.TypePlan, a : @plan.Value, b : @plan.Value) -> Bool {
  if a == b {
    return true
  }
  match (ty.bare(), a, b) {
    (Json, Text(x), Text(y)) => {
      let (x, y) = (
        @text.parse_json(x) catch {
          _ => return false
        },
        @text.parse_json(y) catch {
          _ => return false
        },
      )
      same_json(x, y)
    }
    (List(t), Many(x), Many(y)) =>
      x.length() == y.length() &&
      x.iter().zip(y.iter()).all(p => same(t, p.0, p.1))
    (Record(cells), One(x), One(y)) =>
      x.length() == y.length() &&
      cells
      .iter()
      .all(c => {
        match (x.get(c.0), y.get(c.0)) {
          (Some(v), Some(w)) => same(c.1, v, w)
          (None, None) => true
          _ => false
        }
      })
    _ => false
  }
}

///|
fn same_json(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Number(x, repr=p), Number(y, repr=q)) => exactly(x, p) == exactly(y, q)
    (Array(x), Array(y)) =>
      x.length() == y.length() &&
      x.iter().zip(y.iter()).all(p => same_json(p.0, p.1))
    (Object(x), Object(y)) =>
      x.length() == y.length() &&
      x.iter().all(p => y.get(p.0) is Some(v) && same_json(p.1, v))
    _ => a == b
  }
}

///|
/// The number without the ways to write it: whether it is below zero, its digits, and where the
/// point is.
fn exactly(n : Double, repr : String?) -> (Bool, String, Int64)? {
  match @text.number_of_text(@text.number_text(n, repr)) {
    Some((_, "0", _)) => Some((false, "0", 0L))
    other => other
  }
}
