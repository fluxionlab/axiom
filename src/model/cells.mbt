///|
/// What came along with something that was declared: the entities its author had in hand, each of which
/// has to be the one a module holds, and what is wrong already.
priv struct Bag {
  used : Array[@plan.EntityPlan]
  unfit : Array[(@plan.MistakeKind, String)]
  /// Whose pen wrote here.
  signed : Array[(String, Mark)]
  /// The turns pens have given.
  turns : Array[@plan.TurnPlan]
  /// The columns of which it is said that they are written over whatever they have become.
  overs : Array[@plan.OverPlan]
}

///|
fn Bag::empty() -> Bag {
  { used: [], unfit: [], signed: [], turns: [], overs: [], }
}

///|
fn Bag::all(bags : Array[Bag]) -> Bag {
  {
    used: bags.map(b => b.used).flatten(),
    unfit: bags.map(b => b.unfit).flatten(),
    signed: bags.map(b => b.signed).flatten(),
    turns: bags.map(b => b.turns).flatten(),
    overs: bags.map(b => b.overs).flatten(),
  }
}

///|
/// What one column of a new row, or of a payload, is given.
pub struct Cell[H, V, E] {
  priv plan : @plan.CellPlan
  /// The value itself where it was given and not computed; or what the column takes, when it does not
  /// take this one.
  priv value : Result[@plan.Value, String]?
}

///|
/// This value.
pub fn[H, V, E, T, K : AtBirth] Field::to(
  self : Field[E, T, K],
  value : T,
) -> Cell[H, V, E] {
  let value = self.ty.told(value)
  let ast : @plan.Ast = match value {
    Ok(v) => Lit(written(self.ty.plan, v))
    Err(_) => Lit(NoValue)
  }
  { plan: { column: self.name, value: ast, even_if: [], }, value: Some(value), }
}

///|
/// What one column of a new version of a row becomes. It is not a `Cell`, so that a row to be made cannot
/// be given a column its birth fills in.
pub struct Rewritten[E] {
  priv cell : Cell[Plain, Plain, E]
}

///|
/// In a new version: this value.
pub fn[E, T, K : Settable] Field::becomes(
  self : Field[E, T, K],
  value : T,
) -> Rewritten[E] {
  let value = self.ty.told(value)
  {
    cell: {
      plan: { column: self.name, value: Lit(NoValue), even_if: [], },
      value: Some(value),
    },
  }
}

///|
/// In a rule: what this comes to, from the host, from what caused it, or from the host after the
/// change.
pub fn[H, V, E, T, K : AtBirth] Field::from(
  self : Field[E, T, K],
  value : Expr[H, V, T],
) -> Cell[H, V, E] {
  { plan: { column: self.name, value: value.ast, even_if: [], }, value: None, }
}

///|
/// The state it is born in.
pub fn[H, V, E, S : State] Field::born(
  self : Field[E, S, Staged],
  state : S,
) -> Cell[H, V, E] {
  let text = Choice::text(state)
  {
    plan: { column: self.name, value: Lit(Choice(text)), even_if: [], },
    value: Some(Ok(Text(text))),
  }
}

///|
/// One column of a key a row is looked for by.
pub struct Match[H, V, E] {
  priv plan : @plan.CellPlan
  priv value : Result[@plan.Value, String]?
}

///|
/// In a rule.
pub fn[H, V, E, T, K : Stored] Field::matches(
  self : Field[E, T, K],
  value : Expr[H, V, T],
) -> Match[H, V, E] {
  { plan: { column: self.name, value: value.ast, even_if: [], }, value: None, }
}

///|
/// In a decision.
pub fn[E, T, K : Stored] Field::equal_to(
  self : Field[E, T, K],
  value : T,
) -> Match[Plain, Plain, E] {
  let value = self.ty.told(value)
  let ast : @plan.Ast = match value {
    Ok(v) => Lit(written(self.ty.plan, v))
    Err(_) => Lit(NoValue)
  }
  { plan: { column: self.name, value: ast, even_if: [], }, value: Some(value), }
}

///|
/// The value as it is stored, or what the type takes.
fn[T] Type::told(self : Type[T], value : T) -> Result[@plan.Value, String] {
  Ok((self.enc)(value)) catch {
    BadValue(why) => Err(why)
  }
}

///|
/// A value as it stands in a plan. What is secret or personal keeps its type, so that the listing can
/// tell that it must not repeat it.
fn written(ty : @plan.TypePlan, v : @plan.Value) -> @plan.Lit {
  match (ty, v) {
    (Secret(_) | Personal(_, _), _) => Of(ty, v)
    (_, Null) => NoValue
    (Opt(t) | NotPersonal(t, _), v) => written(t, v)
    (Text(_, _), Text(s)) => Text(s)
    (OneOf(_), Text(s)) => Choice(s)
    (Int, Int(n)) => Int(n)
    (Bool, Bool(b)) => Bool(b)
    (Span, Int(ms)) => Span(ms)
    (Decimal(_, scale), Int(n)) => Decimal(n, scale)
    _ => Of(ty, v)
  }
}

///|
fn[H, V, E] plans_of(
  entity : String,
  cells : Array[Cell[H, V, E]],
) -> (Array[@plan.CellPlan], Bag) {
  (
    cells.map(c => c.plan),
    {
      ..Bag::empty(),
      unfit: cells.filter_map(c => {
        if c.value is Some(Err(wanted)) {
          Some(
            (
              ValueNotOfItsType,
              "\{entity}.\{c.plan.column} is given a value that is not \{wanted}",
            ),
          )
        } else {
          None
        }
      }),
    },
  )
}

///|
/// The values of cells that were given and not computed, as a decision hands them over. Each column is
/// given once.
fn[H, V, E] values_of(
  what : String,
  cells : Array[Cell[H, V, E]],
) -> @plan.Cells raise {
  let out : @plan.Cells = Map([])
  for c in cells {
    let column = c.plan.column
    guard !out.contains(column) else {
      raise @code.Misused("\{what}.\{column} is given twice")
    }
    match c.value {
      Some(Ok(v)) => out[column] = v
      Some(Err(wanted)) =>
        raise @code.Misused(
          "\{what}.\{column} is given a value that is not \{wanted}",
        )
      None =>
        raise @code.Misused(
          "\{what}.\{column} is given an expression: outside of rules use .to(..)",
        )
    }
  }
  out
}
