// What is kept of an event and of something received, and how it is read again: personal data apart
// from the rest, and put back into its place.

///|
/// The value without its personal data, each of which goes into `out` with the place it stood in.
fn without_personal(
  ty : @plan.TypePlan,
  value : @plan.Value,
  at : String,
  out : Array[(String, @plan.Value)],
) -> @plan.Value raise @run.Stop {
  if value is (Null | Gone) {
    return value
  }
  if is_secret(ty) {
    raise Broken("a secret is not kept")
  }
  if ty.personal() {
    out.push((at, value))
    return Gone
  }
  match (ty.bare(), value) {
    (List(t), Many(all)) => {
      let kept = []
      for i, v in all {
        kept.push(without_personal(t, v, "\{at}.\{i}", out))
      }
      Many(kept)
    }
    (Record(record), One(given)) => {
      let kept : @plan.Cells = Map([])
      for name, v in given {
        guard record.items.iter().find_first(i => i.name == name) is Some(item) else {
          raise Broken("something is given at \{at} that was not declared")
        }
        kept[name] = without_personal(item.ty, v, "\{at}.\{name}", out)
      }
      One(kept)
    }
    _ => value
  }
}

///|
/// The value itself, and not merely something in it.
fn is_secret(ty : @plan.TypePlan) -> Bool {
  match ty {
    Secret(_) => true
    Opt(t) | Edit(t) | Personal(t, _) | NotPersonal(t, _) => is_secret(t)
    _ => false
  }
}

///|
/// Puts a value back where it was taken out of `cells`.
fn put_back(
  cells : @plan.Cells,
  item : String,
  value : @plan.Value,
) -> Unit raise @run.Stop {
  let steps = item.split(".").map(s => s.to_owned()).collect()
  guard cells.get(steps[0]) is Some(old) else { raise not_as_kept() }
  cells[steps[0]] = with_back(old, steps, 1, value)
}

///|
fn with_back(
  old : @plan.Value,
  steps : Array[String],
  from : Int32,
  value : @plan.Value,
) -> @plan.Value raise @run.Stop {
  if from == steps.length() {
    guard old is Gone else { raise not_as_kept() }
    return value
  }
  match old {
    One(cells) => {
      guard cells.get(steps[from]) is Some(inner) else { raise not_as_kept() }
      cells[steps[from]] = with_back(inner, steps, from + 1, value)
      old
    }
    Many(all) => {
      let i = @string.parse_int(steps[from]) catch { _ => raise not_as_kept() }
      guard i >= 0 && i < all.length() else { raise not_as_kept() }
      all[i] = with_back(all[i], steps, from + 1, value)
      old
    }
    _ => raise not_as_kept()
  }
}

///|
/// The items that come with it, and their types.
fn Tables::items(
  self : Tables,
  cause : @plan.RootKey,
) -> Map[String, @plan.TypePlan] raise @run.Stop {
  let items = match cause {
    Asked(name) =>
      self.program.asks.iter().find_first(a => a.name == name).map(a => a.items)
    Completed(name) | LateCompleted(name) | TurnedCompleted(name) =>
      self.program.processes
      .iter()
      .find_first(p => p.name == name)
      .map(p => p.receipt)
    // The other side writes the message, and may write anybody's name there.
    Failed(_) | LateFailed(_) | TurnedFailed(_) =>
      return { "code": Text(0, 0), "message": Personal(Text(0, 0), false) }
    _ => None
  }
  guard items is Some(items) else {
    raise Broken("nothing is received by that name")
  }
  Map::from_iter(items.iter().map(i => (i.name, i.ty)))
}

///|
/// `keep`. Everything told of one thing is under one key, whatever it says of it.
async fn Writer::keep(self : Writer, r : Received) -> Kept raise @run.Stop {
  let items = self.tables.items(r.cause)
  let personal = []
  let cells : @plan.Cells = Map([])
  for name, v in r.cells {
    guard items.get(name) is Some(ty) else {
      raise Broken("something is received that was not declared")
    }
    cells[name] = without_personal(ty, v, name, personal)
  }
  guard r.their_key is Some(their_key) else {
    self.put_received(r, cells, shape_of(items), personal, None)
    return New
  }
  let (cause, name) = cause_words(r.cause)
  // One after the other: the next statement sees what whoever was here before has put down.
  if self.tables.dialect is Postgres {
    let _ = self.query(
      "SELECT pg_advisory_xact_lock(hashtextextended(current_schema() || ' ' || length(\{self.word(1)}) || ' ' || \{self.word(1)} || ' ' || \{self.word(2)}, 0))",
      [Text(name), Text(their_key)],
    )
  }
  let own = self.tables.own_items(r.cause)
  let told = self.with_their_key(name, their_key)
  for one in told {
    if one.cause == cause &&
      self.same_content(
        one.id,
        unkept_cells(one.cells),
        shaped_otherwise(one.shape, items),
        cells,
        personal,
        own,
        items,
      ) {
      return Same(one.id, one.conclusion)
    }
  }
  // What somebody has closed, or what was not done as it did not agree, is not what it is held
  // against.
  let last = told
    .rev_iter()
    .find_first(t => !(t.conclusion is Some(Differs | Closed(_))))
  match last {
    // It says something else of the same outcome: one of them is wrong, and nobody can tell which.
    Some(last) if last.cause == cause => {
      self.put_received(r, cells, shape_of(items), personal, Some(Differs))
      Other(last.id)
    }
    // There is none, or it takes back what was said last.
    _ => {
      self.put_received(r, cells, shape_of(items), personal, None)
      New
    }
  }
}

///|
async fn Writer::put_received(
  self : Writer,
  r : Received,
  cells : @plan.Cells,
  shape : Json,
  personal : Array[(String, @plan.Value)],
  conclusion : Conclusion?,
) -> Unit raise @run.Stop {
  let (cause, name) = cause_words(r.cause)
  let put : Array[(String, @driver.SqlValue)] = [
    ("id", Text(r.id)),
    ("cause", Text(cause)),
    ("name", Text(name)),
    ("host_entity", maybe(r.host.map(h => h.entity))),
    ("host_id", maybe(r.host.map(h => h.id))),
    ("their_key", maybe(r.their_key)),
    ("at", Int(r.at)),
    ("by", text_of(layers_json(r.by))),
    ("cells", text_of(kept_cells(cells))),
    ("shape", text_of(shape)),
    ("tries", Int(0L)),
  ]
  if conclusion is Some(c) {
    put.push(("conclusion", Text(c.words().0)))
    put.push(("concluded_at", Int(r.at)))
  }
  let _ = self.add(Received, put)
  for one in personal {
    let _ = self.add(Personal, [
      ("of", Text("Received")),
      ("of_id", Text(r.id)),
      ("item", Text(one.0)),
      ("value", text_of(kept(one.1))),
      ("who", Text("")),
      ("id", Text("")),
    ])
  }
}

///|
/// One of those that were told of the same thing.
priv struct Telling {
  id : String
  cause : String
  conclusion : Conclusion?
  cells : Json
  shape : Json
}

///|
/// All that was told under this key, the first first.
async fn Writer::with_their_key(
  self : Writer,
  name : String,
  their_key : String,
) -> Array[Telling] raise @run.Stop {
  let rows = self.query(
    "SELECT \"id\", \"cause\", \"conclusion\", \"reason\", \"status\", \"cells\", \"shape\" FROM \{@names.kernel_table(Received)} WHERE \"name\" = \{self.word(1)} AND \"their_key\" = \{self.word(2)} ORDER BY \"at\", \"id\"",
    [Text(name), Text(their_key)],
  )
  let out = []
  for row in rows {
    out.push(Telling::{
      id: text_in(row.get_at(0)),
      cause: text_in(row.get_at(1)),
      conclusion: conclusion_in(row.get_at(2), row.get_at(3), row.get_at(4)),
      cells: json_in(row.get_at(5)),
      shape: json_in(row.get_at(6)),
    })
  }
  out
}

///|
/// The items that may differ between two tellings of one thing: when it was sent, how often.
fn Tables::own_items(self : Tables, cause : @plan.RootKey) -> Array[String] {
  if cause is Asked(name) &&
    self.program.asks.iter().find_first(a => a.name == name) is Some(ask) &&
    ask.once is Some(Reported(_, sent_as~)) {
    sent_as
  } else {
    []
  }
}

///|
async fn Writer::same_content(
  self : Writer,
  id : String,
  old : @plan.Cells,
  // The items that meant something else then: 150 was 1.50.
  otherwise : Array[String],
  cells : @plan.Cells,
  personal : Array[(String, @plan.Value)],
  own : Array[String],
  items : Map[String, @plan.TypePlan],
) -> Bool raise @run.Stop {
  if otherwise.iter().any(n => old.contains(n) && !own.contains(n)) {
    return false
  }
  for one in [old, cells] {
    for name, _ in one {
      let alike = match (old.get(name), cells.get(name), items.get(name)) {
        (Some(a), Some(b), Some(ty)) => same(ty, a, b)
        _ => false
      }
      if !own.contains(name) && !alike {
        return false
      }
    }
  }
  let kept_still = self.query(
    "SELECT DISTINCT \"item\", \"value\" FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)}",
    [Text(id)],
  )
  for row in kept_still {
    let item = text_in(row.get_at(0))
    let value = unkept(json_in(row.get_at(1)))
    let mine = personal.iter().find_first(p => p.0 == item)
    if !own.iter().any(n => item == n || item.has_prefix("\{n}.")) &&
      mine.map(p => p.1) != Some(value) {
      return false
    }
  }
  true
}

///|
async fn Writer::earliest_open(
  self : Writer,
  until : Int64,
  but : Array[String],
) -> Received? raise @run.Stop {
  let sent : Array[@driver.SqlValue] = [Int(until)]
  let mut others = ""
  if !but.is_empty() {
    let marks = []
    for id in but {
      sent.push(Text(id))
      marks.push(self.word(sent.length()))
    }
    others = " AND \"id\" NOT IN (\{marks.join(", ")})"
  }
  let ids = self.ids(
    "SELECT \"id\" FROM \{@names.kernel_table(Received)} WHERE \"conclusion\" IS NULL AND \"at\" <= \{self.whole(1)}\{others} ORDER BY \"at\", \"id\" LIMIT 1",
    sent,
  )
  match ids {
    [id] => self.received(id)
    _ => None
  }
}

///|
/// Puts back what is still there of the personal data of this row.
async fn Writer::with_personal(
  self : Writer,
  cells : @plan.Cells,
  of : String,
  of_id : String,
) -> Unit raise @run.Stop {
  let rows = self.query(
    // An item that is of two people is there twice.
    "SELECT DISTINCT \"item\", \"value\" FROM \{@names.kernel_table(Personal)} WHERE \"of\" = \{self.word(1)} AND \"of_id\" = \{self.word(2)}",
    [Text(of), Text(of_id)],
  )
  for row in rows {
    guard row.get_at(0) is Some(Text(item)) else { raise not_as_kept() }
    put_back(cells, item, unkept(json_in(row.get_at(1))))
  }
}

///|
fn text_in(value : @driver.SqlValue?) -> String raise @run.Stop {
  guard value is Some(Text(s)) else { raise not_as_kept() }
  s
}

///|
fn number_in(value : @driver.SqlValue?) -> Int64 raise @run.Stop {
  guard value is Some(Int(n)) else { raise not_as_kept() }
  n
}

///|
fn maybe_in(value : @driver.SqlValue?) -> String? raise @run.Stop {
  match value {
    Some(Text(s)) => Some(s)
    Some(Null) => None
    _ => raise not_as_kept()
  }
}

///|
fn row_in(
  entity : @driver.SqlValue?,
  id : @driver.SqlValue?,
) -> @plan.RowKey? raise @run.Stop {
  match (maybe_in(entity), maybe_in(id)) {
    (Some(entity), Some(id)) => Some({ entity, id, })
    (None, None) => None
    _ => raise not_as_kept()
  }
}

///|
async fn Writer::received(
  self : Writer,
  id : String,
) -> Received? raise @run.Stop {
  let rows = self.query(
    "SELECT \"cause\", \"name\", \"host_entity\", \"host_id\", \"their_key\", \"at\", \"by\", \"cells\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.word(1)}",
    [Text(id)],
  )
  guard rows is [row] else { return None }
  let cells = unkept_cells(json_in(row.get_at(7)))
  self.with_personal(cells, "Received", id)
  Some({
    id,
    cause: cause_in(row.get_at(0), row.get_at(1)),
    host: row_in(row.get_at(2), row.get_at(3)),
    their_key: maybe_in(row.get_at(4)),
    at: number_in(row.get_at(5)),
    by: layers_in(json_in(row.get_at(6))),
    cells,
  })
}

///|
async fn Writer::event_by_once(
  self : Writer,
  once_key : String,
) -> PastEvent? raise @run.Stop {
  let rows = self.query(
    "SELECT \"id\", \"cause\", \"name\", \"layers\", \"from\", \"received_at\", \"done_at\", \"payload\", \"received\", \"result_entity\", \"result_id\", \"result_state\", \"settings\", \"payload_digest\", \"born\" FROM \{@names.kernel_table(Event)} WHERE \"once_key\" = \{self.word(1)}",
    [Text(once_key)],
  )
  guard rows is [row] else { return None }
  let id = text_in(row.get_at(0))
  let payload = unkept_cells(json_in(row.get_at(7)))
  let received = maybe_in(row.get_at(8))
  match received {
    Some(r) => self.with_personal(payload, "Received", r)
    None => self.with_personal(payload, "Event", id)
  }
  let born = []
  for o in layers_in(json_in(row.get_at(14))) {
    born.push(@plan.RowKey::{ entity: o.kind, id: o.id, })
  }
  Some({
    row: {
      id,
      cause: cause_in(row.get_at(1), row.get_at(2)),
      layers: layers_in(json_in(row.get_at(3))),
      from: maybe_in(row.get_at(4)),
      received_at: number_in(row.get_at(5)),
      done_at: number_in(row.get_at(6)),
      payload,
      received,
      result: match row_in(row.get_at(9), row.get_at(10)) {
        Some(host) => Some((host, maybe_in(row.get_at(11))))
        None => None
      },
      settings: unkept_cells(json_in(row.get_at(12))),
      once_key: Some(once_key),
      payload_digest: maybe_in(row.get_at(13)),
    },
    born,
  })
}

///|
/// `standing`.
async fn Writer::standing_answer(
  self : Writer,
  process : String,
  host : @plan.RowKey,
  before : String,
) -> Standing? raise @run.Stop {
  let received = @names.kernel_table(Received)
  guard self.received(before) is Some(this) else {
    raise Broken("there is nothing received by that id")
  }
  let mine = is_completed(cause_words(this.cause).0)
  let rows = self.query(
    "SELECT r.\"id\", r.\"cause\", r.\"conclusion\", r.\"reason\", r.\"status\" FROM \{received} r JOIN \{received} b ON b.\"id\" = \{self.word(1)} WHERE r.\"cause\" NOT IN ('Asked') AND r.\"name\" = \{self.word(2)} AND r.\"host_entity\" = \{self.word(3)} AND r.\"host_id\" = \{self.word(4)} AND (r.\"at\" < b.\"at\" OR (r.\"at\" = b.\"at\" AND r.\"id\" < b.\"id\")) ORDER BY r.\"at\" DESC, r.\"id\" DESC",
    [Text(before), Text(process), Text(host.entity), Text(host.id)],
  )
  for row in rows {
    let conclusion = conclusion_in(row.get_at(2), row.get_at(3), row.get_at(4))
    if conclusion is Some(Closed(_) | Differs) {
      continue
    }
    let id = text_in(row.get_at(0))
    let completed = is_completed(text_in(row.get_at(1)))
    if completed == mine &&
      self.received(id) is Some(other) &&
      told_again(other.cells, this.cells) {
      continue
    }
    return Some({ received: id, completed, conclusion, })
  }
  None
}

///|
fn is_completed(cause : String) -> Bool {
  cause.has_suffix("Completed")
}

///|
/// The same content, as far as it is still there.
fn told_again(old : @plan.Cells, new : @plan.Cells) -> Bool {
  old.length() == new.length() &&
  old.iter().all(c => new.get(c.0) is Some(v) && as_far_as_kept(c.1, v))
}

///|
fn as_far_as_kept(old : @plan.Value, new : @plan.Value) -> Bool {
  match (old, new) {
    (Gone, _) | (_, Gone) => true
    (One(a), One(b)) => told_again(a, b)
    (Many(a), Many(b)) =>
      a.length() == b.length() &&
      a.iter().zip(b.iter()).all(p => as_far_as_kept(p.0, p.1))
    _ => old == new
  }
}

///|
/// `Tables::told_otherwise`.
async fn Writer::told_otherwise(
  self : Writer,
  id : String,
) -> Array[String] raise @run.Stop {
  let rows = self.query(
    "SELECT \"cause\", \"name\", \"shape\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.word(1)}",
    [Text(id)],
  )
  guard rows is [row] else { return [] }
  let cause = cause_in(row.get_at(0), row.get_at(1))
  shaped_otherwise(json_in(row.get_at(2)), self.tables.items(cause))
}
