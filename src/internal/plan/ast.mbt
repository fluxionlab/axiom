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
  /// The first is one of the others. Where the only other one is an argument with a list, it is one of
  /// that list.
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
  /// `[Cell(Line, _), other]`: a column that only some of the policies show, and what it counts as in
  /// a row he sees by none of those. Only a query has it.
  OrHidden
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
  /// Whether the caller of this kind whose row has this id still counts.
  IsLive(WhoPlan, Ast)
  Lit(Lit)
  /// The moment it is done, one for the whole dispatch.
  Now
  Apply(Op, Array[Ast])
  /// A condition with a name, said of a row.
  Held(HeldPlan)
  /// An argument of a query, by its name. Only the condition, the order and the shows of that query
  /// have it: neither a policy nor anything on the side that writes.
  Arg(String, TypePlan)
  /// A condition that goes by this argument, which may be left out. Where it is, the condition counts
  /// as not written, under `And`, `Or` and `Not` alike. Only a query has it.
  IfGiven(String, Ast)
  /// What there is in another table. Only policies and queries have it. A rule, a limit, a named
  /// condition and `live` cannot say it, for what it reads is not locked; whoever computes one of
  /// those meets it only by an error of the kernel.
  Beside(BesidePlan)
}

///|
/// What is asked of the rows of another table.
#derive(Eq, Debug)
pub(all) enum Asked {
  /// Whether there is one.
  There
  HowMany
}

///|
/// The rows of another table that are asked about together.
#derive(Eq, Debug)
pub(all) struct BesidePlan {
  asked : Asked
  entity : String
  /// By which name `where_` speaks of a row there: `Row::Beside(number)`. The innermost is 0, and
  /// one around another has a greater number.
  number : Int32
  /// The policies by which a row there is seen, whole, as a policy is had only by its value. One that
  /// is no use to the caller shows no row. None: every row counts, which only a policy may say.
  under : Array[PolicyPlan]?
  /// The row is the one this reference of `Line` points at, which is what `visible_at` says. It
  /// stands in `where_` as well.
  at : Path?
  where_ : Ast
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
/// Visits it and every part of it, the conditions with a name included. What `is_live` asks of
/// somebody is not a part of it, and neither is what the policies ask by which another table is seen.
pub fn Ast::walk(self : Ast, visit : (Ast) -> Unit) -> Unit {
  visit(self)
  match self {
    Apply(_, parts) => parts.each(p => p.walk(visit))
    Held(h) => h.body.walk(visit)
    IsLive(_, id) => id.walk(visit)
    IfGiven(_, x) => x.walk(visit)
    Beside(b) => b.where_.walk(visit)
    _ => ()
  }
}
