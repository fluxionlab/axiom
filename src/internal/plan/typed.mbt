///|
/// The type of what an expression comes to, as far as its parts tell it. `entity` is that of a row by
/// the way it stands in the expression, for its id. None where nothing tells, as of `none()`.
pub fn Ast::type_of(self : Ast, entity : (Row) -> String) -> TypePlan? {
  let of = (x : Ast) => x.type_of(entity)
  match self {
    Cell(_, path) | Mine(path) => Some(path.ty)
    IdOf(row) => Some(Id(entity(row)))
    // Whose id it is hangs on who calls, which the expression does not tell.
    MineId => None
    Claim(_, ty) => Some(Opt(ty))
    IsLive(_, _) | Held(_) | Beside(_) | Newborn(_) => Some(Bool)
    IfGiven(_, x) => of(x)
    Now | EvenLate(_) | Received => Some(Time)
    Arg(_, ty) | Setting(_, ty) | Answer(_, ty) => Some(ty)
    HowMany(_) => Some(Int)
    Lit(v) => v.type_of()
    Apply(op, parts) =>
      match (op, parts) {
        (Add | Sub, [a, b]) => if of(a) is Some(t) { Some(t) } else { of(b) }
        (Times | Over(_), [a, ..]) => of(a)
        (Later | MomentOf, _) => Some(Time)
        (Since, _) => Some(Span)
        (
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
          | UnlessErased(_),
          _,
        ) => Some(Bool)
        (There, [a]) => of(a).map(t => if t is Opt(t) { t } else { t })
        (Opened, [a]) =>
          of(a).map(t => if t is Personal(t, ..) { t } else { t })
        (OrElse, [a, b]) =>
          match of(a) {
            Some(Opt(t)) => Some(t)
            Some(t) => Some(t)
            None => of(b)
          }
        (Inside, [a, b]) =>
          of(b).map(t => {
            Personal(t, on_record=of(a) is Some(Personal(_, on_record=true)))
          })
        (OrErased, [a, b]) =>
          match of(a) {
            Some(Personal(t, ..)) => Some(t)
            Some(t) => Some(t)
            None => of(b)
          }
        (OrKeep, [a, b]) =>
          match of(b) {
            Some(t) => Some(t)
            None => if of(a) is Some(Edit(t)) { Some(t) } else { None }
          }
        (OrHidden, [a, ..]) => of(a)
        (If, [_, a, b]) => if of(a) is Some(t) { Some(t) } else { of(b) }
        (Digest(_), [a]) =>
          if of(a) is Some(t) && t.nullable() {
            Some(Opt(Text(0, 200)))
          } else {
            Some(Text(0, 200))
          }
        (DateOf | DaysAfter, _) => Some(Date)
        (WeekdayOf, _) =>
          Some(
            OneOf([
              "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
              "sunday",
            ]),
          )
        (MinuteOfDay, _) => Some(Int)
        // Too few parts: the framework puts them together, so this is not met.
        (
          Add
          | Sub
          | Times
          | Over(_)
          | There
          | Opened
          | Inside
          | OrElse
          | OrErased
          | OrKeep
          | OrHidden
          | If
          | Digest(_),
          _,
        ) => None
      }
  }
}

///|
pub fn Lit::type_of(self : Lit) -> TypePlan? {
  match self {
    NoValue | Empty => None
    Text(s) => {
      let n = s.iter().count()
      Some(Text(n, n))
    }
    Int(_) => Some(Int)
    Bool(_) => Some(Bool)
    Span(_) => Some(Span)
    Decimal(units, scale) => {
      let digits = units.to_string().trim_start(chars="-").length()
      Some(Decimal(if digits > scale { digits } else { scale }, scale))
    }
    Choice(text) => Some(OneOf([text]))
    Forever => Some(Time)
    Of(ty, _) => Some(ty)
  }
}
