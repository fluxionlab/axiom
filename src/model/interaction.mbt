///|
/// Declares what an interaction takes and what its decision may do. It is had only while the
/// interaction is declared.
pub struct Asks[I] {
  priv appends : Array[@plan.EntityPlan]
}

///|
/// The decision may make rows of this entity.
pub struct Appends[I, E] {
  priv unit : Unit
}

///|
pub fn[I, E] Asks::appends(self : Asks[I], entity : Entity[E]) -> Appends[I, E] {
  self.appends.push(entity.plan)
  { unit: (), }
}

///|
/// Something a caller of one kind can ask to be done. So far it says who may ask and which rows it
/// makes.
pub struct Interaction[I, U] {
  name : String
  /// What `asks` declared.
  i : I
  priv plan : @plan.InteractionPlan
}

///|
pub fn[I, U] interaction(
  name : String,
  who~ : Who[U],
  asks : (Asks[I]) -> I,
) -> Interaction[I, U] {
  let a : Asks[I] = { appends: [], }
  let i = asks(a)
  // A copy: whoever kept the `Asks` cannot change what was declared.
  { name, i, plan: { name, who: who.plan, appends: a.appends.copy(), }, }
}

///|
pub fn[I, U] Interaction::part(self : Interaction[I, U]) -> Part {
  { plan: Interaction(self.plan), }
}
