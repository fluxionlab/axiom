///|
/// A row and those it refers to, as they are at this moment.
priv struct Sight {
  desk : Desk
  host : @plan.Stored
  /// The rows referred to, by the columns that lead there.
  there : Map[String, @plan.Stored?]
  now : Int64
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
  let rows = tx.query(
    "SELECT \{self.tables.columns(key.entity, "t")} FROM \{@names.table(key.entity)} t WHERE t.\"id\" = \{self.parameter(1, Text(0, 0))}",
    [Text(key.id)],
  )
  match rows {
    [row] => Some(self.tables.read(key.entity, row))
    _ => None
  }
}

///|
/// Fetches every row that these expressions need, the nearer before the farther.
async fn Sight::fetch(
  self : Sight,
  tx : &@driver.TransactionConn,
  value : @plan.Ast,
) -> Unit {
  for one in @eval.needed(value) {
    let hops = one.1
    guard hops is [.. before, last] else { continue }
    let by = led_by(hops)
    if self.there.contains(by) {
      continue
    }
    let from = if before.length() == 0 {
      Some(self.host)
    } else {
      self.there.get(led_by(before)).unwrap_or(None)
    }
    self.there[by] = if from is Some(row) &&
      row.cells.get(last.via) is Some(Text(id)) {
      self.desk.row(tx, { entity: last.to, id, })
    } else {
      None
    }
  }
}

///|
impl @eval.View for Sight with fn id(self, _) {
  self.host.key.id
}

///|
impl @eval.View for Sight with fn cell(self, _, path) {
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
impl @eval.View for Sight with fn my_id(_) {
  nothing_there("who calls")
}

///|
impl @eval.View for Sight with fn mine(_, _) {
  nothing_there("who calls")
}

///|
impl @eval.View for Sight with fn claim(_, _) {
  nothing_there("who calls")
}

///|
impl @eval.View for Sight with fn is_live(_, _, _) {
  nothing_there("who still counts")
}

///|
impl @eval.View for Sight with fn received(_) {
  nothing_there("when it was received")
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
/// All that is sent. What may be absent is sent as null; nothing else ever is.
async fn Desk::filled(
  self : Desk,
  tx : &@driver.TransactionConn,
  process : @plan.ProcessPlan,
  host : @plan.Stored,
  kept : @plan.Cells,
) -> Filled {
  let eyes : Sight = { desk: self, host, there: Map([]), now: (self.clock)(), }
  let out : Map[String, Json] = Map([])
  for one in process.sends {
    let value = match kept.get(one.name) {
      Some(value) => value
      None => {
        eyes.fetch(tx, one.value)
        @eval.value_for(one.value, one.ty, eyes) catch {
          Wrong(why) =>
            raise @run.Broken("\{process.name}, \{one.name}: \{why}")
          NotRead(_, _) =>
            raise @run.Broken(
              "\{process.name}, \{one.name}: a row was not read",
            )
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
    (Opt(ty) | Edit(ty) | Secret(ty) | Personal(ty, _) | NotPersonal(ty, _), v) =>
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
/// Whose the items of an answer are: that is told by the row the request was sent for. A version that
/// was replaced cannot tell; the one that does it will.
async fn Desk::owners(
  self : Desk,
  tx : &@driver.TransactionConn,
  process : String,
  host : @plan.RowKey,
  cells : @plan.Cells,
) -> Array[(@plan.ItemPlan, Array[@land.Owner])] {
  guard self.program.process(process) is Some(plan) &&
    plan.receipt.iter().any(i => i.owners.iter().any(o => !o.shared)) else {
    return []
  }
  (self.current)(tx) catch {
    @run.Stop::Outdated => return []
    err => raise err
  }
  guard self.row(tx, host) is Some(row) else { return [] }
  let of_answer : @plan.Stored = {
    key: { entity: process, id: "", },
    cells,
    version: 0,
    event: "",
  }
  let out = []
  for item in plan.receipt {
    let all : Array[@land.Owner] = []
    for owner in item.owners {
      if owner.shared {
        continue
      }
      let eyes : Sight = {
        desk: self,
        host: if owner.path.from == process {
          of_answer
        } else {
          row
        },
        there: Map([]),
        now: (self.clock)(),
      }
      eyes.fetch(tx, Cell(Host, owner.path))
      let id = @eval.View::cell(eyes, Host, owner.path) catch { _ => Null }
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
    (Personal(_, _), _) => Gone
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
