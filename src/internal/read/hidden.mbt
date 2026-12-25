// What of a column may be seen: by a policy, before it is erased, by whose it is.

///|
/// One of these policies lets the row through. A policy speaks of that row and of the caller, and of
/// nothing around it.
fn Print::any_lets_through(
  self : Print,
  joins : Array[Join],
  under : Array[@plan.PolicyPlan],
  host : Host,
  loose~ : Bool,
) -> String raise @run.Stop {
  let any = []
  for p in under {
    if self.enter(p.who) is Some((why, me)) {
      let own = self.show({ ..Scope::new(me, host, loose~), joins, }, p.where_)
      any.push(
        match why {
          Some(why) => "(\{self.applies(why)} AND \{own})"
          None => own
        },
      )
    }
  }
  if any.is_empty() {
    "FALSE"
  } else {
    "(\{any.join(" OR ")})"
  }
}

///|
/// Whether one of the policies that show this column lets the row through.
fn Print::seen(
  self : Print,
  s : Scope,
  path : @plan.Path,
) -> String raise @run.Stop {
  let under = self.under.filter(p => gives(p, path))
  self.any_lets_through(s.joins, under, s.line, loose=s.loose)
}

///|
/// Whether a policy shows this column. One that shows none only counts rows: not even the id is told.
fn gives(policy : @plan.PolicyPlan, path : @plan.Path) -> Bool {
  if path.hops.is_empty() && path.column == "id" {
    !policy.shows.is_empty()
  } else {
    policy.shows.iter().any(c => same_column(c.path, path))
  }
}

///|
/// The same column at the end of the same way.
fn same_column(a : @plan.Path, b : @plan.Path) -> Bool {
  a.column == b.column &&
  a.hops.length() == b.hops.length() &&
  a.hops.zip(b.hops).iter().all(h => h.0.via == h.1.via)
}

///|
/// Personal data that a condition asks for, wherever it stands: the cell itself, be it inside of a
/// condition with a name.
fn Print::opened(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  match x {
    Cell(row, path) => {
      let place = self.cell(s, row, path)
      if place.ty.secret() {
        raise Broken("\{path.text()} is secret, and nothing goes by it")
      }
      place.sql()
    }
    Mine(path) if !path.ty.secret() =>
      match s.me {
        At(host) => self.place({ ..s, loose: true, }, host, path).sql()
        Layer(layer) => self.fetched(layer, Value(path))
        Nobody => raise Broken("a read asks a caller nobody is")
      }
    Apply(There, [x]) => self.opened(s, x)
    Apply(Inside, [_, x]) => self.show(s, x)
    _ => raise Broken("only a column that is personal can be erased")
  }
}

///|
/// Whether there is no value. Of personal data nothing is told by that but that there is no row it
/// could be of: what was erased was there.
fn Print::none(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  match x {
    Cell(row, path) if path.ty.personal() =>
      self.no_row(self.cell(s, row, path))
    Mine(path) if path.ty.personal() =>
      match s.me {
        At(host) => self.no_row(self.place({ ..s, loose: true, }, host, path))
        Layer(layer) => self.fetched(layer, NoRow(path))
        Nobody => raise Broken("a read asks a caller nobody is")
      }
    _ => "\{self.show(s, x)} IS NULL"
  }
}

///|
/// Whether there is no row the personal data here could be of: none to walk to, or none that the
/// column was computed from. It is never null.
fn Print::no_row(self : Print, place : Place) -> String {
  if place.ty is Opt(_) {
    "(\{place.sql()} IS NULL AND NOT \{self.marked(place)})"
  } else {
    "\{id_of(place.host.at)} IS NULL"
  }
}

///|
/// Whether the column says of itself that what was there was erased. It is never null.
fn Print::marked(self : Print, place : Place) -> String {
  if self.tables.has_mark(place.host.entity, place.column) {
    let mark = "\{place.host.at}.\{@names.erased_mark(place.column)}"
    if place.maybe {
      "COALESCE(\{mark}, FALSE)"
    } else {
      mark
    }
  } else if place.maybe {
    "(\{id_of(place.host.at)} IS NOT NULL AND \{place.sql()} IS NULL)"
  } else {
    "\{place.sql()} IS NULL"
  }
}

///|
/// Whether it was erased. It is never null.
fn Print::erased(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  match x {
    Cell(row, path) => self.gone_from(s, self.cell(s, row, path))
    Mine(path) =>
      match s.me {
        At(host) => {
          let s = { ..s, loose: true, }
          self.gone_from(s, self.place(s, host, path))
        }
        Layer(layer) => self.fetched(layer, Erased(path))
        Nobody => raise Broken("a read asks a caller nobody is")
      }
    Apply(There | Inside, [x, ..]) => self.erased(s, x)
    _ => raise Broken("only a column that is personal can be erased")
  }
}

///|
/// The same of a column where it is kept. Where there is no row to walk to nothing was erased: there
/// is nothing, which is something else.
fn Print::gone_from(
  self : Print,
  s : Scope,
  place : Place,
) -> String raise @run.Stop {
  if !place.ty.personal() {
    return "FALSE"
  }
  let going = self.going(s, place)
  // Where there was nothing, there is nothing to erase.
  let going = if place.ty is Opt(_) {
    "(\{place.sql()} IS NOT NULL AND \{going})"
  } else {
    going
  }
  "(\{self.marked(place)} OR \{going})"
}

///|
/// Whether the one whose it is is being erased, which may take more than one transaction: from the
/// first on it counts as erased. The table is empty most of the time.
fn Print::going(
  self : Print,
  s : Scope,
  place : Place,
) -> String raise @run.Stop {
  let any = []
  for o in place.owners {
    if !o.shared {
      let id = self.walk_from(s, place, o.path)
      let going = (to : String, whom : String) => {
        "EXISTS (SELECT 1 FROM \{@names.kernel_table(Erasing)} g WHERE g.\"who\" = '\{to}' AND g.\"id\" \{whom})"
      }
      any.push(going(o.to, "= \{id}"))
      if self.account_of(o.to, id) is Some((to, account)) {
        any.push(going(to, "IN \{account}"))
      }
    }
  }
  if any.is_empty() {
    // It would stay readable after whoever it is of was erased.
    raise Broken(
      "\{place.host.entity}.\{place.column} is personal, and nobody is said to be the one it is of",
    )
  }
  if any is [one] {
    one
  } else {
    "(\{any.join(" OR ")})"
  }
}

///|
/// Of somebody without an account, whose row has this id: the account that has turned out to be his,
/// if one has. It tells the entity of the account, and what selects its id.
fn Print::account_of(
  self : Print,
  entity : String,
  id : String,
) -> (String, String)? raise @run.Stop {
  guard self.program.contacts.iter().find_first(c => c.entity == entity)
    is Some(c) &&
    c.never is None else {
    return None
  }
  guard self.program.entity(c.same_as) is Some(e) &&
    e.column(c.account) is Some(account) &&
    account.ty.points_to() is Some(to) else {
    raise Broken("\{c.same_as}.\{c.account} names no account")
  }
  let conds = ["w.\{@names.column(c.contact)} = \{id}"]
  if c.while_ is Some((state, those)) {
    let those = those.map(s => self.text(s))
    conds.push("w.\{@names.column(state)} IN (\{those.join(", ")})")
  }
  Some(
    (
      to,
      "(SELECT w.\{@names.column(c.account)} FROM \{self.from(c.same_as)} w WHERE \{conds.join(" AND ")})",
    ),
  )
}

///|
/// The column at the end of a path that starts from the row the place is in.
fn Print::walk_from(
  self : Print,
  s : Scope,
  place : Place,
  path : @plan.Path,
) -> String raise @run.Stop {
  let (host, maybe) = self.walk(s, place.host, path.hops, place.maybe)
  self.at_home(s, host, path.column, maybe).sql()
}

///|
/// The columns that bring one column of the row, under this name and what follows it: `?` whether he
/// may see it, `!` whether it was erased; where a look at it is kept on record, `#` the row it is in,
/// `@1` and on whose it is, and `=1` and on whose account that is where he had none.
fn Print::brings(
  self : Print,
  s : Scope,
  name : String,
  path : @plan.Path,
  if_visible : Bool,
) -> Array[String] raise @run.Stop {
  let place = self.cell(s, Line, path)
  let gone = if place.ty.personal() {
    Some(self.gone_from(s, place))
  } else {
    None
  }
  let may = if if_visible { [self.seen(s, path)] } else { [] }
  if place.ty.secret() {
    may.push(self.is_his(s, place))
  }
  let out = []
  // What he may not see does not leave the database, nor what is only still there.
  let when = [..may, ..gone.map_or([], gone => ["NOT \{gone}"])]
  out.push(
    if when.is_empty() {
      "\{place.sql()} AS \{@names.column(name)}"
    } else {
      "CASE WHEN \{when.join(" AND ")} THEN \{place.sql()} END AS \{@names.column(name)}"
    },
  )
  if !may.is_empty() {
    out.push("(\{may.join(" AND ")}) IS TRUE AS \{@names.column("\{name}?")}")
  }
  if gone is Some(gone) {
    let gone = [..may, gone].join(" AND ")
    out.push("(\{gone}) IS TRUE AS \{@names.column("\{name}!")}")
  }
  if goes_on_record(self.program, path) {
    self.holder_and_owners(s, name, path, out)
  }
  out
}

///|
/// In which row a column is, as it is declared, and whose it is.
fn Print::holder_and_owners(
  self : Print,
  s : Scope,
  name : String,
  path : @plan.Path,
  out : Array[String],
) -> Unit raise @run.Stop {
  let (holder, _) = self.walk(s, s.line, path.hops, s.loose)
  out.push("\{id_of(holder.at)} AS \{@names.column("\{name}#")}")
  let place = self.cell(s, Line, path)
  self.kept.push({
    name,
    column: path.column,
    entity: holder.entity,
    may_be_none: self.program
    .entity(holder.entity)
    .bind(e => e.column(path.column))
    is Some({ ty: Opt(_), .. }),
    owners: place.owners,
    accounts: self.accounts_of(place.owners),
  })
  for i, o in place.owners {
    let id = self.walk_from(s, place, o.path)
    out.push("\{id} AS \{@names.column("\{name}@\{i + 1}")}")
    if self.account_of(o.to, id) is Some((_, account)) {
      out.push("\{account} AS \{@names.column("\{name}=\{i + 1}")}")
    }
  }
}

///|
/// For each of them who has no account, of which entity the one is that may turn out to be his.
fn Print::accounts_of(
  self : Print,
  owners : Array[@plan.OwnerPlan],
) -> Array[String?] raise @run.Stop {
  let out = []
  for o in owners {
    out.push(self.account_of(o.to, "").map(a => a.0))
  }
  out
}

///|
/// The same kind of caller, let through only where he counts on every layer.
fn waiving_nothing(who : @plan.WhoPlan) -> @plan.WhoPlan {
  {
    ..who,
    waiver: None,
    layer: who.layer.map(l => { ..l, as_: waiving_nothing(l.as_), }),
  }
}

///|
/// Whether it is his own, or he is one of those it was shared with: one of his layers is that row,
/// and each of those by which a policy here is for him counts. Whoever is let through although he
/// does not count is shown no secret.
fn Print::is_his(
  self : Print,
  s : Scope,
  place : Place,
) -> String raise @run.Stop {
  let any = []
  for p in self.under {
    guard p.who.kind is Account && layer_of(self.by, p.who) is Some(layer) else {
      continue
    }
    let why = self.applies(self.why(waiving_nothing(p.who), layer))
    for i, l in self.by.layers[:layer + 1] {
      for o in place.owners {
        let account = self.account_of(o.to, "").map(a => a.0)
        guard o.to == l.of || account == Some(l.of) else { continue }
        let id = self.walk_from(s, place, o.path)
        let whose = match self.account_of(o.to, id) {
          Some((to, account)) if to == l.of => account
          _ => id
        }
        let own = "(\{why} AND \{whose} = \{self.caller(i)})"
        if !any.contains(own) {
          any.push(own)
        }
      }
    }
  }
  if any.is_empty() {
    "FALSE"
  } else {
    "(\{any.join(" OR ")})"
  }
}
