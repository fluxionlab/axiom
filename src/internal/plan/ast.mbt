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
  /// Whether the caller of this kind whose row has this id still counts.
  IsLive(WhoPlan, Ast)
  Lit(Lit)
  /// The moment it is done, one for the whole dispatch.
  Now
  Apply(Op, Array[Ast])
  /// A condition with a name, said of a row.
  Held(HeldPlan)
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
/// somebody is not a part of it.
pub fn Ast::walk(self : Ast, visit : (Ast) -> Unit) -> Unit {
  visit(self)
  match self {
    Apply(_, parts) => parts.each(p => p.walk(visit))
    Held(h) => h.body.walk(visit)
    IsLive(_, id) => id.walk(visit)
    _ => ()
  }
}
