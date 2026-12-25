///|
/// The id of a row of `E`. Ids of different entities are of different types.
pub struct Id[E] {
  priv raw : String
}

///|
pub impl[E] Eq for Id[E] with fn equal(a, b) {
  a.raw == b.raw
}

///|
/// The id of a row of `R`, kept in a column that can change. It is a value only: it cannot be walked
/// with `then`, and it does not say whose the row is.
pub struct Points[R] {
  priv raw : String
}

///|
/// The type of the values of a column.
pub struct Type[T] {
  priv name : String
  priv nullable : Bool
  priv points : String?
  priv enc : (T) -> @plan.Value
  priv dec : (@plan.Value) -> T raise
}

///|
pub suberror BadValue {
  BadValue(String)
}

///|
pub let text : Type[String] = {
  name: "text",
  nullable: false,
  points: None,
  enc: s => Text(s),
  dec: v => if v is Text(s) { s } else { raise BadValue("text") },
}

///|
pub let bool : Type[Bool] = {
  name: "bool",
  nullable: false,
  points: None,
  enc: b => Bool(b),
  dec: v => if v is Bool(b) { b } else { raise BadValue("bool") },
}

///|
pub fn[T] opt(t : Type[T]) -> Type[T?] {
  {
    name: t.name,
    nullable: true,
    points: t.points,
    enc: v => if v is Some(x) { (t.enc)(x) } else { Null },
    dec: v => if v is Null { None } else { Some((t.dec)(v)) },
  }
}

///|
fn[R] id_type(to : String) -> Type[Id[R]] {
  {
    name: "id",
    nullable: false,
    points: Some(to),
    enc: id => Text(id.raw),
    dec: v => if v is Text(raw) { { raw, } } else { raise BadValue("id") },
  }
}

///|
pub fn[R] points_to(to : Name[R], why~ : String) -> Type[Points[R]] {
  ignore(why)
  {
    name: "points",
    nullable: false,
    points: Some(to.raw),
    enc: p => Text(p.raw),
    dec: v => if v is Text(raw) { { raw, } } else { raise BadValue("points") },
  }
}
