// What is kept of an event and of something received, and how it is read again: personal data apart
// from the rest, and put back into its place.

///|
/// The value without its personal data, each of which goes into `out` with the place it stood in, and
/// without its secrets, which go into `secrets` where something is to be done with them yet.
fn without_personal(
  ty : @plan.TypePlan,
  value : @plan.Value,
  at : String,
  out : Array[(String, @plan.Value)],
  secrets? : Array[(String, @plan.Value)],
) -> @plan.Value raise @run.Stop {
  if value is (Null | Gone) {
    return value
  }
  if is_secret(ty) || (ty.personal() && ty.secret()) {
    guard secrets is Some(secrets) else { raise Broken("a secret is not kept") }
    secrets.push((at, value))
    return Gone
  }
  if ty.personal() {
    out.push((at, value))
    return Gone
  }
  match (ty.bare(), value) {
    (List(t), Many(all)) => {
      let kept = []
      for i, v in all {
        kept.push(without_personal(t, v, "\{at}.\{i}", out, secrets?))
      }
      Many(kept)
    }
    (Record(record), One(given)) => {
      let kept : @plan.Cells = Map([])
      for name, v in given {
        guard record.items.iter().find_first(i => i.name == name) is Some(item) else {
          raise Broken("something is given at \{at} that was not declared")
        }
        kept[name] = without_personal(
          item.ty,
          v,
          "\{at}.\{name}",
          out,
          secrets?,
        )
      }
      One(kept)
    }
    _ => value
  }
}

///|
/// The type of what stands at a place as `without_personal` tells it.
fn type_at(
  items : Map[String, @plan.TypePlan],
  place : String,
) -> @plan.TypePlan? {
  let steps = place.split(".").map(s => s.to_owned()).collect()
  let mut at = items.get(steps[0])
  for step in steps[1:] {
    at = match at.map(ty => ty.bare()) {
      Some(List(ty)) => Some(ty)
      Some(Record(record)) =>
        record.items.iter().find_first(i => i.name == step).map(i => i.ty)
      _ => None
    }
  }
  at
}

///|
/// The value itself, and not merely something in it.
fn is_secret(ty : @plan.TypePlan) -> Bool {
  match ty {
    Secret(_) => true
    Opt(t) | Edit(t) | Personal(t, ..) | NotPersonal(t, _) => is_secret(t)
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
      return {
        "code": Text(0, 0),
        "message": Personal(Text(0, 0), on_record=false),
      }
    _ => None
  }
  guard items is Some(items) else {
    raise Broken("nothing is received by that name")
  }
  Map::from_iter(items.iter().map(i => (i.name, i.ty)))
}

///|
/// `keep`. Everything told of one thing is under one key, whatever it says of it.
async fn Writer::keep(
  self : Writer,
  r : Received,
  alone~ : Bool,
) -> Kept raise @run.Stop {
  let items = self.tables.items(r.cause)
  let personal = []
  let secrets = []
  let cells : @plan.Cells = Map([])
  for name, v in r.cells {
    guard items.get(name) is Some(ty) else {
      raise Broken("something is received that was not declared")
    }
    cells[name] = without_personal(ty, v, name, personal, secrets~)
  }
  let owners = if personal.is_empty() && secrets.is_empty() {
    Map([])
  } else {
    self.whose(r)
  }
  let personal = self.but_of_the_erased(owners, personal)
  let secrets = self.but_of_the_erased(owners, secrets)
  // Secrets go as soon as it is done; until then, and where it cannot be done, they are his as well.
  let apart = async fn(id : String) raise @run.Stop {
    self.put_personal(id, personal, owners)
    self.put_personal(id, secrets, owners)
  }
  guard r.their_key is Some(their_key) else {
    self.put_received(r, 1L, cells, shape_of(items), None)
    apart(r.id)
    return New
  }
  let (cause, name) = cause_words(r.cause)
  // One after the other: the next statement sees what whoever was here before has put down.
  if self.tables.dialect is Postgres && !alone {
    let (lock, of) = key_told_lock(r.cause, their_key)
    let _ = self.query("SELECT \{lock}", of)
  }
  let own = self.tables.own_items(r.cause)
  let told = self.with_their_key(name, their_key)
  // Whoever took the one before may have seen the same millisecond, or have a clock that is ahead of this one.
  // So the moment does not tell which came first: it is numbered.
  let nr = match told.last() {
    Some(last) => last.nr + 1L
    None => 1L
  }
  let alike = told.filter(one => {
    one.cause == cause &&
    same_content(
      unkept_cells(one.cells),
      shaped_otherwise(one.shape, items).filter(n => !was_given_up(one.shape, n)),
      cells,
      own,
      items,
    )
  })
  let kept_still = self.personal_received(alike.map(one => one.id))
  for one in alike {
    if same_personal(
        kept_still.get(one.id).unwrap_or([]),
        [..personal, ..secrets],
        own,
        items,
      ) {
      if one.conclusion is Some(GaveUp) {
        // It may be done now, and what was personal in it went when it was given up.
        let _ = self.execute(
          "UPDATE \{@names.kernel_table(Received)} SET \"cells\" = \{self.word(1)}, \"shape\" = \{self.word(2)} WHERE \"id\" = \{self.word(3)}",
          [text_of(kept_cells(cells)), text_of(shape_of(items)), Text(one.id)],
        )
        let _ = self.execute(
          "DELETE FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)}",
          [Text(one.id)],
        )
        apart(one.id)
      }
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
      self.put_received(r, nr, cells, shape_of(items), Some(Differs))
      apart(r.id)
      Other(last.id)
    }
    // There is none, or it takes back what was said last.
    _ => {
      self.put_received(r, nr, cells, shape_of(items), None)
      apart(r.id)
      New
    }
  }
}

///|
async fn Writer::put_received(
  self : Writer,
  r : Received,
  nr : Int64,
  cells : @plan.Cells,
  shape : Json,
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
    ("nr", Int(nr)),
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
}

///|
/// The personal data of something received, each with whom it is of, as far as that is told already.
async fn Writer::put_personal(
  self : Writer,
  id : String,
  personal : Array[(String, @plan.Value)],
  owners : Map[String, Array[Owner]],
) -> Unit raise @run.Stop {
  let rows = []
  for one in personal {
    let his = match owners.get(item_of(one.0)) {
      Some([_, ..] as all) => all.map(o => (o.kind, o.id))
      _ => [("", "")]
    }
    for owner in his {
      rows.push([
        ("of", @driver.SqlValue::Text("Received")),
        ("of_id", Text(id)),
        ("item", Text(one.0)),
        ("value", text_of(kept(one.1))),
        ("who", Text(owner.0)),
        ("id", Text(owner.1)),
      ])
    }
  }
  let _ = self.add_all(
    Personal,
    rows,
    or_else=" ON CONFLICT (\"of\", \"of_id\", \"item\", \"who\", \"id\") DO NOTHING",
  )
}

///|
/// The item of a place in it: `to` of `to.name`.
fn item_of(place : String) -> String {
  match place.split(".").next() {
    Some(first) => first.to_owned()
    None => place
  }
}

///|
/// What stands in the shape for an item whose content went when somebody gave up.
let given_up : Json = Json::string("given up")

///|
fn was_given_up(shape : Json, item : String) -> Bool {
  shape is Object(all) && all.get(item) == Some(given_up)
}

///|
/// Whom the items of something received are of, as far as it can be told before anything is done about
/// it: of a report by what is in it, or by a key of his that is in it, of the words of a failure by the
/// row it was sent for: whose what was sent is, and everybody that row is of. Whose the items of an answer are is
/// told by whoever keeps it. A version that was replaced does not know how the rows are now, and tells of nobody.
async fn Writer::whose(
  self : Writer,
  r : Received,
) -> Map[String, Array[Owner]] raise @run.Stop {
  let out : Map[String, Array[Owner]] = Map([])
  let paths : Array[(String, @plan.RowKey, @plan.Path, String)] = []
  let holders : Array[(String, @plan.HolderPlan)] = []
  let named : Array[(String, Owner)] = []
  match (r.cause, r.host) {
    (Asked(name), _) => {
      guard self.tables.program.ask(name) is Some(ask) else { return out }
      holders.append(ask.holders())
      for item in ask.items {
        for o in item.owners {
          guard !o.shared && o.path.from == name else { continue }
          // What was told is no row: its items go by their names, `id` as well.
          match o.path.hops {
            [] =>
              if r.cells.get(o.path.column) is Some(Text(id)) {
                named.push((item.name, { kind: o.to, id, }))
              }
            [first, .. rest] =>
              if r.cells.get(first.via) is Some(Text(id)) {
                paths.push(
                  (
                    item.name,
                    { entity: first.to, id, },
                    { ..o.path, from: first.to, hops: rest.to_owned(), },
                    o.to,
                  ),
                )
              }
          }
        }
      }
    }
    (Failed(name) | LateFailed(name) | TurnedFailed(name), Some(host)) => {
      guard self.tables.program.process(name) is Some(process) else {
        return out
      }
      for sent in process.sends {
        // What tells whether somebody still counts is told by it as well.
        for one in sent.value.goes_by(host=true) {
          let path : @plan.Path = { ..one.path, from: host.entity, }
          for o in self.tables.owners_along(path) {
            paths.push(("message", host, o.0, o.1))
          }
        }
      }
      // Nothing personal may have been sent, and yet the other side may know whom it is about.
      for o in self.tables.program.whose_row(host.entity) {
        paths.push(("message", host, o.0, o.1))
      }
    }
    _ => ()
  }
  if named.is_empty() && paths.is_empty() && holders.is_empty() {
    return out
  }
  self.tables.current_in(self.tx) catch {
    Outdated => return out
    err => raise err
  }
  let of = (item : String, owner : Owner) => {
    match out.get(item) {
      Some(all) => if !all.contains(owner) { all.push(owner) }
      None => out[item] = [owner]
    }
  }
  for one in named {
    of(one.0, one.1)
  }
  let known : Map[(@plan.RowKey, String), @plan.Value] = Map([])
  for one in paths {
    let (item, from, path, kind) = one
    if self.walk(from, path, Map([]), known) is Some(id) {
      of(item, { kind, id, })
    }
  }
  for one in holders {
    if self.with_his_key(one.1, r.cells) is Some(owner) {
      of(one.0, owner)
    }
  }
  out
}

///|
/// Everybody a row of this entity is of: he whose row it is, whom something in it is of, and whom it refers to.
fn @plan.Program::whose_row(
  self : @plan.Program,
  name : String,
) -> Array[(@plan.Path, String)] {
  guard self.entity(name) is Some(entity) else { return [] }
  let out = []
  let add = (path : @plan.Path, to : String) => {
    if !out.contains((path, to)) {
      out.push((path, to))
    }
  }
  let row = (column : String, ty : @plan.TypePlan) => @plan.Path::{
    from: name,
    hops: [],
    column,
    ty,
  }
  if self.has_people(name) {
    add(row("id", Id(name)), name)
  }
  for c in entity.columns {
    for o in c.owners {
      if !o.shared {
        add(o.path, o.to)
      }
    }
    if !(c.how is Derived) &&
      c.ty.points_to() is Some(to) &&
      self.has_people(to) {
      add(row(c.name, c.ty), to)
    }
  }
  out
}

///|
/// `whose_now`.
async fn Writer::whose_now(
  self : Writer,
  r : Received,
  told : Map[String, Array[Owner]],
) -> Unit raise @run.Stop {
  let nobodys = "\"of\" = 'Received' AND \"of_id\" = \{self.word(1)} AND \"who\" = ''"
  let personal = self
    .query(
      "SELECT \"item\", \"value\" FROM \{@names.kernel_table(Personal)} WHERE \{nobodys}",
      [Text(r.id)],
    )
    .map(row => (text_in(row.get_at(0)), unkept(json_in(row.get_at(1)))))
  guard personal is [_, ..] else { return }
  let owners = self.whose(r)
  for item, all in told {
    owners[item] = all
  }
  guard !owners.is_empty() else { return }
  let left = self.but_of_the_erased(owners, personal)
  let _ = self.execute(
    "DELETE FROM \{@names.kernel_table(Personal)} WHERE \{nobodys}",
    [Text(r.id)],
  )
  self.put_personal(r.id, left, owners)
}

///|
/// The items whose owner is found by a key.
fn @plan.AskPlan::holders(
  self : @plan.AskPlan,
) -> Array[(String, @plan.HolderPlan)] {
  self.items.filter_map(i => i.holder.map(h => (i.name, h)))
}

///|
/// Who has the key that was given, as the rows are now. None where one of its items was not given.
async fn Writer::with_his_key(
  self : Writer,
  holder : @plan.HolderPlan,
  given : @plan.Cells,
) -> Owner? raise @run.Stop {
  let table = self.tables.table(holder.to)
  guard table.keys.get(holder.key) is Some(plan) else {
    raise Broken("\{holder.to} has no such key")
  }
  let cells : @plan.Cells = Map([])
  for one in holder.by {
    let (column, item) = one
    match given.get(item) {
      None | Some(Null | Gone) => return None
      Some(value) => cells[column] = value
    }
  }
  match self.with_keys([{ table, place: 0, plan, cells, lock: "", }]) {
    [id] => Some({ kind: holder.to, id, })
    _ => None
  }
}

///|
/// Whose the column at the end of this path is: the way to each from where the path begins.
pub fn Tables::owners_along(
  self : Tables,
  path : @plan.Path,
) -> Array[(@plan.Path, String)] {
  let last = match path.hops {
    [.., hop] => hop.to
    [] => path.from
  }
  guard self.program.entity(last) is Some(entity) &&
    entity.column(path.column) is Some(column) else {
    return []
  }
  column.owners
  .filter(o => !o.shared)
  .map(o => {
    ({ ..o.path, from: path.from, hops: [..path.hops, ..o.path.hops], }, o.to)
  })
}

///|
/// Those that are of nobody who has been erased. Whoever erases somebody has his row, so it is looked
/// at after that is over. An owner of whom there is no row is none: he is taken out of `owners`, for
/// nobody could ever erase him.
async fn Writer::but_of_the_erased(
  self : Writer,
  owners : Map[String, Array[Owner]],
  personal : Array[(String, @plan.Value)],
) -> Array[(String, @plan.Value)] raise @run.Stop {
  let each : Map[Owner, Unit] = Map([])
  for _, all in owners {
    for owner in all {
      each[owner] = ()
    }
  }
  if each.is_empty() {
    return personal
  }
  let all = each.keys().collect()
  all.sort_by((a, b) => {
    let (a, b) : (@plan.RowKey, @plan.RowKey) = (
      { entity: a.kind, id: a.id, },
      { entity: b.kind, id: b.id, },
    )
    if a == b {
      0
    } else if a.before(b) {
      -1
    } else {
      1
    }
  })
  let hold = if self.tables.dialect is Postgres { " FOR KEY SHARE" } else { "" }
  let nobody = []
  for owner in all {
    let row = self.query(
      "SELECT 1 FROM \{@names.table(owner.kind)} WHERE \"id\" = \{self.word(1)}\{hold}",
      [Text(owner.id)],
    )
    if row.is_empty() {
      nobody.push(owner)
    }
  }
  let asked : Map[Owner, Bool] = Map([])
  self.look_for_erased(all, asked)
  let left = personal.filter(p => {
    !(owners.get(item_of(p.0)) is Some(all) && all.iter().any(o => asked[o]))
  })
  for _, all in owners {
    all.retain(o => asked[o] || !nobody.contains(o))
  }
  left
}

///|
/// One of those that were told of the same thing.
priv struct Telling {
  id : String
  nr : Int64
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
    "SELECT \"id\", \"cause\", \"conclusion\", \"reason\", \"cells\", \"shape\", \"nr\" FROM \{@names.kernel_table(Received)} WHERE \"name\" = \{self.word(1)} AND \"their_key\" = \{self.word(2)} ORDER BY \"nr\"",
    [Text(name), Text(their_key)],
  )
  let out = []
  for row in rows {
    out.push(Telling::{
      id: text_in(row.get_at(0)),
      nr: number_in(row.get_at(6)),
      cause: text_in(row.get_at(1)),
      conclusion: conclusion_in(row.get_at(2), row.get_at(3)),
      cells: json_in(row.get_at(4)),
      shape: json_in(row.get_at(5)),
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
/// Whatever of it is nobody's personal data.
fn same_content(
  old : @plan.Cells,
  // The items that meant something else then: 150 was 1.50.
  otherwise : Array[String],
  cells : @plan.Cells,
  own : Array[String],
  items : Map[String, @plan.TypePlan],
) -> Bool {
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
  true
}

///|
/// What is still there of the personal data of each of these that were received, item by item.
async fn Writer::personal_received(
  self : Writer,
  ids : Array[String],
) -> Map[String, Array[(String, @plan.Value)]] raise @run.Stop {
  let out : Map[String, Array[(String, @plan.Value)]] = Map([])
  for part in self.parts(ids, 1) {
    for
      row in self.query(
        // An item that is of two people is there twice.
        "SELECT DISTINCT \"of_id\", \"item\", \"value\" FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" IN (\{part.0})",
        part.1,
      ) {
      let one = (text_in(row.get_at(1)), unkept(json_in(row.get_at(2))))
      let id = text_in(row.get_at(0))
      match out.get(id) {
        Some(all) => all.push(one)
        None => out[id] = [one]
      }
    }
  }
  out
}

///|
fn same_personal(
  kept_still : Array[(String, @plan.Value)],
  personal : Array[(String, @plan.Value)],
  own : Array[String],
  items : Map[String, @plan.TypePlan],
) -> Bool {
  for one in kept_still {
    let (item, value) = one
    let mine = personal.iter().find_first(p => p.0 == item)
    // It went when that one was given up or closed.
    if value is Gone {
      continue
    }
    let alike = mine is Some((_, now)) &&
      (match type_at(items, item) {
        Some(ty) => same(ty, value, now)
        None => value == now
      })
    if !own.iter().any(n => item == n || item.has_prefix("\{n}.")) && !alike {
      return false
    }
  }
  true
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
  self.received_all([id]).get(id)
}

///|
/// The secrets that came with it go.
async fn Writer::without_secrets(
  self : Writer,
  id : String,
) -> Unit raise @run.Stop {
  guard self.received(id) is Some(told) else { return }
  let items = self.tables.items(told.cause)
  let secrets = []
  for name, value in told.cells {
    if items.get(name) is Some(ty) && ty.secret() {
      ignore(without_personal(ty, value, name, [], secrets~))
    }
  }
  for one in secrets {
    let _ = self.execute(
      "DELETE FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)} AND \"item\" = \{self.word(2)}",
      [Text(id), Text(one.0)],
    )
  }
}

///|
/// By their ids, those that are there: however many they are, in two statements.
async fn Writer::received_all(
  self : Writer,
  ids : Array[String],
) -> Map[String, Received] raise @run.Stop {
  let out : Map[String, Received] = Map([])
  for part in self.parts(ids, 1) {
    for
      row in self.query(
        "SELECT \"cause\", \"name\", \"host_entity\", \"host_id\", \"their_key\", \"at\", \"by\", \"cells\", \"id\" FROM \{@names.kernel_table(Received)} WHERE \"id\" IN (\{part.0})",
        part.1,
      ) {
      let id = text_in(row.get_at(8))
      out[id] = {
        id,
        cause: cause_in(row.get_at(0), row.get_at(1)),
        host: row_in(row.get_at(2), row.get_at(3)),
        their_key: maybe_in(row.get_at(4)),
        at: number_in(row.get_at(5)),
        by: layers_in(json_in(row.get_at(6))),
        cells: unkept_cells(json_in(row.get_at(7))),
      }
    }
  }
  for id, all in self.personal_received(out.keys().collect()) {
    for one in all {
      put_back(out[id].cells, one.0, one.1)
    }
  }
  out
}

///|
/// The one event of which this column says that, as far as whoever asks once more is told of it.
async fn Writer::past_answer(
  self : Writer,
  column : String,
  says : String,
) -> PastAnswer? raise @run.Stop {
  let rows = self.query(
    "SELECT \{answer_columns("e").join(", ")} FROM \{@names.kernel_table(Event)} e WHERE e.\"\{column}\" = \{self.word(1)}",
    [Text(says)],
  )
  match rows {
    [row] => answer_in(row, 0)
    _ => None
  }
}

///|
/// The one event of which this column says that.
async fn Writer::past_event(
  self : Writer,
  column : String,
  says : String,
) -> PastEvent? raise @run.Stop {
  let rows = self.query(
    "SELECT \"id\", \"cause\", \"name\", \"layers\", \"from\", \"received_at\", \"done_at\", \"payload\", \"received\", \"result_entity\", \"result_id\", \"result_state\", \"settings\", \"payload_digest\", \"born\", \"once_key\" FROM \{@names.kernel_table(Event)} WHERE \"\{column}\" = \{self.word(1)}",
    [Text(says)],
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
      once_key: maybe_in(row.get_at(15)),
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
  let items = self.tables.items(this.cause)
  let rows = self.query(
    "SELECT r.\"id\", r.\"cause\", r.\"conclusion\", r.\"reason\" FROM \{received} r JOIN \{received} b ON b.\"id\" = \{self.word(1)} WHERE r.\"cause\" NOT IN ('Asked') AND r.\"name\" = \{self.word(2)} AND r.\"host_entity\" = \{self.word(3)} AND r.\"host_id\" = \{self.word(4)} AND r.\"nr\" < b.\"nr\" ORDER BY r.\"nr\" DESC",
    [Text(before), Text(process), Text(host.entity), Text(host.id)],
  )
  let last = rows
    .map(row => Standing::{
      received: text_in(row.get_at(0)),
      completed: is_completed(text_in(row.get_at(1))),
      conclusion: conclusion_in(row.get_at(2), row.get_at(3)),
    })
    .filter(one => !(one.conclusion is Some(Closed(_) | Differs)))
  // Those that may be this one told again: the last ones, up to the first of the opposite.
  let others = self.received_all(
    last
    .iter()
    .take_while(one => one.completed == mine)
    .map(one => one.received)
    .collect(),
  )
  last
  .iter()
  .find_first(one => {
    !(one.completed == mine &&
    others.get(one.received) is Some(other) &&
    told_again(name => items.get(name), other.cells, this.cells))
  })
}

///|
fn is_completed(cause : String) -> Bool {
  cause.has_suffix("Completed")
}

///|
/// The same content, as far as it is still there. What there is no type for any more is the same only as
/// it stands.
fn told_again(
  type_of : (String) -> @plan.TypePlan?,
  old : @plan.Cells,
  new : @plan.Cells,
) -> Bool {
  old.length() == new.length() &&
  old
  .iter()
  .all(c => {
    guard new.get(c.0) is Some(v) else { return false }
    match type_of(c.0) {
      Some(ty) => as_far_as_kept(ty, c.1, v)
      None => c.1 == v
    }
  })
}

///|
fn as_far_as_kept(
  ty : @plan.TypePlan,
  old : @plan.Value,
  new : @plan.Value,
) -> Bool {
  match (ty.bare(), old, new) {
    (_, Gone, _) | (_, _, Gone) => true
    (Record(record), One(a), One(b)) =>
      told_again(
        name => {
          record.items.iter().find_first(i => i.name == name).map(i => i.ty)
        },
        a,
        b,
      )
    (List(ty), Many(a), Many(b)) =>
      a.length() == b.length() &&
      a.iter().zip(b.iter()).all(p => as_far_as_kept(ty, p.0, p.1))
    _ => same(ty, old, new)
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
