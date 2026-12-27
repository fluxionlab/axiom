///|
/// Whose the row is that an item of the payload `I` names. One has to be chosen: a caller can write
/// any id. `R` is the entity of the row, `U` that of the caller, and `K` says whether it can be told
/// later which way he is tied to it.
///
/// A row that is not there and one that will not do have the same answer, `not_found`.
pub struct Whose[I, R, U, K] {
  priv by : @plan.PickPlan
  priv also : Array[@plan.AlsoPlan]
  priv on_its_own : String?
  priv kept : K?
}

///|
/// Anybody's: whichever id is given will do.
pub fn[I, R, U] anyones() -> Whose[I, R, U, Told] {
  { by: Anyones, also: [], on_its_own: None, kept: None, }
}

///|
/// His own: the condition has to tie the row to him. It is written as that of a policy is, so one
/// function serves both.
pub fn[I, R, U] mine(
  way : (Line[R, Reader], Me[Reader, U]) -> Expr[R, Reader, Bool],
) -> Whose[I, R, U, Told] {
  {
    by: His([("mine", way({ unit: (), }, { unit: (), }).ast)]),
    also: [],
    on_its_own: None,
    kept: None,
  }
}

///|
/// His own in one of several ways, the first that ties him to the row being the one that is told.
pub fn[I, R, U, P : Choice] mine_by(
  ways : Array[(P, (Line[R, Reader], Me[Reader, U]) -> Expr[R, Reader, Bool])],
) -> Whose[I, R, U, Way[P]] {
  {
    by: His(
      ways.map(w => (w.0.text(), (w.1)({ unit: (), }, { unit: (), }).ast)),
    ),
    also: [],
    on_its_own: None,
    kept: Some({ options: ways.map(w => w.0), }),
  }
}

///|
/// Whoever holds the code: the column of the row is the same as this item of the payload. He need not
/// be signed in.
pub fn[I, R, U, T, K : Own, L : InPayload] by_code(
  column : Field[R, T, K],
  code : Field[I, T, L],
) -> Whose[I, R, U, Told] {
  {
    by: Code(column.path(), code.name, code.ty.plan),
    also: [],
    on_its_own: None,
    kept: None,
  }
}

///|
/// Not one of his own, as where somebody approves what others ask for. `way` says which are his.
pub fn[I, R, U, K] Whose::never_mine(
  self : Whose[I, R, U, K],
  way : (Line[R, Reader], Me[Reader, U]) -> Expr[R, Reader, Bool],
) -> Whose[I, R, U, K] {
  { ..self, also: [..self.also, Never(way({ unit: (), }, { unit: (), }).ast)], }
}

///|
/// It fits the row another item of the payload names: the voucher is of this shop. `how` may be
/// called more than once.
pub fn[I, R, U, K, S, L : InPayload] Whose::fits(
  self : Whose[I, R, U, K],
  other : Field[I, Id[S], L],
  how : (Line[R, Reader], Other[R, Reader, S]) -> Expr[R, Reader, Bool],
) -> Whose[I, R, U, K] {
  let to = other.ty.plan.points_to().unwrap_or("")
  let there = beside(to, None, row => {
    Apply(And, [
      Apply(Equal, [IdOf(row), Arg(other.name, other.ty.plan)]),
      how({ unit: (), }, { row, }).ast,
    ])
  })
  { ..self, also: [..self.also, Fits(other.name, there)], }
}

///|
/// It has nothing to do with the other rows the payload names, and why. Where nobody with a row of
/// his own asks, two rows that could belong together have to say either this or how they `fits`.
///
/// It is looked at when the application is opened, and told in the listing. What is asked of the rows when somebody
/// calls is the same with it and without.
pub fn[I, R, U, K] Whose::on_its_own(
  self : Whose[I, R, U, K],
  why~ : String = "",
) -> Whose[I, R, U, K] {
  { ..self, on_its_own: Some(why), }
}

///|
fn[I, R, U, K] Whose::plan(
  self : Whose[I, R, U, K],
  to : Name[R],
) -> @plan.WhosePlan {
  { to: to.raw, by: self.by, also: self.also, on_its_own: self.on_its_own, }
}
