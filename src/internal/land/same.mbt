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

///|
/// `Tables::told_again`.
fn Tables::same_row(
  self : Tables,
  retold : Retold,
  old : @plan.Cells,
  born : Int64,
  new : @plan.Cells,
) -> Bool raise @run.Stop {
  guard self.program.entities.iter().find_first(e => e.name == retold.entity)
    is Some(entity) else {
    raise Broken("there is no entity \{retold.entity}")
  }
  let numbered = match self.program.limits_of(retold.entity) {
    Some(limits) => limits.sequences.map(s => s.0)
    None => []
  }
  for c in entity.columns {
    if c.how is (Caller(_) | Derived | Tail(_, _)) || numbered.contains(c.name) {
      continue
    }
    let (was, now) = (old.get(c.name), new.get(c.name))
    guard (was, now) is (Some(was), Some(now)) else {
      raise Broken("\{retold.entity} comes without its column \{c.name}")
    }
    if same(c.ty, was, now) {
      continue
    }
    guard retold.decided.contains(c.name) else { return false }
    if retold.codes.contains(c.name) {
      continue
    }
    guard c.ty.bare() is Time &&
      (was, now) is (Int(was), Int(now)) &&
      !retold.times.contains(now) &&
      was - born == now - retold.now else {
      return false
    }
  }
  true
}
