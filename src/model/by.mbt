///|
/// Who is calling, this time. An application cannot make one: it gets it from the `Door`.
pub struct By[U] {
  priv plan : @plan.ByPlan
  /// The door it came through; nobody comes through none.
  priv door : Ref[Unit]?
}

///|
/// Lets callers in. `App::open` hands out the only one, for the code that signs people in and takes
/// messages from other systems.
pub struct Door {
  /// Two doors are told apart by being two objects.
  priv same : Ref[Unit]
}

///|
/// Only a package of the framework can ask.
pub fn Door::new(_cap : @kernel.Cap) -> Door {
  { same: Ref(()), }
}

///|
/// A claim with its value.
pub struct Claimed {
  priv claim : (String, @plan.TypePlan, @plan.Value)
}

///|
pub fn[T] Claim::claimed(self : Claim[T], value : T) -> Claimed raise BadValue {
  { claim: (self.name, self.ty.plan, (self.ty.enc)(value)), }
}

///|
/// After his credentials were checked. `until` is when they run out. What he may do is not taken
/// from them: it is read from the database each time.
pub fn[U] Door::signed_in(
  self : Door,
  who : Who[U],
  id : Id[U],
  until~ : Time,
  claims~ : Array[Claimed] = [],
) -> By[U] {
  // A kind that acts through a row has somebody below, and he did not sign in here.
  let hung = who.plan.kind is Account && who.plan.layer is None
  {
    plan: {
      kind: who.plan.kind,
      name: who.plan.name,
      id: id.raw,
      claims: claims.map(c => c.claim),
      layers: [standing(who.plan, id.raw, hung)],
      until: Some(until.ms),
    },
    door: Some(self.same),
  }
}

///|
/// Nobody signed in, and yet he brings something: a link that was shared.
pub fn Door::visitor(
  self : Door,
  until~ : Time,
  claims~ : Array[Claimed],
) -> By[Anyone] {
  {
    plan: {
      ..not_signed_in.plan,
      claims: claims.map(c => c.claim),
      until: Some(until.ms),
    },
    door: Some(self.same),
  }
}

///|
/// After the signature of the other system was checked.
pub fn Door::outside(self : Door, who : Who[Outside]) -> By[Outside] {
  {
    plan: {
      ..not_signed_in.plan,
      kind: Outside,
      name: who.plan.name,
      id: who.plan.name,
    },
    door: Some(self.same),
  }
}

///|
/// A task of the application itself. The name goes into the record.
pub fn Door::system(self : Door, task : String) -> By[System] {
  {
    plan: { ..not_signed_in.plan, kind: System, name: "system", id: task, },
    door: Some(self.same),
  }
}

///|
pub let not_signed_in : By[Anyone] = {
  plan: {
    kind: Anyone,
    name: "anyone",
    id: "",
    claims: [],
    layers: [],
    until: None,
  },
  door: None,
}

///|
/// The same caller where anyone may call. Only the type changes: the record still says who he is.
pub fn[U] By::widen(self : By[U]) -> By[Anyone] {
  { plan: self.plan, door: self.door, }
}

///|
/// The same caller through a row of his. Whether it is his is asked of the database when he uses it.
pub fn[U, M] By::acting(self : By[U], who : Who[M], id : Id[M]) -> By[M] {
  let hung = self.plan.kind is Account && who.plan.layer is Some(_)
  {
    plan: {
      ..self.plan,
      kind: Account,
      name: who.plan.name,
      id: id.raw,
      layers: [..self.plan.layers, standing(who.plan, id.raw, hung)],
    },
    door: self.door,
  }
}

///|
/// Who it is, with the types taken off. Only a package of the framework can ask.
pub fn[U] By::plan(self : By[U], _cap : @kernel.Cap) -> @plan.ByPlan {
  self.plan
}

///|
/// Whether it came through this door, or is nobody. One of another application did not.
pub fn[U] By::came_through(
  self : By[U],
  door : Door,
  _cap : @kernel.Cap,
) -> Bool {
  match self.door {
    None => true
    Some(d) => physical_equal(d, door.same)
  }
}

///|
fn standing(
  who : @plan.WhoPlan,
  id : String,
  hung : Bool,
) -> @plan.StandingPlan {
  {
    hung,
    name: who.name,
    of: who.of.map_or("", e => e.name),
    id,
    through: who.layer.map(l => (l.through.column, l.as_.name)),
    gone: match who.live {
      [first, ..] => first.or_refuse
      [] => { code: "sign_in_required", status: 401, }
    },
  }
}
