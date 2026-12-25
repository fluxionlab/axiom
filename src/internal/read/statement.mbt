// How the parts are put together to the one statement of a query.
//
// `_me` is who is calling, `_hit` the rows that some policy for him lets through and the query asks
// for, in order and only as many as fit on a page. Every other column is fetched for those.

///|
priv struct Statement {
  text : String
  binds : Array[@driver.SqlValue]
  whys : Array[Why]
  /// Each policy that is for his kind of caller, by the place in `whys`; none where nothing is asked
  /// of him.
  kinds : Array[Int32?]
  /// The entities it reads.
  entities : Array[String]
}

///|
/// What the rows are ordered by, the id of the row last.
fn Print::sorts(
  self : Print,
  query : @plan.QueryPlan,
) -> Array[(@plan.Ast, Bool)] raise @run.Stop {
  let by : Array[@plan.SortPlan] = match query.order {
    Sorted(by) => by
    Chosen(arg, each) => {
      guard self.args.get(arg) is Some(Text(chosen)) &&
        each.iter().find_first(o => o.0 == chosen) is Some(order) else {
        raise Broken("\{query.name}: \{arg} is none of the orders declared")
      }
      order.1
    }
    Nearest(_, ..) => raise not_yet("\{query.name}: the nearest rows")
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
/// `None`: no policy is for this kind of caller, and there is nothing to ask of the database.
fn Print::page(
  self : Print,
  query : @plan.QueryPlan,
  limit : Int32,
  until~ : @plan.Ast?,
) -> Statement? raise @run.Stop {
  let sorts = self.sorts(query)
  let cond = conjuncts(settled(query.where_, self.args))
  let kinds = []
  let branches = []
  for p in query.under {
    if self.enter(p.who) is Some((why, me)) {
      kinds.push(why)
      branches.push(self.branch(query, p, why, me, cond, sorts, limit))
    }
  }
  if branches.is_empty() {
    if self.by.layers.is_empty() {
      return None
    }
    // Whether he is who he says comes before whether he may.
    return Some(
      self.statement("WITH \{self.me()}\nSELECT _me._admit FROM _me", kinds),
    )
  }
  let hits = match branches {
    [one] => one
    all =>
      // The same row by two policies is one row.
      all.mapi((i, b) => "SELECT * FROM (\n\{b}\n) b\{i + 1}").join("\nUNION\n")
  }
  let top = if branches.length() == 1 {
    "_hit"
  } else {
    "(SELECT * FROM _hit ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1})"
  }
  // There may be no row, and the one that tells who is calling comes all the same.
  let row = { at: "r", entity: query.entity, }
  let s = Scope::new(Nobody, row, loose=true)
  let cols = ["\{id_of("r")} AS _id", "r.\{@names.own(Version)} AS _version"]
  for show in query.shows {
    cols.append(self.shown(s, show))
  }
  if until is Some(cond) {
    cols.push("(\{self.show(s, cond)}) IS TRUE AS _until")
  }
  // Only here is it known what is asked of him.
  let me = self.me()
  let whys = self.whys.map(w => "_me.\{w.name}")
  let lines = [
    "WITH \{me},",
    "_hit AS (\n\{hits}\n)",
    "SELECT \{["_me._admit", ..whys, ..cols].join(",\n       ")}",
    "  FROM _me LEFT JOIN \{top} t ON TRUE",
    "  LEFT JOIN \{self.from(query.entity)} r ON \{id_of("r")} = t.k\{sorts.length()}",
    ..s.joins.map(j => "  \{j.text}"),
    " ORDER BY \{order_by("t.", sorts)}",
  ]
  Some(self.statement(lines.join("\n"), kinds))
}

///|
/// The rows one policy lets through, each as what the page is ordered by.
fn Print::branch(
  self : Print,
  query : @plan.QueryPlan,
  policy : @plan.PolicyPlan,
  why : Int32?,
  me : Caller,
  cond : Array[@plan.Ast],
  sorts : Array[(@plan.Ast, Bool)],
  limit : Int32,
) -> String raise @run.Stop {
  let s = Scope::new(me, { at: "r", entity: query.entity, })
  let conds = why.map_or([], why => [self.applies(why)])
  for x in conjuncts(policy.where_) {
    conds.push(self.show(s, x))
  }
  for x in cond {
    conds.push(self.show(s.of_nobody(), x))
  }
  let keys = []
  for i, by in sorts {
    keys.push("\{self.show(s.of_nobody(), by.0)} AS k\{i + 1}")
  }
  let lines = [
    "SELECT \{keys.join(", ")}",
    "  FROM \{self.from(query.entity)} r",
    ..s.joins.map(j => "  \{j.text}"),
  ]
  if !conds.is_empty() {
    lines.push(" WHERE \{conds.join("\n   AND ")}")
  }
  lines.push(" ORDER BY \{order_by("", sorts)} LIMIT \{limit + 1}")
  lines.join("\n")
}

///|
/// The columns that bring what a query shows under one name.
fn Print::shown(
  self : Print,
  s : Scope,
  show : @plan.ShowPlan,
) -> Array[String] raise @run.Stop {
  let name = @names.column(show.name)
  match show.what {
    Id => ["\{id_of(s.line.at)} AS \{name}"]
    Column(path, if_visible~) => {
      let place = self.cell(s, Line, path)
      if place.ty.personal() || place.ty.secret() || place.ty.on_record() {
        raise not_yet(
          "\{show.name}: a column that is personal, secret or kept on record",
        )
      }
      if if_visible {
        let seen = self.seen(s, path)
        [
          "CASE WHEN \{seen} THEN \{place.sql()} END AS \{name}",
          "(\{seen}) IS TRUE AS \{@names.column("\{show.name}?")}",
        ]
      } else {
        ["\{place.sql()} AS \{name}"]
      }
    }
    Told(_, _) =>
      raise not_yet("\{show.name}: something worked out for each row")
  }
}

///|
fn Print::statement(
  self : Print,
  text : String,
  kinds : Array[Int32?],
) -> Statement {
  let (text, binds) = self.finished(text)
  { text, binds, whys: self.whys, kinds, entities: self.entities, }
}
