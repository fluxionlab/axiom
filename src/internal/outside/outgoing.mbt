///|
/// A row and those it refers to, as they are at this moment.
priv struct Sight {
  desk : Desk
  host : @plan.Stored
  /// The rows referred to, by the columns that lead there.
  there : Map[String, @plan.Stored?]
  /// The same, and whatever else was asked for, by the row. Several that are looked at together share it.
  read : Map[@plan.RowKey, @plan.Stored?]
  /// Asked for and not read yet.
  wanted : Array[@plan.RowKey]
  /// Whom `me` speaks of, in what is asked of whether somebody still counts.
  me : @plan.RowKey?
  now : Int64
}

///|
fn Desk::sight(
  self : Desk,
  host : @plan.Stored,
  read~ : Map[@plan.RowKey, @plan.Stored?] = Map([]),
) -> Sight {
  {
    desk: self,
    host,
    there: Map([]),
    read,
    wanted: [],
    me: None,
    now: (self.clock)(),
  }
}

///|
fn led_by(hops : ArrayView[@plan.Hop]) -> String {
  hops.map(h => "\{h.via.length()}.\{h.via}").join("")
}

///|
async fn Desk::row(
  self : Desk,
  tx : &@driver.TransactionConn,
  key : @plan.RowKey,
) -> @plan.Stored? {
  self.rows(tx, key.entity, "id", [key.id]).get(0)
}

///|
/// Those that have one of these ids in that column.
async fn Desk::rows(
  self : Desk,
  tx : &@driver.TransactionConn,
  entity : String,
  column : String,
  ids : Array[String],
) -> Array[@plan.Stored] {
  let out = []
  for some in ids.chunks(500) {
    let given = self.given()
    let these = some.map(id => given.word(id)).join(", ")
    let sql = "SELECT \{self.tables.columns(entity, "t")} FROM \{@names.table(entity)} t WHERE t.\{@names.column(column)} IN (\{these})"
    for row in tx.query(sql, given.values) {
      out.push(self.tables.read(entity, row))
    }
  }
  out
}

///|
/// The way to where the column at the end of a path is kept: a `Lookup` is in no row, neither at the end of
/// it nor on the way.
fn Desk::home(self : Desk, path : @plan.Path) -> @plan.Path {
  let hops = []
  let mut entity = path.from
  let home = (column : String) => {
    match self.derived(entity, column) {
      Some({ formula: Lookup(above), .. }) => {
        let above = self.home(above)
        hops.append(above.hops)
        above.column
      }
      _ => column
    }
  }
  for hop in path.hops {
    hops.push({ ..hop, via: home(hop.via), })
    entity = hop.to
  }
  let column = home(path.column)
  { ..path, hops, column, }
}

///|
fn Desk::derived(
  self : Desk,
  entity : String,
  column : String,
) -> @plan.DerivedPlan? {
  self.program.derived
  .iter()
  .find_first(d => d.entity == entity && d.column == column)
}

///|
/// Fetches every row that these expressions need, the nearer before the farther.
async fn Sight::fetch(
  self : Sight,
  tx : &@driver.TransactionConn,
  value : @plan.Ast,
) -> Unit {
  for one in @eval.needed(value) {
    ignore(self.go(tx, self.desk.home(self.leads(one.1))))
  }
  for path in self.paths_of(value) {
    ignore(self.go(tx, self.desk.home(path)))
  }
}

///|
fn Sight::leads(self : Sight, hops : Array[@plan.Hop]) -> @plan.Path {
  { from: self.host.key.entity, hops, column: "id", ty: Int, }
}

///|
/// Fetches every row on the way that is not here yet, and tells whether there was one.
async fn Sight::go(
  self : Sight,
  tx : &@driver.TransactionConn,
  way : @plan.Path,
) -> Bool {
  let mut from : @plan.Stored? = Some(self.host)
  let mut any = false
  for i, hop in way.hops {
    let by = led_by(way.hops[:i + 1])
    if !self.there.contains(by) {
      any = true
      self.there[by] = if from is Some(row) &&
        row.cells.get(hop.via) is Some(Text(id)) {
        self.look(tx, { entity: hop.to, id, })
      } else {
        None
      }
    }
    from = self.there[by]
  }
  any
}

///|
/// The rows these expressions lead to and that are not known yet, as far as the way to them is.
fn Sight::next_ones(
  self : Sight,
  value : @plan.Ast,
  out : Array[@plan.RowKey],
) -> Unit {
  for one in @eval.needed(value) {
    self.next_along(self.desk.home(self.leads(one.1)), out)
  }
  for path in self.paths_of(value) {
    self.next_along(self.desk.home(path), out)
  }
}

///|
/// The first row on this way that is not known yet.
fn Sight::next_along(
  self : Sight,
  way : @plan.Path,
  out : Array[@plan.RowKey],
) -> Unit {
  let mut from = self.host
  for hop in way.hops {
    guard from.cells.get(hop.via) is Some(Text(id)) else { return }
    let key : @plan.RowKey = { entity: hop.to, id, }
    match self.read.get(key) {
      Some(Some(row)) => from = row
      Some(None) => return
      None => {
        out.push(key)
        return
      }
    }
  }
}

///|
/// Goes this way from each of them. They share what is read, and each step is one statement for all.
async fn Desk::go_all(
  self : Desk,
  tx : &@driver.TransactionConn,
  sights : Array[Sight],
  way : @plan.Path,
) -> Unit {
  guard sights is [first, ..] else { return }
  for ;; {
    let next = []
    for sight in sights {
      sight.next_along(way, next)
    }
    guard next is [_, ..] else { break }
    for some in next.chunks(500) {
      self.fetch_rows(tx, some.to_owned(), first.read)
    }
  }
  for sight in sights {
    ignore(sight.go(tx, way))
  }
}

///|
async fn Sight::look(
  self : Sight,
  tx : &@driver.TransactionConn,
  key : @plan.RowKey,
) -> @plan.Stored? {
  if self.read.get(key) is Some(row) {
    return row
  }
  let row = self.desk.row(tx, key)
  self.read[key] = row
  row
}

///|
/// Reads what was asked for and was not there, and tells whether that was anything.
async fn Sight::look_again(self : Sight, tx : &@driver.TransactionConn) -> Bool {
  let wanted = self.wanted.copy()
  self.wanted.clear()
  for key in wanted {
    ignore(self.look(tx, key))
  }
  wanted is [_, ..]
}

///|
/// The row, or whoever asks is told that it has to be read first.
fn Sight::row(
  self : Sight,
  key : @plan.RowKey,
) -> @plan.Stored? raise @eval.Short {
  guard self.read.get(key) is Some(row) else {
    self.wanted.push(key)
    raise NotRead(Host, [])
  }
  row
}

///|
/// Works it out, and reads whatever is asked for on the way and is not here yet: something looked up within
/// a condition that is asked of another row, or whoever is asked about.
async fn[T] Sight::worked_out(
  self : Sight,
  tx : &@driver.TransactionConn,
  value : () -> T raise @eval.Short,
) -> T {
  for ;; {
    break value() catch {
      NotRead(_, hops) if self.look_again(tx) || self.go(tx, self.leads(hops)) =>
        continue
      error => raise error
    }
  }
}

///|
/// The way from this row to each column it goes by, in what tells whether somebody still counts as well.
fn Sight::paths_of(self : Sight, value : @plan.Ast) -> Array[@plan.Path] {
  value
  .goes_by(host=true)
  .map(one => { ..one.path, from: self.host.key.entity, })
}

///|
impl @eval.View for Sight with fn id(self, _) {
  self.host.key.id
}

///|
impl @eval.View for Sight with fn cell(self, _, path) {
  let path = self.desk.home(path)
  let mut at = self.host
  for i, hop in path.hops {
    match at.cells.get(hop.via) {
      Some(Text(_)) => ()
      Some(Gone) => return Gone
      _ => return Null
    }
    guard self.there.get(led_by(path.hops[:i + 1])) is Some(next) else {
      raise NotRead(Host, path.hops)
    }
    // The row was removed since.
    guard next is Some(next) else { return Gone }
    at = next
  }
  if path.column == "id" {
    return Text(at.key.id)
  }
  at.cells.get(path.column).unwrap_or(Null)
}

///|
impl @eval.View for Sight with fn now(self) {
  self.now
}

///|
impl @eval.View for Sight with fn setting(self, name) {
  guard self.desk.settings.get(name) is Some(value) else {
    raise Wrong("there is no setting \{name}")
  }
  value
}

///|
impl @eval.View for Sight with fn digest(self, key, text) {
  (self.desk.digest)(key, text) catch {
    _ => raise Wrong("there is no key \{key} to make a digest with")
  }
}

///|
/// The rest has no meaning without a dispatch.
fn[T] nothing_there(what : String) -> T raise @eval.Short {
  raise Wrong("it cannot be said here \{what}")
}

///|
/// Nobody calls: `me` is only whoever is asked about.
fn Sight::whom(self : Sight) -> @plan.RowKey raise @eval.Short {
  guard self.me is Some(me) else { nothing_there("who calls") }
  me
}

///|
impl @eval.View for Sight with fn my_id(self) {
  self.whom().id
}

///|
impl @eval.View for Sight with fn mine(self, path) {
  let path = self.desk.home(path)
  let mut at = self.whom()
  for hop in path.hops {
    guard self.row(at) is Some(row) else { return Gone }
    match row.cells.get(hop.via) {
      Some(Text(id)) => at = { entity: hop.to, id, }
      Some(Gone) => return Gone
      _ => return Null
    }
  }
  guard self.row(at) is Some(row) else { return Gone }
  row.cells.get(path.column).unwrap_or(Null)
}

///|
impl @eval.View for Sight with fn claim(_, _) {
  nothing_there("who calls")
}

///|
/// Whether he counts at this attempt. He may have at the one before and not any more.
impl @eval.View for Sight with fn is_live(self, who, id) {
  let mut id = id
  for layer in who.counted_by_layer() {
    let (who, terms) = layer
    guard who.of is Some({ name: entity, .. }) else {
      raise Wrong("\{who.name} has no row to ask")
    }
    let me : @plan.RowKey = { entity, id, }
    guard self.row(me) is Some(_) else { return false }
    let eyes = { ..self, me: Some(me), }
    for term in terms {
      guard @eval.holds(term.cond, eyes) else { return false }
    }
    if who.layer is Some(below) {
      guard @eval.View::mine(eyes, below.through) is Text(next) else {
        return false
      }
      id = next
    }
  }
  true
}

///|
/// Nothing is received here, and where nothing is, it is now.
impl @eval.View for Sight with fn received(self) {
  self.now
}

///|
impl @eval.View for Sight with fn answer(_, _) {
  nothing_there("what was answered")
}

///|
impl @eval.View for Sight with fn newborn(_, _) {
  nothing_there("what is new")
}

///|
impl @eval.View for Sight with fn how_many(_, _) {
  nothing_there("how many there are")
}

///|
/// One of the rows it goes by was removed since: the way to it is there, and it is not.
fn Sight::lost(self : Sight, value : @plan.Ast) -> Bool {
  for path in self.paths_of(value) {
    let way = self.desk.home(path)
    let mut at = self.host
    for i, hop in way.hops {
      guard at.cells.get(hop.via) is Some(Text(_)) else { break }
      guard self.there.get(led_by(way.hops[:i + 1])) is Some(Some(next)) else {
        return true
      }
      at = next
    }
  }
  false
}

///|
/// Somebody whose data is taken out here was erased at this moment or later: what was sent then said
/// something else. A computed column is gone through down to the rows it is computed from, and any of them
/// counts, for which of them it was cannot be told any more. What a rule once wrote into a column is as it
/// was.
async fn Sight::erased_since(
  self : Sight,
  tx : &@driver.TransactionConn,
  value : @plan.Ast,
  since : Int64,
) -> Bool {
  self.desk.any_erased_since(tx, [self], value, since)
}

///|
/// The same of several rows of one entity, which share what is read: what is asked of one is asked of all of
/// them at once.
async fn Desk::any_erased_since(
  self : Desk,
  tx : &@driver.TransactionConn,
  sights : Array[Sight],
  value : @plan.Ast,
  since : Int64,
) -> Bool {
  guard sights is [first, ..] else { return false }
  let ids_at = (way : @plan.Path) => {
    let ids : Map[String, Unit] = Map([])
    for sight in sights {
      if @eval.View::cell(sight, Host, way) is Text(id) {
        ids[id] = ()
      }
    }
    ids.keys().collect()
  }
  for path in first.paths_of(value) {
    let path = self.home(path)
    let entity = path.ends_in()
    guard self.program.entity(entity) is Some(plan) &&
      plan.column(path.column) is Some(_) else {
      continue
    }
    for owner in self.tables.owners_along(path) {
      self.go_all(tx, sights, self.home(owner.0))
      if @land.any_erased_since(
          tx,
          self.tables,
          owner.1,
          ids_at(owner.0),
          since,
        ) {
        return true
      }
    }
    guard self.derived(entity, path.column) is Some(derived) &&
      derived.formula.takes() is Some(takes) else {
      continue
    }
    self.go_all(tx, sights, path)
    let hosts = ids_at({ ..path, column: "id", })
    let below = match derived.by {
      Refers(column) => self.rows(tx, derived.source, column, hosts)
      Alike(pairs) => {
        let keys = self
          .rows(tx, derived.entity, "id", hosts)
          .map(host => {
            let key : @plan.Cells = Map([])
            for pair in pairs {
              key[pair.0] = host.cells.get(pair.1).unwrap_or(Null)
            }
            key
          })
        self.tables
        .alike(tx, derived.source, derived.by.columns(), keys)
        .flatten()
      }
    }
    let below = below.map(row => { ..first, host: row, there: Map([]), })
    if self.any_erased_since(tx, below, takes, since) {
      return true
    }
  }
  false
}

///|
/// What there is to send.
priv enum Filled {
  All(Json)
  /// Something of it is of somebody who has been erased.
  Forgotten
  /// It cannot be told as it is meant, and this is what somebody is told of it.
  Unsaid(String)
}

///|
/// The items of it were declared otherwise when it was put down.
const ContentOtherwise = "content_otherwise"

///|
/// Something of it has to be there and is not: a secret, say, that was taken away since.
const ContentMissing = "content_missing"

///|
/// All that is sent. What may be absent is sent as null; nothing else ever is. `asked`: when it was sent for
/// the first time, where it was. Then nothing may take the place of what was erased since: under the same
/// key the other side would be told something else.
async fn Desk::filled(
  self : Desk,
  tx : &@driver.TransactionConn,
  process : @plan.ProcessPlan,
  host : @plan.Stored,
  kept : @plan.Cells,
  asked : Int64?,
) -> Filled {
  let eyes = self.sight(host)
  let out : Map[String, Json] = Map([])
  for one in process.sends {
    let value = match kept.get(one.name) {
      Some(value) => value
      None => {
        eyes.fetch(tx, one.value)
        // What is personal has no value then, and what was taken out of it has another.
        if self.tables.takes_out(one.value) &&
          (
            eyes.lost(one.value) ||
            (asked is Some(at) && eyes.erased_since(tx, one.value, at))
          ) {
          return Forgotten
        }
        eyes.worked_out(tx, () => @eval.value_for(one.value, one.ty, eyes)) catch {
          @eval.Short::Wrong(why) =>
            raise @run.Broken("\{process.name}, \{one.name}: \{why}")
          @eval.Short::NotRead(_, _) =>
            raise @run.Broken(
              "\{process.name}, \{one.name}: a row was not read",
            )
          error => raise error
        }
      }
    }
    if value is Gone {
      return Forgotten
    }
    if value is Null && !one.ty.nullable() {
      return Unsaid(ContentMissing)
    }
    out[one.name] = outgoing(one.ty, value)
  }
  All(Json::object(out))
}

///|
/// As the other side reads it. A decimal number is a text with all its digits: many a reader of JSON
/// would round it. A moment and a span are milliseconds.
fn outgoing(ty : @plan.TypePlan, value : @plan.Value) -> Json raise @run.Stop {
  match (ty, value) {
    (_, Null) => Json::null()
    (Opt(ty) | Edit(ty) | Secret(ty) | Personal(ty, ..) | NotPersonal(ty, _), v) =>
      outgoing(ty, v)
    (Decimal(_, after), Int(n)) => Json::string(decimal(n, after))
    (Json, Text(s)) =>
      @text.parse_json(s) catch {
        _ => raise Broken("a request with a JSON value that is none")
      }
    (List(ty), Many(all)) => {
      let out = []
      for v in all {
        out.push(outgoing(ty, v))
      }
      Json::array(out)
    }
    (Record(record), One(cells)) => {
      let out : Map[String, Json] = Map([])
      for item in record.items {
        out[item.name] = outgoing(item.ty, cells.get(item.name).unwrap_or(Null))
      }
      Json::object(out)
    }
    (_, Text(s)) => Json::string(s)
    (_, Int(n)) => @text.json_of_int(n)
    (_, Bool(b)) => Json::boolean(b)
    (_, Real(x)) => Json::number(x)
    (_, Floats(all)) => Json::array(all.map(x => Json::number(x)))
    _ => raise Broken("a request with a value that is not of its type")
  }
}

///|
fn decimal(n : Int64, after : Int32) -> String {
  if after == 0 {
    return n.to_string()
  }
  let text = n.to_string()
  let (sign, digits) = if text is ['-', .. rest] {
    ("-", rest.to_owned())
  } else {
    ("", text)
  }
  let digits = digits.pad_start(after + 1, '0')
  let whole = digits.length() - after
  "\{sign}\{digits[:whole]}.\{digits[whole:]}"
}

///|
/// Whether something of its answer belongs to somebody who can be found.
fn Desk::has_owners(self : Desk, process : String) -> Bool {
  self.program.process(process) is Some(plan) &&
  plan.receipt.iter().any(i => i.owners.iter().any(o => !o.shared))
}

///|
/// Whose the items of an answer are: that is told by the row the request was sent for. A version that
/// was replaced cannot tell; the one that does it will.
async fn Desk::owners(
  self : Desk,
  tx : &@driver.TransactionConn,
  process : String,
  host : @plan.RowKey,
  cells : @plan.Cells,
) -> Array[(@plan.ItemPlan, Array[@land.Owner])] {
  guard self.has_owners(process) && self.program.process(process) is Some(plan) else {
    return []
  }
  (self.current)(tx) catch {
    @run.Stop::Outdated => return []
    err => raise err
  }
  guard self.row(tx, host) is Some(row) else { return [] }
  let out = []
  for item in plan.receipt {
    let all : Array[@land.Owner] = []
    for owner in item.owners {
      if owner.shared {
        continue
      }
      let id = if owner.path.from == process {
        self.told_by(tx, cells, owner.path)
      } else {
        self.found_from(tx, row, owner.path)
      }
      guard id is Text(id) else { continue }
      let one : @land.Owner = { kind: owner.to, id, }
      if !all.contains(one) {
        all.push(one)
      }
    }
    if !all.is_empty() {
      out.push((item, all))
    }
  }
  out
}

///|
/// What stands at the end of a way that begins in the answer. That is no row: its items go by their names, one that
/// is called `id` as well.
async fn Desk::told_by(
  self : Desk,
  tx : &@driver.TransactionConn,
  cells : @plan.Cells,
  path : @plan.Path,
) -> @plan.Value {
  match path.hops {
    [] => cells.get(path.column).unwrap_or(Null)
    [first, .. rest] => {
      guard cells.get(first.via) is Some(Text(id)) &&
        self.row(tx, { entity: first.to, id, }) is Some(row) else {
        return Null
      }
      self.found_from(tx, row, {
        ..path,
        from: first.to,
        hops: rest.to_owned(),
      })
    }
  }
}

///|
/// The same from a row.
async fn Desk::found_from(
  self : Desk,
  tx : &@driver.TransactionConn,
  row : @plan.Stored,
  path : @plan.Path,
) -> @plan.Value {
  let eyes = self.sight(row)
  eyes.fetch(tx, Cell(Host, path))
  @eval.View::cell(eyes, Host, path) catch {
    _ => Null
  }
}

///|
/// What the other side has answered, without what is of somebody who has been erased by now: that is
/// not written down again.
async fn Desk::but_of_the_erased(
  self : Desk,
  tx : &@driver.TransactionConn,
  owners : Array[(@plan.ItemPlan, Array[@land.Owner])],
  cells : @plan.Cells,
) -> @plan.Cells {
  let out = cells.copy()
  for of_item in owners {
    let (item, all) = of_item
    for owner in all {
      // Whoever erases him holds his row.
      if tx.dialect() is Postgres {
        let _ = tx.query(
          "SELECT 1 FROM \{@names.table(owner.kind)} WHERE \"id\" = \{self.parameter(1, Text(0, 0))} FOR SHARE",
          [Text(owner.id)],
        )
      }
      if @land.is_erased(tx, self.tables, owner) &&
        cells.get(item.name) is Some(value) {
        out[item.name] = impersonal(item.ty, value)
      }
    }
  }
  out
}

///|
/// Writes down whose they are, so that they go with whichever of them is erased.
async fn Desk::owned(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
  owners : Array[(@plan.ItemPlan, Array[@land.Owner])],
) -> Unit {
  let personal = @names.kernel_table(Personal)
  let word = (n : Int32) => self.parameter(n, Text(0, 0))
  for of_item in owners {
    let (item, all) = of_item
    for i, owner in all {
      let sent : Array[@driver.SqlValue] = [
        Text(owner.kind),
        Text(owner.id),
        Text(id),
        Text(item.name),
        Text("\{item.name}."),
        Text("\{item.name}."),
      ]
      let which = "\"of\" = 'Received' AND \"of_id\" = \{word(3)} AND \"who\" = '' AND (\"item\" = \{word(4)} OR substr(\"item\", 1, length(\{word(5)})) = \{word(6)})"
      let _ = tx.execute(
        if i == all.length() - 1 {
          "UPDATE \{personal} SET \"who\" = \{word(1)}, \"id\" = \{word(2)} WHERE \{which}"
        } else {
          "INSERT INTO \{personal} (\"who\", \"id\", \"of\", \"of_id\", \"item\", \"value\") SELECT \{word(1)}, \{word(2)}, \"of\", \"of_id\", \"item\", \"value\" FROM \{personal} WHERE \{which}"
        },
        sent,
      )
    }
  }
}

///|
fn impersonal(ty : @plan.TypePlan, value : @plan.Value) -> @plan.Value {
  match (ty, value) {
    (_, Null) => Null
    (Personal(_, ..), _) => Gone
    (Opt(ty) | NotPersonal(ty, _), v) => impersonal(ty, v)
    (List(ty), Many(all)) => Many(all.map(v => impersonal(ty, v)))
    (Record(record), One(cells)) => {
      let out = cells.copy()
      for item in record.items {
        if cells.get(item.name) is Some(v) {
          out[item.name] = impersonal(item.ty, v)
        }
      }
      One(out)
    }
    (_, v) => v
  }
}
