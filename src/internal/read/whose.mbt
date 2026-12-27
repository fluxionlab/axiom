///|
let not_found : @plan.RefusalPlan = { code: "not_found", status: 404, }

///|
/// A row a payload names, and by which way it is his.
#derive(Eq, Debug)
pub(all) struct Named {
  /// Where the id stands in the payload, the names joined by `.`, a place in a list as its number.
  item : String
  /// The same as a plan has it, without the places in lists: `lines.slot_id`.
  at : String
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
  /// Whom `me` speaks of in it.
  who : @plan.WhoPlan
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
  at : String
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
  named_in(ask.who, ask.items, cells, "", "", ask.name, asked)
  let out = []
  for a in asked {
    // Each that has something else beside it is a part of the statement, and SQLite puts together 500 at most.
    for start = 0; start < a.beside.length(); start = start + 200 {
      let end = @cmp.minimum(start + 200, a.beside.length())
      let print = {
        ..Print::new(env, tables, by, now),
        may_compare_secret: a.by_secret,
      }
      let some = { ..a, beside: a.beside[start:end].to_owned(), }
      out.append(print.whose(tx, ask.name, some))
    }
  }
  out
}

///|
/// Every id in these items that has to be somebody's in particular, those in records included.
fn named_in(
  who : @plan.WhoPlan,
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
  before : String,
  up : String,
  at : String,
  out : Array[Asked],
) -> Unit raise @run.Stop {
  for item in items {
    guard cells.get(item.name) is Some(value) else {
      raise Broken("\{at}: the payload has no \{before}\{item.name}")
    }
    let place = "\{before}\{item.name}"
    if item.whose is Some(whose) {
      let ids = []
      ids_in(value, place, "\{up}\{item.name}", ids)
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
      if !ids.is_empty() && whose.looks() {
        ask_for(
          out,
          who,
          whose.to,
          whose.ways(),
          whose.by is Code(_, _, _),
          cells,
          ids,
        )
      }
    }
    if item.ty.innermost() is Record(record) {
      match value {
        One(inner) =>
          named_in(
            record.who,
            record.items,
            inner,
            "\{place}.",
            "\{up}\{item.name}.",
            at,
            out,
          )
        Many(all) =>
          for i, one in all {
            guard one is One(inner) else {
              raise Broken("\{at}: \{place} is not a list of records")
            }
            named_in(
              record.who,
              record.items,
              inner,
              "\{place}.\{i}.",
              "\{up}\{item.name}.",
              at,
              out,
            )
          }
        Null => ()
        _ => raise Broken("\{at}: \{place} is not a record")
      }
    }
  }
}

///|
/// Puts the ids to those that are asked for in the same way: there is one statement for all of them,
/// those in the records of a list included.
fn ask_for(
  out : Array[Asked],
  who : @plan.WhoPlan,
  entity : String,
  ways : Array[(String, @plan.Ast)],
  by_secret : Bool,
  cells : @plan.Cells,
  ids : Array[NamedId],
) -> Unit {
  let beside : @plan.Cells = Map([])
  for way in ways {
    each_part(way.1, x => {
      if x is Arg(name, _) {
        beside[name] = cells.get(name).unwrap_or(Null)
      }
    })
  }
  let same = out
    .iter()
    .find_first(a => {
      a.who == who &&
      a.entity == entity &&
      a.ways == ways &&
      a.by_secret == by_secret
    })
  match same {
    Some(a) =>
      match a.beside.iter().find_first(b => b.0 == beside) {
        Some(b) => b.1.append(ids)
        None => a.beside.push((beside, ids))
      }
    None => out.push({ who, entity, ways, by_secret, beside: [(beside, ids)], })
  }
}

///|
fn ids_in(
  value : @plan.Value,
  place : String,
  at : String,
  out : Array[NamedId],
) -> Unit raise @run.Stop {
  match value {
    Null => ()
    Text(id) => out.push({ place, at, id, })
    Many(all) =>
      for i, one in all {
        ids_in(one, "\{place}.\{i}", at, out)
      }
    // A change of a column: the id it is to become, where it is to change.
    One(change) =>
      if change.get("to") is Some(id) {
        ids_in(id, place, at, out)
      }
    _ => raise Broken("\{place} is not an id")
  }
}

///|
/// One statement for all of these ids: which way holds of each, and the rows that hangs on.
async fn Print::whose(
  self : Print,
  tx : &@driver.TransactionConn,
  at : String,
  asked : Asked,
) -> Array[Named] raise @run.Stop {
  guard self.enter_as_admitted(asked.who) is Some(me) else {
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
        at: id.at,
        row: { entity: asked.entity, id: id.id, },
        way: Some(name),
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
    Apply(op, parts) =>
      for p in parts_under(op, parts) {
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
  each_part(x, x => {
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
    Apply(And | Or as op, parts) => {
      let out = []
      for p in parts_under(op, parts) {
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
      for layer in who.counted_by_layer() {
        for t in layer.1 {
          each_part(t.cond, x => {
            if x is (IsLive(_, _) | Beside(_)) {
              deeper.push(layer.0.name)
            }
          })
        }
      }
      if deeper is [name, ..] {
        raise not_yet(
          "whether \{name} counts, who does so only as long as somebody else does, in whose a row is,",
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
