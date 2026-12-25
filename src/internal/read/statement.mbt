///|
/// What the rows are ordered by, the id of the row last.
fn Print::sorts(self : Print) -> Array[(@plan.Ast, Bool)] raise @run.Stop {
  let by : Array[@plan.SortPlan] = match self.query.order {
    Sorted(by) => by
    Chosen(arg, each) => {
      guard self.args.get(arg) is Some(Text(chosen)) &&
        each.iter().find_first(o => o.0 == chosen) is Some(order) else {
        raise Broken(
          "\{self.query.name}: \{arg} is none of the orders declared",
        )
      }
      order.1
    }
    Nearest(_, ..) => raise not_yet("the nearest rows")
  }
  let out = by.map(s => (settled(s.by, self.args), s.desc))
  out.push((IdOf(Line), by.last().map_or(false, s => s.desc)))
  out
}

///|
fn order_by(at : String, sorts : Array[(@plan.Ast, Bool)]) -> String {
  sorts
  .mapi((i, s) => "\{at}k\{i + 1}\{if s.1 { " DESC" } else { "" }}")
  .join(", ")
}

///|
/// The statement of one page: `limit` rows, and one more that only tells whether there are others.
/// `until`: a condition on the row that is told along with it, as `_until`.
///
/// `None`: no policy is for this caller and there is nothing to ask of the database.
fn Print::page(
  self : Print,
  limit : Int32,
  until~ : @plan.Ast?,
) -> Statement? raise @run.Stop {
  let sorts = self.sorts()
  let cond = conjuncts(settled(self.query.where_, self.args))
  let applied : Array[Int32?] = []
  let branches = []
  for p in self.query.under {
    guard self.enter(p.who) is Some((applies, me)) else { continue }
    applied.push(
      if applies == "" {
        None
      } else {
        self.whys.search_by(w => w.who == p.who)
      },
    )
    let s = Scope::new(me)
    let conds = if applies == "" { [] } else { [applies] }
    for x in conjuncts(p.where_) {
      conds.push(self.show(s, x))
    }
    // The query asks nothing of the caller, so in its condition there is none.
    for x in cond {
      conds.push(self.show({ ..s, me: Nobody, }, x))
    }
    let keys = []
    for i, by in sorts {
      keys.push("\{self.show({ ..s, me: Nobody, }, by.0)} AS k\{i + 1}")
    }
    let lines = [
      "SELECT \{keys.join(", ")}",
      "  FROM \{self.from(self.query.entity)} r",
      ..s.joins.map(j => "  \{j.2}"),
    ]
    if !conds.is_empty() {
      lines.push(" WHERE \{conds.join("\n   AND ")}")
    }
    lines.push(" ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1}")
    branches.push(lines.join("\n"))
  }
  if branches.is_empty() {
    if self.by.layers.is_empty() {
      return None
    }
    // Whether he is who he says comes before whether he may.
    return Some(
      self.statement("WITH \{self.me()}\nSELECT _me._admit FROM _me", applied),
    )
  }
  let hits = match branches {
    [one] => one
    all =>
      // The same row by two policies is one row.
      all.mapi((i, b) => "SELECT * FROM (\n\{b}\n) b\{i + 1}").join("\nUNION\n")
  }
  let s = Scope::new(Nobody, loose=true)
  let cols = ["r.\{column("id")} AS _id", "r.\{version} AS _version"]
  for show in self.query.shows {
    let name = quoted(show.name)
    match show.what {
      Id => cols.push("r.\{column("id")} AS \{name}")
      Column(path, if_visible=false) =>
        cols.push("\{self.column(s, "r", path)} AS \{name}")
      Column(path, if_visible=true) => {
        let seen = self.seen(s, path)
        cols.push(
          "CASE WHEN \{seen} THEN \{self.column(s, "r", path)} END AS \{name}",
        )
        cols.push("(\{seen}) IS TRUE AS \{quoted("\{show.name}?")}")
      }
      Told(_, _) => raise not_yet("something worked out for each row")
    }
  }
  if until is Some(cond) {
    cols.push("(\{self.show(s, cond)}) IS TRUE AS _until")
  }
  // Only here is it known what is asked of him.
  let me = self.me()
  let whys = self.whys.map(w => "_me.\{w.name}")
  let top = if branches.length() == 1 {
    "_hit"
  } else {
    "(SELECT * FROM _hit ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1})"
  }
  let text = [
    "WITH \{me},",
    "_hit AS (\n\{hits}\n)",
    "SELECT \{["_me._admit", ..whys, ..cols].join(",\n       ")}",
    "  FROM _me LEFT JOIN \{top} t ON TRUE",
    "  LEFT JOIN \{self.from(self.query.entity)} r ON r.\{column("id")} = t.k\{sorts.length()}",
    ..s.joins.map(j => "  \{j.2}"),
    " ORDER BY \{order_by("t.", sorts)}",
  ].join("\n")
  Some(self.statement(text, applied))
}

///|
fn Print::statement(
  self : Print,
  text : String,
  applied : Array[Int32?],
) -> Statement {
  let (text, binds) = self.finished(text)
  {
    text,
    binds,
    admission: admission(self.by).map(a => a.1),
    whys: self.whys,
    applied,
    entities: self.entities,
  }
}
