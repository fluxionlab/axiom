// What always holds of a row is judged before it is written, on what is held. The database is told it
// as well and has the last word: it judges what is there in the end, with all that was added to it.

///|
/// A condition on the row alone, as its table can say it; none where it speaks of more than that, or
/// of what the database does not work out the same way.
fn Table::said(
  self : Table,
  x : @plan.Ast,
  dialect : @driver.Dialect,
) -> String? {
  let each = (parts : Array[@plan.Ast]) => {
    let out = []
    for part in parts {
      guard self.said(part, dialect) is Some(one) else { return None }
      out.push(one)
    }
    Some(out)
  }
  let two = (a : @plan.Ast, b : @plan.Ast, f : (String, String) -> String) => {
    guard each([a, b]) is Some([a, b]) else { return None }
    Some("(\{f(a, b)})")
  }
  let alike = (a, b, sign : String) => {
    guard self.digits(a) == self.digits(b) else { return None }
    two(a, b, (a, b) => "\{a} \{sign} \{b}")
  }
  match x {
    Lit(v) =>
      match v {
        NoValue => Some("NULL")
        Text(t) | Choice(t) if !t.iter().any(c => c < ' ') =>
          Some("'\{t.replace_all(old="'", new="''")}'")
        Int(n) | Span(n) | Decimal(n, _) if n > -9223372036854775807L =>
          Some(whole_number(n, dialect))
        Forever => Some(whole_number(9223372036854775807L, dialect))
        Bool(b) =>
          Some(
            match dialect {
              Postgres => b.to_string()
              Sqlite => if b { "1" } else { "0" }
            },
          )
        _ => None
      }
    Cell(Host, path) if path.hops is [] =>
      match self.column(path.column) {
        Some(c) if !c.ty.any_personal() &&
          !c.ty.secret() &&
          !(c.ty.bare() is (Json | Blob | Vector(_) | List(_) | Record(_))) =>
          Some(@names.column(c.name))
        _ => None
      }
    IdOf(Host) => Some(@names.column("id"))
    Held(h) if h.on is Host && h.at is [] => self.said(h.body, dialect)
    Apply(And, parts) => each(parts).map(all => "(\{all.join(" AND ")})")
    Apply(Or, parts) => each(parts).map(all => "(\{all.join(" OR ")})")
    Apply(Not, [a]) => self.said(a, dialect).map(a => "(NOT \{a})")
    Apply(Equal, [a, b]) => alike(a, b, "=")
    Apply(Less, [a, b]) => alike(a, b, "<")
    Apply(AtMost, [a, b]) => alike(a, b, "<=")
    Apply(Add, [a, b]) => alike(a, b, "+")
    Apply(Sub, [a, b]) => alike(a, b, "-")
    Apply(Times, [a, b]) => two(a, b, (a, b) => "\{a} * \{b}")
    Apply(In, [a, _, ..] as all) if all
      .iter()
      .all(b => {
        self.digits(b) == self.digits(a) && !(b is (Arg(_, _) | Lit(Empty)))
      }) =>
      each(all).map(all => "(\{all[0]} IN (\{all[1:].to_owned().join(", ")}))")
    Apply(IsNone, [a]) => self.said(a, dialect).map(a => "(\{a} IS NULL)")
    Apply(Known(true), [a, b]) => two(a, b, (a, b) => "\{a} IS NULL OR \{b}")
    Apply(Known(false), [a, b]) =>
      two(a, b, (a, b) => "\{a} IS NOT NULL AND \{b}")
    Apply(There, [a]) => self.said(a, dialect)
    Apply(OrElse, [a, b]) if self.digits(a) == self.digits(b) =>
      two(a, b, (a, b) => "COALESCE(\{a}, \{b})")
    Apply(If, [c, a, b]) if self.digits(a) == self.digits(b) =>
      each([c, a, b]).map(all => {
        "(CASE WHEN \{all[0]} THEN \{all[1]} ELSE \{all[2]} END)"
      })
    _ => None
  }
}

///|
/// The digits after the point: a decimal is kept without its point, so only those with as many can
/// be put beside each other as they are.
fn Table::digits(self : Table, x : @plan.Ast) -> Int32 {
  match x {
    Lit(Decimal(_, n)) => n
    Cell(Host, path) if path.hops is [] =>
      match self.column(path.column) {
        Some(c) => if c.ty.bare() is Decimal(_, n) { n } else { 0 }
        None => 0
      }
    Held(_) => 0
    Apply(Add | Sub | Times | There, [a, ..]) | Apply(OrElse, [a, _]) =>
      self.digits(a)
    Apply(If, [_, a, _]) => self.digits(a)
    _ => 0
  }
}

///|
/// PostgreSQL takes a short one for a small one, and two small ones may not add up.
fn whole_number(n : Int64, dialect : @driver.Dialect) -> String {
  match dialect {
    Postgres => "((\{n})::bigint)"
    Sqlite => "(\{n})"
  }
}

///|
/// The check with this name in the database, and the entity it is of.
fn Tables::check_that_broke(
  self : Tables,
  told : String?,
) -> (String, @plan.CheckPlan)? {
  guard told is Some(told) else { return None }
  for t in self.tables {
    guard self.program.limits_of(t.name) is Some(limits) else { continue }
    for i, check in limits.checks {
      if told == bare(@names.row_check(t.name, i)) {
        return Some((t.name, check))
      }
    }
  }
  None
}
