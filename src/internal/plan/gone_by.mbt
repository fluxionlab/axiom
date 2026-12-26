// What a query goes by. Whoever asks it can tell something of a column from which rows come back and in
// which order, though the column itself is not handed over.

///|
/// A column a condition or an order goes by, by the way that leads to it from the row.
#derive(Debug)
pub(all) struct GoneBy {
  /// The rows of another table it is a column of; None: of the row of the query.
  beside : BesidePlan?
  path : Path
  /// The arguments that are all given where it is gone by, of those that may be left out.
  if_given : Array[String]
}

///|
/// A row an expression speaks of: one of another table, or the one of the query, and the references
/// that lead on from there.
priv struct RowAt {
  beside : BesidePlan?
  hops : Array[Hop]
}

///|
/// A part that is still to be looked at, and what stands around it.
priv struct PartAt {
  part : Ast
  /// The row a condition with a name is said of.
  host : RowAt?
  /// The row of whoever is asked about by `IsLive`.
  he : RowAt?
  /// The other tables around it.
  inside : Array[BesidePlan]
  if_given : Array[String]
}

///|
/// All of them, from the left. A column that says itself what counts where he does not see it
/// (`OrHidden`) is none. Of the caller's own row nothing is told, and of somebody else's, where it is
/// asked whether he still counts, all that goes by. `host`: it is about one row, `Host`, and not about a line.
pub fn Ast::goes_by(self : Ast, host~ : Bool = false) -> Array[GoneBy] {
  let out : Array[GoneBy] = []
  // A chain of conditions may be long, so nothing here calls itself.
  let left : Array[PartAt] = [
    {
      part: self,
      host: if host {
        Some({ beside: None, hops: [], })
      } else {
        None
      },
      he: None,
      inside: [],
      if_given: [],
    },
  ]
  while left.pop() is Some(at) {
    let row = (of : Row) => {
      match of {
        Line => Some(RowAt::{ beside: None, hops: [], })
        Beside(n) =>
          at.inside
          .iter()
          .find_first(b => b.number == n)
          .map(b => { beside: Some(b), hops: [], })
        Host => at.host
        _ => None
      }
    }
    let told = (spot : RowAt?, path : Path) => {
      if spot is Some({ beside, hops, }) {
        out.push({
          beside,
          path: { ..path, hops: [..hops, ..path.hops], },
          if_given: at.if_given,
        })
      }
    }
    let told_id = (spot : RowAt?) => {
      match spot {
        Some({ beside, hops: [.. hops, last], }) =>
          told(Some({ beside, hops: hops.to_owned(), }), {
            from: "",
            hops: [],
            column: last.via,
            ty: Id(last.to),
          })
        spot => told(spot, { from: "", hops: [], column: "id", ty: Int, })
      }
    }
    match at.part {
      Cell(of, path) => told(row(of), path)
      IdOf(of) => told_id(row(of))
      Mine(path) => told(at.he, path)
      MineId => told_id(at.he)
      Held(h) =>
        left.push({
          ..at,
          part: h.body,
          host: row(h.on).map(r => { ..r, hops: [..r.hops, ..h.at], }),
        })
      IfGiven(name, then) =>
        left.push({ ..at, part: then, if_given: [..at.if_given, name], })
      Beside(b) =>
        left.push({ ..at, part: b.where_, inside: [..at.inside, b], })
      IsLive(who, id) => {
        left.push({ ..at, part: id, })
        let mut he = match id.bare_id() {
          Cell(of, path) => row(of).map(r => r.on(path))
          IdOf(of) => row(of)
          Mine(path) => at.he.map(r => r.on(path))
          MineId => at.he
          _ => None
        }
        for i, layer in who.layers() {
          if i > 0 && who.layers()[i - 1].layer is Some(l) {
            he = he.map(r => r.on(l.through))
          }
          for t in layer.terms() {
            left.push({ ..at, part: t.cond, he, })
          }
        }
      }
      Apply(OrHidden, [_, other]) => left.push({ ..at, part: other, })
      x =>
        for part in x.parts().rev_iter() {
          left.push({ ..at, part, })
        }
    }
  }
  out
}

///|
/// The row this reference of it points at.
fn RowAt::on(self : RowAt, path : Path) -> RowAt {
  let hop : Hop = {
    via: path.column,
    to: path.ty.points_to().unwrap_or(""),
    maybe: path.ty.nullable(),
    now: false,
  }
  { ..self, hops: [..self.hops, ..path.hops, hop], }
}

///|
/// An id without what only says that there is one.
fn Ast::bare_id(self : Ast) -> Ast {
  let mut x = self
  while x is Apply(There, [inner]) {
    x = inner
  }
  x
}

///|
/// Whether it asks if somebody still counts whom no column of a row names: whoever asks has named him,
/// and could name one after the other.
pub fn Ast::asks_who_counts(self : Ast) -> Bool {
  let mut hit = false
  self.walk(x => {
    if x is IsLive(_, id) &&
      !(id.bare_id() is (Cell(_, _) | IdOf(_) | Mine(_) | MineId)) {
      hit = true
    }
  })
  hit
}

///|
/// Whether a policy shows this column, by the way that leads to it. One that shows none only counts
/// rows: not even the id is told.
pub fn PolicyPlan::gives(self : PolicyPlan, path : Path) -> Bool {
  if path.hops.is_empty() && path.column == "id" {
    !self.shows.is_empty()
  } else {
    self.shows.iter().any(c => c.path.same_column(path))
  }
}

///|
/// The same column at the end of the same way.
pub fn Path::same_column(self : Path, other : Path) -> Bool {
  self.column == other.column &&
  self.hops.length() == other.hops.length() &&
  self.hops.zip(other.hops).iter().all(h => h.0.via == h.1.via)
}

///|
/// Whether it holds only where this column of `row` equals an argument that is always given. Personal
/// data that was erased equals none.
pub fn Ast::asks_that_equals(self : Ast, row : Row, path : Path) -> Bool {
  let is_it = (x : Ast) => {
    let mut x = x
    while x is Apply(There | Opened, [inner]) {
      x = inner
    }
    x is Cell(of, there) && of == row && there.same_column(path)
  }
  let left = [self]
  while left.pop() is Some(x) {
    match x {
      Apply(And, parts) => left.append(parts)
      Apply(UnlessErased(false) | Known(false), [_, then]) => left.push(then)
      Apply(Equal, [a, b]) =>
        if (is_it(a) && b.is_always_given()) ||
          (is_it(b) && a.is_always_given()) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn Ast::is_always_given(self : Ast) -> Bool {
  self is Arg(_, ty) && !ty.nullable()
}
