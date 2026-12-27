///|
let bad_value : @plan.RefusalPlan = { code: "bad_value", status: 422, }

///|
/// What is wrong with the payload by itself: an item outside the bounds of its type is the caller's
/// fault, one of another type that of whoever calls the engine. `kept`: it was put down before, and what is
/// personal in it may have been erased since; the rest is done without it.
async fn Work::payload_holds(
  self : Work,
  name : String,
  items : Array[@plan.ItemPlan],
  checks : Array[@plan.CheckPlan],
  cells : @plan.Cells,
  kept~ : Bool,
) -> Unit {
  let wrong = (field : String, rule : String, limit : Int32?) => {
    @run.Stop::Refused(bad_value, at=name, about=Some({ field, rule, limit, }))
  }
  for column, _ in cells {
    guard items.iter().any(i => i.name == column) else {
      raise @run.Stop::Broken("\{name} has no \{column}")
    }
  }
  for item in items {
    guard cells.get(item.name) is Some(value) else {
      raise @run.Stop::Broken("\{name}: \{item.name} is not given")
    }
    match fault(item.ty, value, kept) {
      Fits => ()
      Outside(rule, limit) => raise wrong(item.name, rule, limit)
      Other =>
        raise @run.Stop::Broken("\{name}.\{item.name} is not of its type")
    }
    if !item.repeats && value is Many(_) && item.whose is Some(_) {
      let ids = []
      ids_in(value, [], ids)
      let seen = Map([])
      for id in ids {
        if seen.contains(id) {
          raise @run.Stop::Refused(
            { code: "named_twice", status: 409, },
            at="\{name}.\{item.name}",
            about=None,
          )
        }
        seen[id] = ()
      }
    }
  }
  self.checks_of_payload(name, checks, cells, under_locks=false)
  for item in items {
    if item.ty.innermost() is Record(record) {
      for one in records_in(cells.get(item.name).unwrap_or(Null)) {
        self.payload_holds(
          "\{name}.\{item.name}",
          record.items,
          record.checks,
          one,
          kept~,
        )
      }
    }
  }
}

///|
/// He has said of each item that asks for it which version of the row he has looked at, and of no other
/// item. Where he has not, nothing would be compared and nobody be told: that is refused like an item
/// that is left out. So is what is no version, or is one of another row than he names.
fn versions_told(
  name : String,
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
  seen : Map[String, String],
) -> Map[@plan.RowKey, Int32] raise @run.Stop {
  for item, _ in seen {
    guard items.iter().any(i => i.name == item && i.seen) else {
      raise Broken("\{name}.\{item} asks for no version (seen=)")
    }
  }
  let out : Map[@plan.RowKey, Int32] = Map([])
  for item in items {
    guard item.seen else { continue }
    let wrong = (rule : String) => {
      @run.Stop::Refused(
        bad_value,
        at=name,
        about=Some({ field: "seen.\{item.name}", rule, limit: None, }),
      )
    }
    guard seen.get(item.name) is Some(text) else { raise wrong("required") }
    guard @plan.version_of(text) is Some((id, version)) else {
      raise wrong("version")
    }
    guard item.ty.points_to() is Some(entity) &&
      cells.get(item.name) is Some(Text(named)) else {
      raise Broken("\{name}: \{item.name} does not name one row")
    }
    guard id == named else { raise wrong("version_of_the_row") }
    // Two items may name one row, and he can have looked at one version of it only.
    guard out.get({ entity, id, }).unwrap_or(version) == version else {
      raise wrong("version")
    }
    out[{ entity, id, }] = version
  }
  out
}

///|
/// A row that may be anybody's has to be there where it was said what the answer is if it is not. It
/// is asked under the locks: nobody takes it away any more. Whether one is there that has to be his is
/// told by `whose`, and in the same words as whether it is his.
async fn Work::rows_are_there(
  self : Work,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
) -> Unit {
  for p in ask.placed() {
    guard p.item.missing is Some(missing) &&
      p.item.ty.innermost().points_to() is Some(entity) else {
      continue
    }
    let ids = []
    ids_in(One(cells), p.names, ids)
    for id in ids {
      let row : @plan.RowKey = { entity, id, }
      let there = self.ask(() => {
        guard self.store.get(row) is Some(_) else { return false }
        self.look(There(row))
        true
      })
      guard there else {
        raise @run.Stop::Refused(missing, at="\{ask.name}.\{p.at}", about=None)
      }
    }
  }
}

///|
/// What the other side tells of our own rows it has from us, or from nowhere: each id in its answer has to be that of a
/// row that is there. One that never was, that has been taken away since, or that is the id of a row of another entity,
/// is told alike, whatever the rules would do with it.
async fn Work::rows_told_of_are_there(
  self : Work,
  name : String,
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
) -> Unit {
  let told : Array[(String, @plan.RowKey)] = []
  fn look_into(
    at : String,
    items : Array[@plan.ItemPlan],
    cells : @plan.Cells,
  ) {
    for item in items {
      let (at, value) = (
        "\{at}.\{item.name}",
        cells.get(item.name).unwrap_or(Null),
      )
      match item.ty.innermost() {
        Record(record) =>
          for one in records_in(value) {
            look_into(at, record.items, one)
          }
        ty =>
          if ty.points_to() is Some(entity) {
            let ids = []
            ids_in(value, [], ids)
            for id in ids {
              told.push((at, { entity, id, }))
            }
          }
      }
    }
  }

  look_into(name, items, cells)
  self.read_ahead(told, one => ignore(self.store.get(one.1)))
  for one in told {
    guard self.ask(() => self.store.get(one.1)) is Some(_) else {
      raise @run.Stop::Refused(
        { code: "not_found", status: 404, },
        at=one.0,
        about=None,
      )
    }
  }
}

///|
/// The checks, those in its records too, asked under the locks. Only this counts: what they read can
/// change until then, and whoever is not let in, whose row it is not or who asks for something that was
/// done already has another answer.
async fn Work::checks_hold(
  self : Work,
  name : String,
  items : Array[@plan.ItemPlan],
  checks : Array[@plan.CheckPlan],
  cells : @plan.Cells,
) -> Unit {
  let all = []
  checks_in(name, items, checks, cells, all)
  self.read_ahead(all, one => {
    let given = At::Given(one.0, self.event, one.2)
    let eyes = self.eyes(host=given, event=given)
    for check in one.1 {
      ignore(@eval.holds(check.cond, eyes))
    }
  })
  for one in all {
    self.checks_of_payload(one.0, one.1, one.2, under_locks=true)
  }
}

///|
/// The checks of the payload and of each record in it, with what they are asked of.
fn checks_in(
  name : String,
  items : Array[@plan.ItemPlan],
  checks : Array[@plan.CheckPlan],
  cells : @plan.Cells,
  into : Array[(String, Array[@plan.CheckPlan], @plan.Cells)],
) -> Unit {
  into.push((name, checks, cells))
  for item in items {
    if item.ty.innermost() is Record(record) {
      for one in records_in(cells.get(item.name).unwrap_or(Null)) {
        checks_in(
          "\{name}.\{item.name}",
          record.items,
          record.checks,
          one,
          into,
        )
      }
    }
  }
}

///|
/// All of them `under_locks`. Before that only those that can be told from the payload alone, so that it
/// is refused before anybody has to wait for it.
async fn Work::checks_of_payload(
  self : Work,
  name : String,
  checks : Array[@plan.CheckPlan],
  cells : @plan.Cells,
  under_locks~ : Bool,
) -> Unit {
  let given = At::Given(name, self.event, cells)
  let eyes = self.eyes(host=given, event=given)
  for check in checks {
    guard under_locks || !goes_by_more(check.cond) else { continue }
    guard self.ask(() => @eval.holds(check.cond, eyes)) else {
      raise @run.Stop::Refused(check.or_refuse, at=name, about=None)
    }
  }
}

///|
/// Whether it reads a row, or what time it is.
fn goes_by_more(cond : @plan.Ast) -> Bool {
  let mut more = !@eval.needed(cond).is_empty() ||
    !@eval.needed_mine(cond).is_empty()
  cond.walk(x => {
    if x is (Now | EvenLate(_) | IsLive(_, _) | HowMany(_) | Beside(_)) {
      more = true
    }
  })
  more
}

///|
/// The records in the value of one item: itself, those of a list, what a column is to become.
fn records_in(value : @plan.Value) -> Array[@plan.Cells] {
  match value {
    Many(values) => values.iter().flat_map(v => records_in(v).iter()).collect()
    One(cells) => [cells]
    _ => []
  }
}

///|
priv enum Fault {
  Fits
  /// The rule of the type, and its bound.
  Outside(String, Int32?)
  /// Not a value of the type at all.
  Other
}

///|
fn fault(ty : @plan.TypePlan, value : @plan.Value, kept : Bool) -> Fault {
  match (ty, value) {
    (Personal(_, _), Gone) if kept => Fits
    (Opt(_), Null) => Fits
    (Opt(ty) | Secret(ty) | Personal(ty, _) | NotPersonal(ty, _), _) =>
      fault(ty, value, kept)
    // Nothing is said, or what it is to become.
    (Edit(ty), One(cells)) =>
      match cells.get("to") {
        Some(value) if cells.length() == 1 => fault(ty, value, kept)
        None if cells.is_empty() => Fits
        _ => Other
      }
    (Text(least, most), Text(text)) => {
      let n = text.iter().count()
      if n < least {
        Outside("at_least", Some(least))
      } else if n > most {
        Outside("at_most", Some(most))
      } else {
        Fits
      }
    }
    (Int | Time | Span | Date, Int(_))
    | (Bool, Bool(_))
    | (Json, _)
    | (Id(_) | Points(_, _) | Zone, Text(_)) => Fits
    // What it is kept under, how long it is and what it is.
    (Blob, Many([Text(_), Int(_), Text(_)])) => Fits
    (Decimal(digits, _), Int(n)) => {
      let mut left = digits
      let mut n = n
      while n != 0L && left > 0 {
        n = n / 10L
        left -= 1
      }
      if n == 0L {
        Fits
      } else {
        Outside("digits", Some(digits))
      }
    }
    (Vector(n), Floats(values)) =>
      if values.length() == n {
        Fits
      } else {
        Outside("length", Some(n))
      }
    (OneOf(names), Text(name)) =>
      if names.contains(name) {
        Fits
      } else {
        Outside("one_of", None)
      }
    (List(ty), Many(values)) => {
      for value in values {
        match fault(ty, value, kept) {
          Fits => ()
          other => return other
        }
      }
      Fits
    }
    // Its items are gone through one by one.
    (Record(_), One(_)) => Fits
    _ => Other
  }
}

///|
/// The payload as it is kept with the event: that something personal or secret was given can be
/// seen, and nothing of it.
fn masked(ty : @plan.TypePlan, value : @plan.Value) -> @plan.Value {
  match (ty, value) {
    (_, Null) => Null
    (Secret(_) | Personal(_, _), _) => Gone
    (NotPersonal(ty, _) | Opt(ty), _) => masked(ty, value)
    (Edit(ty), One(cells)) => {
      let out = cells.copy()
      if cells.get("to") is Some(to) {
        out["to"] = masked(ty, to)
      }
      One(out)
    }
    (List(ty), Many(values)) => Many(values.map(v => masked(ty, v)))
    (Record(record), One(cells)) => {
      let out : @plan.Cells = Map([])
      for name, value in cells {
        out[name] = match record.items.iter().find_first(i => i.name == name) {
          Some(item) => masked(item.ty, value)
          None => value
        }
      }
      One(out)
    }
    _ => value
  }
}

///|
/// By which the same thing asked again is known, and by which it is known to be the same. Neither
/// tells what was in it.
priv struct Same {
  key : String
  digest : String
}

///|
/// JSON goes into them in one way of writing it, or the same request written by another program would
/// be another one. Where something personal or secret goes into one of them, it is worked out with a key of the
/// application: who has the table cannot try all numbers of a telephone.
fn same_of(
  env : @run.Env,
  ask : @plan.AskPlan,
  by : @plan.ByPlan,
  cells : @plan.Cells,
) -> Same? raise @run.Stop {
  guard ask.once is Some(once) else { return None }
  let cells = cells.copy()
  for item in ask.items {
    if cells.get(item.name) is Some(value) {
      cells[item.name] = written_one_way(item.ty, value)
    }
  }
  let of = (names : Array[String]) => {
    names.map(name => cells.get(name).unwrap_or(Null))
  }
  let (key, names, left_out) = match once {
    PerCaller(names) =>
      ([@plan.Value::Text(by.name), Text(by.id), ..of(names)], names, [])
    Reported(names, sent_as~) => (of(names), names, sent_as)
  }
  let told : @plan.Cells = Map([])
  for name, value in cells {
    if !left_out.contains(name) {
      told[name] = value
    }
  }
  let digest = (values : Array[@plan.Value], names : Array[String]) => {
    let text = @names.spelled(Many([Text(ask.name), ..values]))
    let hidden = ask.items
      .iter()
      .any(i => names.contains(i.name) && i.ty.hides())
    if hidden {
      guard env.program.digest_keys is [name, ..] else {
        raise @run.Stop::Broken(
          "\{ask.name}: something personal or secret goes into the digest by which it is known again, and there is no digest key",
        )
      }
      env.digest(name, text)
    } else {
      @digest.sha256_hex(text)
    }
  }
  Some({
    key: digest(key, names),
    digest: digest([One(told)], told.keys().collect()),
  })
}

///|
/// The value with all JSON in it written in the one way there is for what it says: its names in
/// order, and one text for one number. What is no JSON stays as it is; it is refused elsewhere.
fn written_one_way(ty : @plan.TypePlan, value : @plan.Value) -> @plan.Value {
  match (ty, value) {
    (Secret(ty) | Personal(ty, _) | NotPersonal(ty, _) | Opt(ty), _) =>
      written_one_way(ty, value)
    (Json, Text(text)) => {
      let json = @text.parse_json(text) catch { _ => return value }
      Text(@text.json_text(@text.json_with_sorted_keys(json)))
    }
    (Edit(ty), One({ "to": to, .. })) => One({ "to": written_one_way(ty, to) })
    (List(ty), Many(values)) => Many(values.map(v => written_one_way(ty, v)))
    (Record(record), One(cells)) => {
      let out = cells.copy()
      for item in record.items {
        if out.get(item.name) is Some(value) {
          out[item.name] = written_one_way(item.ty, value)
        }
      }
      One(out)
    }
    _ => value
  }
}

///|
/// The large objects a payload names.
fn blobs_in(
  ty : @plan.TypePlan,
  value : @plan.Value,
  out : Array[String],
) -> Unit {
  match (ty, value) {
    (Blob, Many([Text(key), ..])) => out.push(key)
    (Secret(ty) | Personal(ty, _) | NotPersonal(ty, _) | Opt(ty), _) =>
      blobs_in(ty, value, out)
    (Edit(ty), One(cells)) =>
      if cells.get("to") is Some(value) {
        blobs_in(ty, value, out)
      }
    (List(ty), Many(values)) =>
      for value in values {
        blobs_in(ty, value, out)
      }
    (Record(record), One(cells)) =>
      for item in record.items {
        if cells.get(item.name) is Some(value) {
          blobs_in(item.ty, value, out)
        }
      }
    _ => ()
  }
}

///|
/// He has handed in every large object he names himself: who has the key of one would have what is in
/// it. One that is not there, or is to be taken away, is answered alike.
async fn Work::blobs_hold(
  self : Work,
  name : String,
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
) -> Unit {
  let by = match self.by {
    Some({ layers: [first, ..], .. }) =>
      Some(@land.Owner::{ kind: first.of, id: first.id, })
    _ => None
  }
  for item in items {
    let keys = []
    blobs_in(item.ty, cells.get(item.name).unwrap_or(Null), keys)
    if keys is [_, ..] &&
      !@land.blobs_are_his(self.tx(), self.store.tables, by~, keys) {
      raise @run.Stop::Refused(
        bad_value,
        at=name,
        about=Some({ field: item.name, rule: "handed_in", limit: None, }),
      )
    }
  }
}

///|
/// An item that need not be given and is not is the same as one that is given as nothing, wherever
/// it stands. Of one that says what a column is to become, not to speak of it is a thing of its own,
/// and it is told in one way only: with nothing it is to become. Two ways would be two requests.
fn filled(items : Array[@plan.ItemPlan], cells : @plan.Cells) -> @plan.Cells {
  let out = cells.copy()
  for item in items {
    match out.get(item.name) {
      Some(value) => out[item.name] = filled_value(item.ty, value)
      None => if not_said(item.ty) is Some(value) { out[item.name] = value }
    }
  }
  out
}

///|
/// What stands for an item that is not given; `None` if it has to be.
fn not_said(ty : @plan.TypePlan) -> @plan.Value? {
  match ty {
    Opt(_) => Some(Null)
    Edit(_) => Some(One(Map([])))
    Secret(ty) | Personal(ty, _) | NotPersonal(ty, _) => not_said(ty)
    _ => None
  }
}

///|
fn filled_value(ty : @plan.TypePlan, value : @plan.Value) -> @plan.Value {
  match (ty, value) {
    (Secret(ty) | Personal(ty, _) | NotPersonal(ty, _) | Opt(ty), _) =>
      filled_value(ty, value)
    (Edit(_), Null) => One(Map([]))
    (Edit(ty), One({ "to": to, .. } as cells)) if cells.length() == 1 =>
      One({ "to": filled_value(ty, to) })
    (List(ty), Many(values)) => Many(values.map(v => filled_value(ty, v)))
    (Record(record), One(cells)) => One(filled(record.items, cells))
    _ => value
  }
}
