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
    (Record(record), One(x), One(y)) =>
      x.length() == y.length() &&
      record.items
      .iter()
      .all(i => {
        match (x.get(i.name), y.get(i.name)) {
          (Some(v), Some(w)) => same(i.ty, v, w)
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
    (Number(x, repr=p), Number(y, repr=q)) => same_number(x, p, y, q)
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
/// Whether two numbers of JSON are one, whatever a floating point number makes of them. Those that
/// cannot be taken apart are one only if they are written alike.
fn same_number(
  x : Double,
  written_x : String?,
  y : Double,
  written_y : String?,
) -> Bool {
  let text = (n : Double, written : String?) => {
    match written {
      Some(t) => t
      None => @text.number_text(n, None)
    }
  }
  let (a, b) = (text(x, written_x), text(y, written_y))
  match (@text.number_of_text(a), @text.number_of_text(b)) {
    (Some((_, "0", _)), Some((_, "0", _))) => true
    (Some(a), Some(b)) => a == b
    _ => a == b
  }
}
