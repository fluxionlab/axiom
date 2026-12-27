///|
/// An answer that nothing was done, by its code. What another protocol makes of the code is up to the application.
pub struct Refusal {
  priv plan : @plan.RefusalPlan
}

///|
pub fn refusal(code : String) -> Refusal {
  { plan: { code, }, }
}

///|
/// A kind of caller. `U` is the entity he has a row of.
pub struct Who[U] {
  priv plan : @plan.WhoPlan
}

///|
/// Whoever it is, signed in or not.
#warnings("-unused_field")
pub struct Anyone {
  priv unit : Unit
}

///|
/// The application itself.
#warnings("-unused_field")
pub struct System {
  priv unit : Unit
}

///|
/// Another system: a bank, a device. It reports what has happened there.
#warnings("-unused_field")
pub struct Outside {
  priv unit : Unit
}

///|
/// Something only the credentials say: that a second factor was shown, when they were issued. What
/// the database holds is asked there. Credentials may not have it, so it is always asked as optional.
pub struct Claim[T] {
  priv name : String
  priv ty : Type[T]
}

///|
pub fn[T] claim(name : String, ty : Type[T]) -> Claim[T] {
  { name, ty, }
}

///|
/// A kind of caller with a row of his own in `of`; one entity is at most one kind.
///
/// `live` says when he still counts. It is asked at every dispatch and every read, of his row as it
/// is then; the first condition that does not hold gives the answer. Where his row has a column that
/// changes it has to be written, or `never_stops` with the reason why he always counts.
pub fn[U] callers(
  name : String,
  of~ : Entity[U],
  live~ : (Me[Plain, U]) -> Array[(Expr[Plain, Plain, Bool], Refusal)] = _ => [],
  never_stops? : String,
) -> Who[U] {
  {
    plan: {
      ..somebody(Account, name),
      of: Some(of.plan),
      live: live({ unit: (), }).map(t => term(t.0, t.1)),
      never_stops,
    },
  }
}

///|
/// Somebody acting through a row that is his, as a member of a team does. `through` is the column of
/// that row that points at him. Every layer below is asked too: who no longer counts himself does not
/// count as anything else.
pub fn[M, U, K : Behind] acting(
  name : String,
  of~ : Entity[M],
  through~ : Field[M, Id[U], K],
  as_~ : Who[U],
  live~ : (Me[Plain, M]) -> Array[(Expr[Plain, Plain, Bool], Refusal)],
) -> Who[M] {
  {
    plan: {
      ..callers(name, of~, live~).plan,
      layer: Some({ through: through.path(), as_: as_.plan, }),
    },
  }
}

///|
/// A smaller group within a kind of caller, under a name of its own. It can only be stricter.
pub fn[U] Who::only(
  self : Who[U],
  name : String,
  cond : (Me[Plain, U]) -> Expr[Plain, Plain, Bool],
  or_refuse~ : Refusal,
) -> Who[U] {
  let term = term(cond({ unit: (), }), or_refuse)
  { plan: { ..self.plan, only: [..self.plan.only, { name, term, }], }, }
}

///|
/// Here one who no longer counts is let through for these codes of `live`, as when he appeals or
/// leaves. The other codes still refuse him, and so do the layers below.
pub fn[U] Who::even_if_not_live(
  self : Who[U],
  codes : Array[Refusal],
  why~ : String = "",
) -> Who[U] {
  let codes = codes.map(c => c.plan.code)
  { plan: { ..self.plan, waiver: Some({ codes, why, }), }, }
}

///|
/// Whether the one this id points at still counts: the same as is asked of him when he calls, `only`
/// included, and what a layer below is declared to let through left out. An `even_if_not_live` of this very
/// `Who` is for where he comes himself: here it is refused when the application is opened. In a query it
/// tells something of him, so every column that goes by has to be shown.
pub fn[H, V, U] Who::is_live(
  self : Who[U],
  id : Expr[H, V, Id[U]],
) -> Expr[H, V, Bool] {
  { ast: IsLive(self.plan, id.ast), }
}

///|
pub let anyone : Who[Anyone] = { plan: somebody(Anyone, "anyone"), }

///|
pub let system : Who[System] = { plan: somebody(System, "system"), }

///|
/// Another system. Each has a name of its own, and none can pass for another.
pub fn outside(name : String) -> Who[Outside] {
  { plan: somebody(Outside, name), }
}

///|
fn somebody(kind : @plan.WhoKind, name : String) -> @plan.WhoPlan {
  {
    kind,
    name,
    of: None,
    live: [],
    never_stops: None,
    layer: None,
    only: [],
    waiver: None,
  }
}

///|
fn term(cond : Expr[Plain, Plain, Bool], or_refuse : Refusal) -> @plan.TermPlan {
  { cond: cond.ast, or_refuse: or_refuse.plan, }
}
