///|
/// Declares what an interaction takes and what its decision may do, or the items of a record. It is
/// had only while that is declared. `U` is the entity of the caller.
pub struct Asks[I, U] {
  priv of : String
  priv takes : Array[@plan.ItemPlan]
  priv appends : Array[String]
  /// The entities it was declared with.
  priv used : Array[(String, @plan.EntityPlan)]
}

///|
fn[I, U] Asks::new(of : String) -> Asks[I, U] {
  { of, takes: [], appends: [], used: [], }
}

///|
fn[I, U, T, K] Asks::add(
  self : Asks[I, U],
  name : String,
  ty : Type[T],
  whose? : @plan.WhosePlan,
  repeats~ : Bool = false,
  missing? : @plan.RefusalPlan,
  kept? : K,
) -> Field[I, T, K] {
  self.takes.push({
    name,
    ty: ty.plan,
    whose,
    repeats,
    missing,
    seen: false,
    only_noted: false,
    owners: [],
  })
  { of: self.of, hops: [], name, ty, kept, once: false, }
}

///|
/// A value the caller gives. One that names a row is an `arg_id`.
pub fn[I, U, T] Asks::arg(
  self : Asks[I, U],
  name : String,
  ty : Type[T],
) -> Field[I, T, Told] {
  self.add(name, ty)
}

///|
/// Names a row of another entity, and says whose it has to be.
pub fn[I, U, R, K] Asks::arg_id(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
) -> Field[I, Id[R], K] {
  self.add(name, id_type(to.raw), whose=whose.plan(to), kept?=whose.kept)
}

///|
/// The same where he may leave it out.
pub fn[I, U, R, K] Asks::arg_id_opt(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
) -> Field[I, Id[R]?, K] {
  self.add(name, opt(id_type(to.raw)), whose=whose.plan(to), kept?=whose.kept)
}

///|
/// Names several rows. Each has to do, or nothing is done. The same one given twice is refused,
/// unless `may_repeat` says that it may be.
pub fn[I, U, R, K] Asks::arg_ids(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
  may_repeat~ : Bool = false,
) -> Field[I, Array[Id[R]], K] {
  self.add(
    name,
    list(id_type(to.raw)),
    whose=whose.plan(to),
    repeats=may_repeat,
    kept?=whose.kept,
  )
}

///|
/// Names anybody's row, with the answer where there is none. From it one can walk on: what it refers
/// to is there too. Where it has to be somebody's, the answer is `not_found` and there is no other:
/// that is `arg_id`.
pub fn[I, U, R] Asks::arg_row(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  missing~ : Refusal,
  on_its_own? : String,
) -> Field[I, Id[R], Found] {
  self.add(
    name,
    id_type(to.raw),
    whose={ to: to.raw, by: Anyones, also: [], on_its_own, },
    missing=missing.plan,
  )
}

///|
/// The decision may make rows of this entity.
pub struct Appends[I, E] {
  priv unit : Unit
}

///|
pub fn[I, U, E] Asks::appends(
  self : Asks[I, U],
  entity : Entity[E],
) -> Appends[I, E] {
  self.appends.push(entity.plan.name)
  self.used.push((self.of, entity.plan))
  { unit: (), }
}

///|
/// Several values told as one: a line of an order. `f` holds its items and `ty` is its type.
pub struct Record[L] {
  f : L
  ty : Type[Args[L]]
}

///|
/// The values of a record.
pub struct Args[L] {
  priv values : Map[String, @plan.Value]
}

///|
/// `who` may give it: whose the rows are that it names is asked of him. Where no item asks that, say
/// `anyone`, and it can be used everywhere.
pub fn[L, U] record(who : Who[U], items : (Asks[L, U]) -> L) -> Record[L] {
  let a : Asks[L, U] = Asks::new("record")
  let f = items(a)
  {
    f,
    ty: {
      plan: Record({ who: who.plan, items: a.takes.copy(), checks: [], }),
      enc: args => One(args.values),
      dec: v => {
        if v is One(values) {
          { values, }
        } else {
          raise BadValue("a record")
        }
      },
    },
  }
}

///|
/// Something a caller of one kind can ask to be done. So far it says who may ask, what he gives and
/// which rows it makes.
pub struct Interaction[I, U] {
  name : String
  /// What `asks` declared.
  i : I
  priv plan : @plan.AskPlan
  priv used : Array[(String, @plan.EntityPlan)]
}

///|
pub fn[I, U] interaction(
  name : String,
  who~ : Who[U],
  asks : (Asks[I, U]) -> I,
) -> Interaction[I, U] {
  let a : Asks[I, U] = Asks::new(name)
  let i = asks(a)
  // Copies: whoever kept the `Asks` cannot change what was declared.
  {
    name,
    i,
    plan: {
      name,
      who: who.plan,
      items: a.takes.copy(),
      checks: [],
      needs: [],
      once: None,
      outcome: Done(ignoring=[]),
      appends: a.appends.copy(),
      reads: [],
      rewrites: [],
      refuses: [],
      digests: [],
      steps: [],
      decides: false,
    },
    used: a.used.copy(),
  }
}

///|
pub fn[I, U] Interaction::part(self : Interaction[I, U]) -> Part {
  { plan: Interaction(self.plan), used: self.used, }
}
