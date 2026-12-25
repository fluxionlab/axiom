///|
/// A value written into a declaration.
#derive(Eq, Debug)
pub(all) enum Lit {
  NoValue
  Text(String)
  Int(Int64)
  Bool(Bool)
  /// Milliseconds.
  Span(Int64)
  /// The number without its point, and the digits after it.
  Decimal(Int64, Int32)
  /// One of the values of a choice or a state.
  Choice(String)
  /// Later than any moment.
  Forever
}

///|
/// Which way a division that does not come out even goes.
#derive(Eq, Debug)
pub(all) enum Round {
  Down
  Up
  HalfEven
}

///|
#derive(Eq, Debug)
pub(all) enum Op {
  Add
  Sub
  /// By a whole number.
  Times
  /// By a whole number; the third part is the result where that is zero.
  Over(Round)
  /// A moment and a length of time after it.
  Later
  /// The length of time from the second moment to the first.
  Since
  Less
  AtMost
  Equal
  /// The first is one of the others.
  In
  Contains
  And
  Or
  Not
  IsNone
  /// `Known(b)` of an optional value and a condition on it: `b` where there is no value, the
  /// condition where there is.
  Known(Bool)
  /// The same of personal data: what counts where it is erased.
  UnlessErased(Bool)
  /// The value of an optional one, in the condition of `Known`.
  There
  /// The value of personal data, in the condition of `UnlessErased`.
  Opened
  OrElse
  OrErased
  /// What a payload says a column shall become, or what it is now where the payload says nothing.
  OrKeep
  If
  /// With the key of this name.
  Digest(String)
}

///|
/// An expression with its types taken off. The checks, the listing, the evaluator and the printers
/// of SQL see all of it.
#derive(Eq, Debug)
pub(all) enum Ast {
  Cell(Row, Path)
  IdOf(Row)
  /// A column of the caller.
  Mine(Path)
  MineId
  /// What the credentials say of him; none where they do not say it.
  Claim(String, TypePlan)
  /// Whether the caller of this kind whose row has this id still counts: all of `counted_by` holds.
  IsLive(WhoPlan, Ast)
  Lit(Lit)
  /// The moment it is done, one for the whole dispatch.
  Now
  Apply(Op, Array[Ast])
  /// A condition with a name, said of a row.
  Held(HeldPlan)
  /// What the payload gives for this item.
  Arg(String)
  /// There is such a row in another table.
  Has(HasPlan)
}

///|
#derive(Eq, Debug)
pub(all) struct HasPlan {
  /// The entity the row is of.
  of : String
  /// The same as it was declared, where the author had it in hand.
  used : EntityPlan?
  /// `Beside` of this number is the row, in `cond` only. Every `Has` inside has a lower one.
  row : Int32
  cond : Ast
}

///|
#derive(Eq, Debug)
pub(all) struct HeldPlan {
  name : String
  /// The entity it is about.
  of : String
  /// The row it is said of, and the references walked from there.
  on : Row
  at : Array[Hop]
  /// As it was declared: about `Host`.
  body : Ast
}

///|
/// The parts right under it. Every kind of node is written here, so that a new one cannot be passed
/// over by what goes through an expression.
pub fn Ast::parts(self : Ast) -> Array[Ast] {
  match self {
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | Arg(_) => []
    IsLive(_, id) => [id]
    Apply(_, parts) => parts
    Held(h) => [h.body]
    Has(h) => [h.cond]
  }
}

///|
/// Visits it and every part of it, the conditions with a name included. What `is_live` asks of
/// somebody is not a part of it.
pub fn Ast::walk(self : Ast, visit : (Ast) -> Unit) -> Unit {
  visit(self)
  self.parts().each(p => p.walk(visit))
}

///|
/// The highest number of a `Has` in it; 0 where there is none.
pub fn Ast::highest(self : Ast) -> Int32 {
  let mut most = 0
  self.walk(x => if x is Has(h) && h.row > most { most = h.row })
  most
}

///|
/// The same, the rows of other tables numbered in the order they are written: numbers that only keep
/// one row apart from another say nothing to a reader.
pub fn Ast::numbered(self : Ast) -> Ast {
  let mut last = 0
  fn go(x : Ast, now : Map[Int32, Int32]) -> Ast {
    let row = (r : Row) => {
      match r {
        Beside(n) => Beside(now.get(n).unwrap_or(n))
        r => r
      }
    }
    match x {
      Cell(r, path) => Cell(row(r), path)
      IdOf(r) => IdOf(row(r))
      IsLive(who, id) => IsLive(who, go(id, now))
      Apply(op, parts) => Apply(op, parts.map(p => go(p, now)))
      Held(h) => Held({ ..h, on: row(h.on), })
      Has(h) => {
        last += 1
        let number = last
        let now = now.copy()
        now[h.row] = number
        Has({ ..h, row: number, cond: go(h.cond, now), })
      }
      Mine(_) | MineId | Claim(_, _) | Lit(_) | Now | Arg(_) => x
    }
  }

  go(self, Map([]))
}
