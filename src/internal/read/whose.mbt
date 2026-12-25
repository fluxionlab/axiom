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
/// Ids of one item, and the ways by which each of them may be named.
priv struct Asked {
  entity : String
  ways : Array[(String, @plan.Ast)]
  ids : Array[(String, String)]
}

///|
/// Makes sure of every id in the payload what `ItemPlan` says of it: that it is his, is not, goes
/// with another, or is told by whoever knows. Whether the row is there at all comes out the same
/// as its not being his: `not_found`. Called twice, like `admit`.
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
  named_in(ask.items, cells, "", ask.name, asked)
  let out = []
  for a in asked {
    if !a.ids.is_empty() {
      let print = Print::new(env, tables, by, now)
      out.append(print.whose(tx, ask, a))
    }
  }
  out
}

///|
/// Every id in these items that has to be somebody's in particular, those in records included.
fn named_in(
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
    let ways = match item.whose {
      Anyones(_) | Unasked => None
      Mine(ways) => Some(ways.map(w => (w.name, w.cond)))
      NotMine(_, _) => raise not_yet("\{at}: \{place} must not be his own")
      GoesWith(_, ..) => raise not_yet("\{at}: \{place} goes with another item")
      WhoKnows(..) => raise not_yet("\{at}: \{place} by what he knows")
    }
    let entity = match item.ty.bare() {
      List(t) => t.points_to()
      _ => item.ty.points_to()
    }
    match (ways, entity) {
      (Some(ways), Some(entity)) => {
        let ids = []
        ids_in(value, place, ids)
        for i, id in ids {
          if !item.repeats && ids[:i].iter().any(other => other.1 == id.1) {
            raise Refused(
              { code: "bad_value", status: 400, },
              at~,
              about=Some({ field: place, rule: "no id twice", limit: None, }),
            )
          }
        }
        // One statement for all the records of a list.
        match out.iter().find_first(a => a.entity == entity && a.ways == ways) {
          Some(a) => a.ids.append(ids)
          None => out.push({ entity, ways, ids, })
        }
      }
      (Some(_), None) =>
        raise Broken("\{at}: \{place} is no id, and it is asked whose it is")
      (None, _) => ()
    }
    if !item.inner.is_empty() {
      match value {
        One(inner) => named_in(item.inner, inner, "\{place}.", at, out)
        Many(all) =>
          for i, one in all {
            guard one is One(inner) else {
              raise Broken("\{at}: \{place} is not a list of records")
            }
            named_in(item.inner, inner, "\{place}.\{i}.", at, out)
          }
        Null => ()
        _ => raise Broken("\{at}: \{place} is not a record")
      }
    }
  }
}

///|
fn ids_in(
  value : @plan.Value,
  place : String,
  out : Array[(String, String)],
) -> Unit raise @run.Stop {
  match value {
    Null => ()
    Text(id) => out.push((place, id))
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
  ask : @plan.AskPlan,
  asked : Asked,
) -> Array[Named] raise @run.Stop {
  guard self.enter_as_admitted(ask.who) is Some(me) else {
    raise Refused(nobody_for(self.by), at=ask.name, about=None)
  }
  let host = { at: "r", entity: asked.entity, }
  let holds = []
  let joins = []
  // The rows that each way hangs on: their entity, and the column they come back in.
  let over : Array[Array[String]] = []
  let cols = []
  for i, way in asked.ways {
    // Joins of its own, so that it can be told which rows a way has walked to. None of them takes
    // the row away from another way.
    let s = Scope::new(me, host, loose=true)
    holds.push("WHEN \{self.show(s, way.1)} THEN \{i + 1}")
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
  let ids = []
  for id in asked.ids {
    ids.push(self.bind("id \{id.1}", Id(asked.entity), Text(id.1)))
  }
  let shown = [
    "\{id_of("r")} AS _id",
    "CASE \{holds.join(" ")} ELSE 0 END AS _way",
    ..cols,
  ]
  let text = [
    "WITH \{self.me()}",
    "SELECT \{shown.join(",\n       ")}",
    "  FROM \{self.from(asked.entity)} r",
    ..joins.map(j => "  \{j}"),
    " WHERE \{id_of("r")} IN (\{ids.join(", ")})",
  ].join("\n")
  let (sql, binds) = self.finished(text)
  let rows = tx.query(sql, binds) catch { e => raise self.tables.stop_of(e) }
  let out = []
  for id in asked.ids {
    let row = rows.iter().find_first(r => r.get("_id") == Some(Text(id.1)))
    guard row is Some(row) && place_of(row, "_way") is way && way > 0 else {
      // Which item it was is not said, nor whether there is such a row.
      raise Refused(not_found, at=ask.name, about=None)
    }
    let before = over[:way - 1].iter().fold(init=0, (n, o) => n + o.length())
    let hangs = []
    for i, entity in over[way - 1] {
      match row.get("_over\{before + i + 1}") {
        Some(Text(id)) => {
          let key : @plan.RowKey = { entity, id, }
          if !hangs.contains(key) {
            hangs.push(key)
          }
        }
        Some(Null) => ()
        _ => raise Broken("whose a row is has not come back whole")
      }
    }
    hangs.sort_by((a, b) => {
      if a.before(b) {
        -1
      } else if b.before(a) {
        1
      } else {
        0
      }
    })
    let name = asked.ways[way - 1].0
    out.push({
      item: id.0,
      row: { entity: asked.entity, id: id.1, },
      way: if name == "" {
        None
      } else {
        Some(name)
      },
      over: hangs,
    })
  }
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
