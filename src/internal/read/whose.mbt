///|
let not_found : @plan.RefusalPlan = { code: "not_found", status: 404, }

///|
/// A row a payload names, and by which way it is his.
#derive(Eq, Debug)
pub(all) struct Named {
  /// Where the id stands in the payload, the names joined by `.`, a place in a list as its number.
  item : String
  row : @plan.RowKey
  /// None where the ways have no names.
  way : String?
  /// The rows the answer hangs on, itself apart: those walked to, from the row or from the caller,
  /// those that were asked to be there, those of whom it was asked whether they count. Under the locks
  /// they have to be the same as before, or one that is not held has come in the place of another. The
  /// rows of the caller himself are not among them. What was asked not to be there has no row, and is
  /// held by its anchor.
  over : Array[@plan.RowKey]
}

///|
/// The rows of one entity that may be named by the same ways.
priv struct Asked {
  entity : String
  /// All that has to hold of the row, `Line`, for each way. The first that holds is the one told.
  ways : Array[(String, @plan.Ast)]
  /// One of them compares a secret with what the payload brings. Whoever knows it may.
  by_secret : Bool
  /// The ids, together as far as what stands next to them in the payload is the same where a way
  /// asks for it.
  beside : Array[(@plan.Cells, Array[NamedId])]
}

///|
priv struct NamedId {
  place : String
  id : String
}

///|
/// Makes sure of every id in the payload what `ItemPlan` says of it: that it is his, is not, goes
/// with another, or is told by whoever knows. Where that does not hold, the answer is the same as
/// where there is no such row, `not_found`, whichever of them it was. Called twice, like `admit`.
///
/// Of a row that may be anybody's nothing is made sure of here, not even that it is there, and it is
/// not among what comes back.
pub async fn whose(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
  now~ : Int64,
) -> Array[Named] raise @run.Stop {
  let asked = []
  named_in(env.program, ask.items, cells, "", ask.name, asked)
  let out = []
  for a in asked {
    // A statement can only be put together from so many.
    for start = 0; start < a.beside.length(); start = start + 100 {
      let end = @cmp.minimum(start + 100, a.beside.length())
      let print = {
        ..Print::new(env, tables, by, now),
        may_compare_secret: a.by_secret,
      }
      let some = { ..a, beside: a.beside[start:end].to_owned(), }
      out.append(print.whose(tx, ask.name, ask.who, some))
    }
  }
  out
}

///|
/// Every id in these items that has to be somebody's in particular, those in records included.
fn named_in(
  program : @plan.Program,
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
  before : String,
  at : String,
  out : Array[Asked],
) -> Unit raise @run.Stop {
  for item in items {
    guard cells.get(item.name) is Some(value) else {
      raise Broken("\{at}: the payload has no \{before}\{item.name}")
    }
    let place = "\{before}\{item.name}"
    let ids = []
    ids_in(value, place, ids)
    let once : Map[String, Unit] = Map([])
    for id in ids {
      if !item.repeats && once.contains(id.id) {
        raise Refused(
          { code: "bad_value", status: 400, },
          at~,
          about=Some({ field: place, rule: "no id twice", limit: None, }),
        )
      }
      once[id.id] = ()
    }
    let entity = match item.ty.bare() {
      List(t) => t.points_to()
      _ => item.ty.points_to()
    }
    if !ids.is_empty() &&
      ways_of(program, item, entity, place, at) is Some(ways) {
      guard entity is Some(entity) else {
        raise Broken("\{at}: \{place} is no id, and it is asked whose it is")
      }
      ask_for(out, entity, ways, item.whose is WhoKnows(..), cells, ids)
    }
    if !item.inner.is_empty() {
      match value {
        One(inner) => named_in(program, item.inner, inner, "\{place}.", at, out)
        Many(all) =>
          for i, one in all {
            guard one is One(inner) else {
              raise Broken("\{at}: \{place} is not a list of records")
            }
            named_in(program, item.inner, inner, "\{place}.\{i}.", at, out)
          }
        Null => ()
        _ => raise Broken("\{at}: \{place} is not a record")
      }
    }
  }
}

///|
/// All that has to hold of the row this item names, for each way; none where nothing is asked.
fn ways_of(
  program : @plan.Program,
  item : @plan.ItemPlan,
  entity : String?,
  place : String,
  at : String,
) -> Array[(String, @plan.Ast)]? raise @run.Stop {
  match item.whose {
    Anyones(_) | Unasked => None
    Mine(ways) => Some(ways.map(w => (w.name, w.cond)))
    NotMine(ways, _) =>
      Some([("", Apply(Not, [Apply(Or, ways.map(w => w.cond))]))])
    GoesWith(_, ..) => raise not_yet("\{at}: \{place} goes with another item")
    WhoKnows(column~, item=code) => {
      guard entity is Some(of) &&
        program.entity(of) is Some(e) &&
        e.column(column) is Some(c) else {
        raise Broken("\{at}: \{place} is told by \{column}, and there is none")
      }
      let path : @plan.Path = { from: of, hops: [], column, ty: c.ty, }
      Some([("code", Apply(Equal, [Cell(Line, path), Arg(code, c.ty)]))])
    }
  }
}

///|
/// Puts the ids to those that are asked for in the same way: there is one statement for all of them,
/// those in the records of a list included.
fn ask_for(
  out : Array[Asked],
  entity : String,
  ways : Array[(String, @plan.Ast)],
  by_secret : Bool,
  cells : @plan.Cells,
  ids : Array[NamedId],
) -> Unit {
  let beside : @plan.Cells = Map([])
  for way in ways {
    way.1.walk(x => {
      if x is Arg(name, _) {
        beside[name] = cells.get(name).unwrap_or(Null)
      }
    })
  }
  let same = out
    .iter()
    .find_first(a => {
      a.entity == entity && a.ways == ways && a.by_secret == by_secret
    })
  match same {
    Some(a) =>
      match a.beside.iter().find_first(b => b.0 == beside) {
        Some(b) => b.1.append(ids)
        None => a.beside.push((beside, ids))
      }
    None => out.push({ entity, ways, by_secret, beside: [(beside, ids)], })
  }
}

///|
fn ids_in(
  value : @plan.Value,
  place : String,
  out : Array[NamedId],
) -> Unit raise @run.Stop {
  match value {
    Null => ()
    Text(id) => out.push({ place, id, })
    Many(all) =>
      for i, one in all {
        ids_in(one, "\{place}.\{i}", out)
      }
    // A change of a column: the id it is to become, where it is to change.
    One(change) => if change.get("to") is Some(id) { ids_in(id, place, out) }
    _ => raise Broken("\{place} is not an id")
  }
}

///|
/// One statement for all of these ids: which way holds of each, and the rows that hangs on.
async fn Print::whose(
  self : Print,
  tx : &@driver.TransactionConn,
  at : String,
  who : @plan.WhoPlan,
  asked : Asked,
) -> Array[Named] raise @run.Stop {
  guard self.enter_as_admitted(who) is Some(me) else {
    raise Refused(nobody_for(self.by), at~, about=None)
  }
  // The entities of the rows each way hangs on. They are the same for all the ids.
  let mut over = []
  let parts = []
  for i, beside in asked.beside {
    let print = { ..self, args: beside.0, args_of: "\{i} ", }
    let (text, hangs) = print.which_way(me, asked, i, beside.1)
    parts.push(text)
    over = hangs
  }
  let (sql, binds) = self.finished(
    "WITH \{self.me()}\n\{parts.join("\nUNION ALL\n")}",
  )
  let rows = tx.query(sql, binds) catch { e => raise self.tables.stop_of(e) }
  let there : Map[(Int32, String), @driver.SqlRow] = Map([])
  for row in rows {
    if row.get("_id") is Some(Text(id)) {
      there[(place_of(row, "_beside"), id)] = row
    }
  }
  let out = []
  for i, beside in asked.beside {
    for id in beside.1 {
      guard there.get((i, id.id)) is Some(row) &&
        place_of(row, "_way") is way &&
        way > 0 else {
        // Which item it was is not said, nor whether there is such a row.
        raise Refused(not_found, at~, about=None)
      }
      let name = asked.ways[way - 1].0
      out.push({
        item: id.place,
        row: { entity: asked.entity, id: id.id, },
        way: if name == "" {
          None
        } else {
          Some(name)
        },
        over: hung_on(row, way, over),
      })
    }
  }
  out
}

///|
/// The part of the statement for the ids that have the same beside them, and for each way the
/// entities of the rows it hangs on, whose ids come back as `_over1` and on.
fn Print::which_way(
  self : Print,
  me : Caller,
  asked : Asked,
  number : Int32,
  ids : Array[NamedId],
) -> (String, Array[Array[String]]) raise @run.Stop {
  let host = { at: self.name("r"), entity: asked.entity, }
  let holds = []
  let joins = []
  let over = []
  let cols = []
  for i, way in asked.ways {
    // Joins of its own, so that it can be told which rows a way has walked to. None of them takes
    // the row away from another way.
    let s = Scope::new(me, host, loose=true)
    holds.push("WHEN \{self.show(s, way.1)} THEN \{i + 1}")
    self.walks(s, way.1)
    let rows = [..self.hangs_on(s, way.1), ..self.from_the_caller(me, way.1)]
    let mine = []
    for j in s.joins {
      joins.push(j.text)
      mine.push(j.entity)
      cols.push("\{id_of(j.name)} AS _over\{cols.length() + 1}")
    }
    for row in rows {
      mine.push(row.0)
      cols.push("\{row.1} AS _over\{cols.length() + 1}")
    }
    over.push(mine)
  }
  let shown = [
    "\{number} AS _beside",
    "\{id_of(host.at)} AS _id",
    "CASE \{holds.join(" ")} ELSE 0 END AS _way",
    ..cols,
  ]
  let text = [
    "SELECT \{shown.join(",\n       ")}",
    "  FROM \{self.from(asked.entity)} \{host.at}",
    ..joins.map(j => "  \{j}"),
    " WHERE \{self.one_of(host, ids.map(id => id.id), "beside \{number}")}",
  ].join("\n")
  (text, over)
}

///|
/// The rows this way hangs on, as they have come back.
fn hung_on(
  row : @driver.SqlRow,
  way : Int32,
  over : Array[Array[String]],
) -> Array[@plan.RowKey] raise @run.Stop {
  let before = over[:way - 1].iter().fold(init=0, (n, o) => n + o.length())
  let out = []
  for i, entity in over[way - 1] {
    match row.get("_over\{before + i + 1}") {
      Some(Text(id)) => {
        let key : @plan.RowKey = { entity, id, }
        if !out.contains(key) {
          out.push(key)
        }
      }
      Some(Null) => ()
      _ => raise Broken("whose a row is has not come back whole")
    }
  }
  out.sort_by((a, b) => {
    if a.before(b) {
      -1
    } else if b.before(a) {
      1
    } else {
      0
    }
  })
  out
}

///|
/// The caller of this kind, of whom `admit` has made sure.
fn Print::enter_as_admitted(self : Print, who : @plan.WhoPlan) -> Caller? {
  if who.kind is Account {
    layer_of(self.by, who).map(layer => Layer(layer))
  } else {
    self.enter(who).map(e => e.1)
  }
}

///|
/// Joins every row a condition walks to from the row it is about, those included that it only asks
/// for inside of what another table has: where that has no such row, nothing else tells them.
fn Print::walks(self : Print, s : Scope, x : @plan.Ast) -> Unit raise @run.Stop {
  match x {
    Cell(Line | Host as row, path) if row is Line || s.host is Some(_) =>
      self.cell(s, row, path) |> ignore
    Held(h) =>
      if h.on is Line || (h.on is Host && s.host is Some(_)) {
        self.walks(s.held(h), h.body)
      } else {
        self.walks({ ..s, host: None, }, h.body)
      }
    Beside(b) => self.walks(s, b.where_)
    IsLive(_, x) | IfGiven(_, x) => self.walks(s, x)
    Apply(_, parts) =>
      for p in parts {
        self.walks(s, p)
      }
    _ => ()
  }
}

///|
/// The rows that a condition walks to from the caller: the entity of each, and what tells its id. His
/// own are not among them, they are held as his.
fn Print::from_the_caller(
  self : Print,
  me : Caller,
  x : @plan.Ast,
) -> Array[(String, String)] {
  let out = []
  guard me is Layer(layer) else { return out }
  x.walk(x => {
    if x is Mine(path) {
      let (steps, _) = self.steps(path)
      for i, step in steps {
        let to : @plan.Path = {
          from: path.from,
          hops: steps[:i + 1].to_owned(),
          column: "id",
          ty: Id(step.to),
        }
        out.push((step.to, self.fetched(layer, Value(to))))
      }
    }
  })
  out
}

///|
/// The rows of other tables that a condition finds where it holds: the entity of each, and what
/// tells its id. Where several would do it is the one with the least id. What is asked not to be
/// there is left out.
fn Print::hangs_on(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> Array[(String, String)] raise @run.Stop {
  match x {
    Apply(And | Or, parts) => {
      let out = []
      for p in parts {
        out.append(self.hangs_on(s, p))
      }
      out
    }
    Apply(Known(_) | UnlessErased(_), [_, b]) => self.hangs_on(s, b)
    Held(h) => self.hangs_on(s.held(h), h.body)
    Beside({ asked: There, .. } as b) => {
      let (inner, conds) = self.those(s, b)
      let deeper = self.hangs_on(inner, b.where_)
      let host = inner.beside[inner.beside.length() - 1].1
      self.least(host, inner, conds, deeper)
    }
    IsLive(who, id) => {
      let (host, inner, conds) = self.somebody(s, who, id)
      let deeper = []
      for w in who.layers() {
        for t in w.terms() {
          t.cond.walk(x => {
            if x is (IsLive(_, _) | Beside(_)) {
              deeper.push(w.name)
            }
          })
        }
      }
      if deeper is [name, ..] {
        raise not_yet(
          "\{name} counts only as long as somebody else does, in whose a row is",
        )
      }
      self.least(host, inner, conds, [])
    }
    _ => []
  }
}

///|
/// What tells the ids of the row `host`, of those walked to from it, and of the `deeper` ones.
fn Print::least(
  self : Print,
  host : Host,
  s : Scope,
  conds : Array[String],
  deeper : Array[(String, String)],
) -> Array[(String, String)] {
  let from = from_where(self.from(host.entity), host.at, s.joins, conds)
  let first = "\{from} ORDER BY \{id_of(host.at)} LIMIT 1"
  [
    (host.entity, id_of(host.at)),
    ..s.joins.map(j => (j.entity, id_of(j.name))),
    ..deeper,
  ].map(row => (row.0, "(SELECT \{row.1} \{first})"))
}
