///|
/// The entities whose rows go along when one of this entity is removed, that one apart.
pub fn Program::goes_along(self : Program, entity : String) -> Array[String] {
  let all = [entity]
  for i = 0; i < all.length(); i = i + 1 {
    for one in self.pointing_at(all[i]) {
      if one.too && !all.contains(one.entity) {
        all.push(one.entity)
      }
    }
  }
  all[1:].to_owned()
}

///|
/// A column that points at rows of some entity. Those of an entity nobody writes are left out: what they point at is
/// pointed at by the rows they are made of as well, and with these they go.
#derive(Eq, Debug)
pub(all) struct Pointing {
  entity : String
  column : String
  /// Its row goes along when the one it points at is removed.
  too : Bool
}

///|
pub fn Program::pointing_at(self : Program, entity : String) -> Array[Pointing] {
  let out = []
  for e in self.entities {
    guard e.projects is None else { continue }
    for c in e.columns {
      if c.ty.points_to() == Some(entity) {
        let too = self.limits_of(e.name) is Some(limits) &&
          limits.on_remove.get(c.name) is Some(RemoveToo)
        out.push({ entity: e.name, column: c.name, too, })
      }
    }
  }
  out
}
