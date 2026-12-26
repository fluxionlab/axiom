// How the parts are put together to the one statement of a query.
//
// `_me` is who is calling, `_from` the row the page goes on after where only its id is known, `_hit`
// the rows that some policy for him lets through and the query asks for, in order and only as many
// as fit on a page. Every other column is fetched for those.

///|
priv struct Statement {
  text : String
  binds : Array[@driver.SqlValue]
  whys : Array[Why]
  /// Each policy that is for his kind of caller, and by the place in `whys` whether it applies; none
  /// where nothing is asked of him.
  kinds : Array[(@plan.PolicyPlan, Int32?)]
  /// The entities it reads.
  entities : Array[String]
  kept : Array[Kept]
}

///|
/// Where a page goes on.
priv enum After {
  /// What the last row was ordered by.
  Keys(Array[@driver.SqlValue])
  /// Its id alone, where it was ordered by personal data; and whether that had been erased.
  Row(String, gone~ : Bool)
}

///|
/// What the rows are ordered by, the id of the row last.
fn Print::sorts(
  self : Print,
  query : @plan.QueryPlan,
) -> Array[(@plan.Ast, Bool)] raise @run.Stop {
  let by = chosen(query, self.args)
  let out = by.map(s => (settled(s.by, self.args), s.desc))
  out.push((IdOf(Line), by.last().map_or(false, s => s.desc)))
  out
}

///|
/// The order the caller has chosen, or the one there is.
fn chosen(
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Array[@plan.SortPlan] raise @run.Stop {
  match query.order {
    Sorted(by) => by
    Chosen(arg, each) => {
      guard args.get(arg) is Some(Text(chosen)) &&
        each.iter().find_first(o => o.0 == chosen) is Some(order) else {
        raise Broken("\{query.name}: \{arg} is none of the orders declared")
      }
      order.1
    }
    Nearest(_, ..) => raise not_yet("which rows are the nearest (nearest)")
  }
}

///|
fn order_by(at : String, sorts : Array[(@plan.Ast, Bool)]) -> String {
  sorts
  .mapi((i, s) => "\{at}k\{i + 1}\{if s.1 { " DESC" } else { "" }}")
  .join(", ")
}

///|
/// What the page is ordered by. PostgreSQL orders a text by the language of the database unless it
/// is told otherwise; the columns were told when they were made, and what is worked out was not.
fn Print::key(self : Print, s : Scope, x : @plan.Ast) -> String raise @run.Stop {
  let shown = self.show(s, x)
  if self.dialect is Postgres &&
    sort_of(x) is Words &&
    !(x is (Cell(_, _) | IdOf(_))) {
    "(\{shown}) COLLATE \"C\""
  } else {
    shown
  }
}

///|
/// What the database makes of something the rows can be ordered by.
priv enum Sort {
  Words
  Truth
  Number
}

///|
fn sort_of(x : @plan.Ast) -> Sort {
  match x {
    Lit(Text(_) | Choice(_)) | IdOf(_) | MineId => Words
    Cell(_, path) | Mine(path) => sort_of_type(path.ty)
    Arg(_, ty) | Claim(_, ty) => sort_of_type(ty)
    Apply(OrElse | OrErased | OrHidden | OrKeep | Opened, [a, ..]) => sort_of(a)
    Apply(If, [_, a, _]) => sort_of(a)
    Apply(Digest(_), _) => Words
    Lit(Bool(_))
    | IsLive(_, _)
    | IfGiven(_, _)
    | Beside({ asked: There, .. }) => Truth
    Apply(
      Less
      | AtMost
      | Equal
      | In
      | Contains
      | And
      | Or
      | Not
      | IsNone
      | Known(_)
      | UnlessErased(_)
      | There,
      _,
    ) => Truth
    Held(h) => sort_of(h.body)
    _ => Number
  }
}

///|
fn sort_of_type(ty : @plan.TypePlan) -> Sort {
  match ty.bare() {
    Text(_, _) | OneOf(_) | Id(_) | Points(_, _) | Zone => Words
    Bool => Truth
    _ => Number
  }
}

///|
/// The policies that are for his kind of caller. They are the first in `whys`, in their order.
fn Print::kinds(
  self : Print,
  query : @plan.QueryPlan,
) -> Array[(@plan.PolicyPlan, Int32?, Caller)] {
  query.under.filter_map(p => self.enter(p.who).map(e => (p, e.0, e.1)))
}

///|
/// The statement of one page: `limit` rows, and one more that only tells whether there are others.
/// `until`: a condition on the row that is told along with it, as `_until`.
///
/// `None`: no policy is for this kind of caller, and there is nothing to ask of the database.
fn Print::page(
  self : Print,
  query : @plan.QueryPlan,
  limit : Int32,
  after~ : After?,
  until~ : @plan.Ast?,
) -> Statement? raise @run.Stop {
  let kinds = self.kinds(query)
  if kinds.is_empty() {
    return self.nobody()
  }
  let sorts = self.sorts(query)
  let row = { at: "r", entity: query.entity, }
  let (parts, from) : (Array[String], Array[String]) = match after {
    None => ([], [])
    Some(Keys(keys)) => {
      let from = []
      for i, key in keys {
        from.push(self.known_key("after \{i + 1}", key, query))
      }
      ([], from)
    }
    Some(Row(id, ..)) =>
      (
        [self.last_row(query, sorts, id)],
        sorts.mapi((i, _) => "(SELECT k\{i + 1} FROM _from)"),
      )
  }
  let branches = []
  for kind in kinds {
    let (s, conds) = self.lets_through(query, kind)
    let keys = []
    for by in sorts {
      keys.push(self.key(s.of_nobody(), by.0))
    }
    if !from.is_empty() {
      conds.push(self.beyond(keys, from, sorts.map(s => s.1)))
    }
    branches.push(
      "SELECT \{keys.mapi((i, k) => "\{k} AS k\{i + 1}").join(", ")}\n\{self.lines(s, conds)}\n ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1}",
    )
  }
  let top = if branches.length() == 1 {
    "_hit"
  } else {
    "(SELECT * FROM _hit ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1})"
  }
  // There may be no row, and the one that tells who is calling comes all the same.
  let s = Scope::new(Nobody, row, loose=true)
  let cols = [
    "\{id_of("r")} AS _id",
    "r.\{@names.own(Version)} AS _version",
    ..sorts.mapi((i, _) => "t.k\{i + 1} AS _k\{i + 1}"),
    ..self.named(query),
  ]
  if after is Some(Row(_, ..)) {
    cols.push("(SELECT COUNT(*) FROM _from) AS _from")
    cols.push("(SELECT gone FROM _from) AS _from_gone")
  }
  let people = by_person(sorts, query.entity)
  if !people.is_empty() {
    cols.push("\{self.holds(self.any_gone(s, people))} AS _gone")
  }
  for show in query.shows {
    cols.append(self.shown(s, show))
  }
  for i, path in looked_up(self.program, query) {
    self.holder_and_owners(s, "_by\{i + 1}", path, cols)
  }
  if until is Some(cond) {
    cols.push("\{self.holds(self.show(s, cond))} AS _until")
  }
  // Only here is it known what is asked of him.
  let me = self.me()
  let lines = [
    "WITH \{[me, ..parts, "_hit AS (\n\{either(branches)}\n)"].join(",\n")}",
    "SELECT \{[..self.of_him(), ..cols].join(",\n       ")}",
    "  FROM _me LEFT JOIN \{top} t ON 1 = 1",
    "  LEFT JOIN \{self.from(query.entity)} r ON \{id_of("r")} = t.k\{sorts.length()}",
    ..s.joins.map(j => "  \{j.text}"),
    " ORDER BY \{order_by("t.", sorts)}",
  ]
  Some(self.statement(lines.join("\n"), kinds))
}

///|
/// The statement that only counts, without an end.
fn Print::counted(
  self : Print,
  query : @plan.QueryPlan,
) -> Statement? raise @run.Stop {
  let kinds = self.kinds(query)
  if kinds.is_empty() {
    return self.nobody()
  }
  let branches = []
  for kind in kinds {
    let (s, conds) = self.lets_through(query, kind)
    branches.push("SELECT \{id_of("r")} AS k1\n\{self.lines(s, conds)}")
  }
  let cols = [
    ..self.named(query),
    "(SELECT COUNT(*) FROM (\n\{either(branches)}\n) t) AS _n",
  ]
  let me = self.me()
  Some(
    self.statement(
      "WITH \{me}\nSELECT \{[..self.of_him(), ..cols].join(",\n       ")}\n  FROM _me",
      kinds,
    ),
  )
}

///|
/// No policy is for his kind of caller. Whether he is who he says comes before whether he may.
fn Print::nobody(self : Print) -> Statement? raise @run.Stop {
  if self.by.layers.is_empty() {
    None
  } else {
    let me = self.me()
    Some(
      self.statement(
        "WITH \{me}\nSELECT \{self.of_him().join(", ")} FROM _me",
        [],
      ),
    )
  }
}

///|
/// The same row by two policies is one row.
fn either(branches : Array[String]) -> String {
  match branches {
    [one] => one
    all =>
      all.mapi((i, b) => "SELECT * FROM (\n\{b}\n) b\{i + 1}").join("\nUNION\n")
  }
}

///|
/// The rows one policy lets through and the query asks for, as far as its conditions go.
fn Print::lets_through(
  self : Print,
  query : @plan.QueryPlan,
  kind : (@plan.PolicyPlan, Int32?, Caller),
) -> (Scope, Array[String]) raise @run.Stop {
  let s = Scope::new(kind.2, { at: "r", entity: query.entity, })
  let conds = kind.1.map_or([], why => [self.applies(why)])
  for x in conjuncts(kind.0.where_) {
    conds.push(self.show(s, x))
  }
  // The query asks nothing of the caller, so in its condition there is none.
  for x in conjuncts(settled(query.where_, self.args)) {
    conds.push(self.show(s.of_nobody(), x))
  }
  (s, conds)
}

///|
/// `FROM` and `WHERE` of the rows of a query.
fn Print::lines(self : Print, s : Scope, conds : Array[String]) -> String {
  let lines = [
    "  FROM \{self.from(s.line.entity)} \{s.line.at}",
    ..s.joins.map(j => "  \{j.text}"),
  ]
  if !conds.is_empty() {
    // Each on a line of its own, where they are few enough.
    let conds = if conds.length() > 32 { [self.all(conds)] } else { conds }
    lines.push(" WHERE \{conds.map(closed).join("\n   AND ")}")
  }
  lines.join("\n")
}

///|
/// The rows that come after this one. Where all go the same way both are compared as a whole, which
/// an index serves; where they do not, the first is told for itself, so that one can begin there.
fn Print::beyond(
  self : Print,
  keys : Array[String],
  from : Array[String],
  desc : Array[Bool],
) -> String {
  let keys = keys.map(closed)
  let from = from.map(closed)
  let way = (i : Int32) => if desc[i] { "<" } else { ">" }
  if desc.iter().all(d => d == desc[0]) {
    return "(\{keys.join(", ")}) \{way(0)} (\{from.join(", ")})"
  }
  let arms = keys.mapi((i, k) => {
    let same = keys[:i].iter().mapi((j, x) => "\{x} = \{from[j]}").collect()
    self.all([..same, "\{k} \{way(i)} \{from[i]}"])
  })
  self.all(["\{keys[0]} \{way(0)}= \{from[0]}", self.any(arms)])
}

///|
/// The row that was the last, as it is now, if he still sees it.
fn Print::last_row(
  self : Print,
  query : @plan.QueryPlan,
  sorts : Array[(@plan.Ast, Bool)],
  id : String,
) -> String raise @run.Stop {
  let line = { at: "r", entity: query.entity, }
  let s = Scope::new(Nobody, line, loose=true)
  let cols = []
  for i, by in sorts {
    cols.push("\{self.key(s, by.0)} AS k\{i + 1}")
  }
  cols.push(
    "\{self.holds(self.any_gone(s, by_person(sorts, query.entity)))} AS gone",
  )
  let conds = [
    "\{id_of("r")} = \{self.bind("after", Id(query.entity), Text(id))}",
    self.any_lets_through(s.joins, query.under, line, loose=true),
  ]
  "_from AS (\nSELECT \{cols.join(", ")}\n\{self.lines(s, conds)}\n)"
}

///|
/// Personal data the rows are ordered by, that asked to tell whether somebody still counts as well.
fn by_person(
  sorts : Array[(@plan.Ast, Bool)],
  entity : String,
) -> Array[@plan.Ast] {
  let out = []
  let add = (x : @plan.Ast) => if !out.contains(x) { out.push(x) }
  for s in sorts {
    each_part(s.0, x => if x is Cell(_, path) && path.ty.personal() { add(x) })
    for one in s.0.goes_by() {
      guard one.path.ty.personal() else { continue }
      add(
        match one.beside {
          None => Cell(Line, { ..one.path, from: entity, })
          // Of the rows of another table nobody can tell here whether it was erased: that is not opened.
          Some(b) => Cell(Beside(b.number), one.path)
        },
      )
    }
  }
  out
}

///|
fn Print::any_gone(
  self : Print,
  s : Scope,
  people : Array[@plan.Ast],
) -> String raise @run.Stop {
  let out = []
  for x in people {
    out.push(self.erased(s, x))
  }
  self.any(out)
}

///|
/// What a cursor has brought back.
fn Print::known_key(
  self : Print,
  name : String,
  key : @driver.SqlValue,
  query : @plan.QueryPlan,
) -> String raise @run.Stop {
  match key {
    Text(s) => self.bind(name, Text(0, 0), Text(s))
    Int(n) => self.bind(name, Int, Int(n))
    Bool(b) => self.bind(name, Bool, Bool(b))
    _ => raise stale(query)
  }
}

///|
/// For each argument that has to name rows he sees, whether he sees every one, as `_named1` and on.
fn Print::named(
  self : Print,
  query : @plan.QueryPlan,
) -> Array[String] raise @run.Stop {
  let out = []
  for arg in query.args {
    guard arg.visible_by is Some(under) else { continue }
    let ids = ids_given(self.args.get(arg.name).unwrap_or(Null))
    let seen = if ids.is_empty() {
      self.truth(true)
    } else {
      guard target(arg.ty) is Some(to) else {
        raise Broken("\{query.name}: \{arg.name} is no id")
      }
      let host = { at: self.name("x"), entity: to, }
      let s = Scope::new(Nobody, host)
      let conds = [
        self.one_of(host, ids, "arg \{arg.name}"),
        self.any_lets_through(s.joins, under, host, loose=false),
      ]
      "(SELECT COUNT(*) \{from_where(self.from(to), host.at, s.joins, conds)}) = \{ids.length()}"
    }
    out.push("\{seen} AS _named\{out.length() + 1}")
  }
  out
}

///|
/// The entity an id, or each id in a list, is of.
fn target(ty : @plan.TypePlan) -> String? {
  match ty.bare() {
    List(t) => t.points_to()
    _ => ty.points_to()
  }
}

///|
/// The ids in an argument, each once.
fn ids_given(value : @plan.Value) -> Array[String] {
  match value {
    Text(id) => [id]
    Many(all) => {
      let ids : Map[String, Unit] = Map([])
      for one in all {
        if one is Text(id) {
          ids[id] = ()
        }
      }
      ids.keys().collect()
    }
    _ => []
  }
}

///|
/// The columns kept on record by which this query looks for a row: whoever asks has the value
/// already, and that he has asked is put on record whether there is such a row or not.
fn looked_up(
  program : @plan.Program,
  query : @plan.QueryPlan,
) -> Array[@plan.Path] {
  guard query.under is [first, .. rest] else { return [] }
  first.only_by.filter(path => {
    goes_on_record(program, path) &&
    rest.iter().all(p => p.only_by.iter().any(q => q.same_column(path)))
  })
}

///|
/// The columns that bring what a query shows under one name.
fn Print::shown(
  self : Print,
  s : Scope,
  show : @plan.ShowPlan,
) -> Array[String] raise @run.Stop {
  match show.what {
    Id => ["\{id_of(s.line.at)} AS \{@names.column(show.name)}"]
    // It comes with every row.
    Version(None) => []
    Version(Some(path)) => {
      guard path.ty.points_to() is Some(to) else {
        raise Broken("\{show.name}: \{path.text()} leads to no row")
      }
      let hop : @plan.Hop = {
        via: path.column,
        to,
        maybe: path.ty is Opt(_),
        now: false,
      }
      let (host, _) = self.walk(s, s.line, [..path.hops, hop], s.loose)
      [
        "\{host.at}.\{@names.own(Version)} AS \{@names.column(show.name)}",
        "\{id_of(host.at)} AS \{@names.column("\{show.name}#")}",
      ]
    }
    Column(path, if_visible~) => self.brings(s, show.name, path, if_visible)
    Told(x, _) =>
      ["\{self.show(s, settled(x, self.args))} AS \{@names.column(show.name)}"]
  }
}

///|
fn Print::statement(
  self : Print,
  text : String,
  kinds : Array[(@plan.PolicyPlan, Int32?, Caller)],
) -> Statement {
  let (text, binds) = self.finished(text)
  {
    text,
    binds,
    whys: self.whys,
    kinds: kinds.map(k => (k.0, k.1)),
    entities: self.entities,
    kept: self.kept,
  }
}
