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
  let under = self.under.filter(p => {
    p.shows.iter().any(c => same_column(c.path, path))
  })
  self.any_lets_through(s.joins, under, s.line, loose=s.loose)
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
    _ => raise Broken("only a column that is personal can be erased")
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
  let kept = if self.tables.has_mark(place.host.entity, place.column) {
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
  "(\{kept} OR \{self.going(s, place)})"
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
      any.push(
        "EXISTS (SELECT 1 FROM \{@names.kernel_table(Erasing)} g WHERE g.\"who\" = '\{o.to}' AND g.\"id\" = \{id})",
      )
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
