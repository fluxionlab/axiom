///|
/// The type of a column or of an item of a payload, as the author wrote it: every word he wrapped
/// around another is one node.
#derive(Eq, Debug)
pub(all) enum TypePlan {
  /// The least and the most characters, counted as code points.
  Text(Int32, Int32)
  Int
  Bool
  Time
  Span
  /// The digits in all and those after the point.
  Decimal(Int32, Int32)
  Json
  Blob
  Vector(Int32)
  /// A day of the calendar, told as the days since the first of 1970.
  Date
  /// The name of a time zone.
  Zone
  OneOf(Array[String])
  /// The id of a row of this entity.
  Id(String)
  /// The id of a row of this entity, in a column that may change, and why it does.
  Points(String, String)
  List(TypePlan)
  Record(RecordPlan)
  Opt(TypePlan)
  Edit(TypePlan)
  Secret(TypePlan)
  /// Personal data; whether each look at it is put on record.
  Personal(TypePlan, on_record~ : Bool)
  /// Said not to be personal data, and why.
  NotPersonal(TypePlan, String)
}

///|
/// The type under the words that only mark it.
pub fn TypePlan::bare(self : TypePlan) -> TypePlan {
  match self {
    Opt(t) | Edit(t) | Secret(t) | Personal(t, ..) | NotPersonal(t, _) =>
      t.bare()
    t => t
  }
}

///|
/// The type in the lists around it, if any.
pub fn TypePlan::innermost(self : TypePlan) -> TypePlan {
  match self.bare() {
    List(t) => t.innermost()
    t => t
  }
}

///|
/// The record it is, or a list of.
fn TypePlan::record(self : TypePlan) -> RecordPlan? {
  match self.innermost() {
    Record(r) => Some(r)
    _ => None
  }
}

///|
/// One of the words around the bare type.
fn TypePlan::around(self : TypePlan, is_it : (TypePlan) -> Bool) -> Bool {
  if is_it(self) {
    return true
  }
  match self {
    Opt(t) | Edit(t) | Secret(t) | Personal(t, ..) | NotPersonal(t, _) =>
      t.around(is_it)
    _ => false
  }
}

///|
pub fn TypePlan::nullable(self : TypePlan) -> Bool {
  self.around(t => t is Opt(_))
}

///|
pub fn TypePlan::personal(self : TypePlan) -> Bool {
  self.around(t => t is Personal(_, ..))
}

///|
pub fn TypePlan::on_record(self : TypePlan) -> Bool {
  self.around(t => t is Personal(_, on_record=true))
}

///|
/// The column or a part of it is secret, so all of it is handled as secret.
pub fn TypePlan::secret(self : TypePlan) -> Bool {
  self.around(t => t is Secret(_)) ||
  (match self.bare() {
    List(t) => t.secret()
    Record(r) => r.items.iter().any(i => i.ty.secret())
    _ => false
  })
}

///|
/// Which entity the id in it is of, when it is an id.
pub fn TypePlan::points_to(self : TypePlan) -> String? {
  match self.bare() {
    Id(to) | Points(to, _) => Some(to)
    _ => None
  }
}

///|
/// Optional twice: no value and no value of the inner one cannot be told apart.
pub fn TypePlan::optional_twice(self : TypePlan) -> Bool {
  match self {
    Opt(t) => t.nullable() || t.optional_twice()
    Edit(t) | Secret(t) | Personal(t, ..) | NotPersonal(t, _) | List(t) =>
      t.optional_twice()
    Record(r) => r.items.iter().any(i => i.ty.optional_twice())
    _ => false
  }
}

///|
/// Personal data that may be absent, as a computed column has it of another row: where there is no row
/// there is nothing to erase, and where there was one, that it is erased can be told apart.
pub fn TypePlan::personal_apart(self : TypePlan) -> Bool {
  self is Opt(Personal(t, ..)) && !t.personal() && !t.personal_inside()
}

///|
/// Of a value that may be absent altogether: no value there and no value here count as one, and what is
/// personal in it is what there is.
pub fn TypePlan::apart(self : TypePlan) -> TypePlan {
  match self {
    Personal(Opt(inner), on_record~) => Opt(Personal(inner, on_record~))
    other => Opt(other)
  }
}

///|
/// Something secret that may be empty under the word `secret`: a rule could not empty it.
pub fn TypePlan::secret_of_none(self : TypePlan) -> Bool {
  match self {
    Secret(t) => t.nullable() || t.secret_of_none()
    Opt(t) | Edit(t) | Personal(t, ..) | NotPersonal(t, _) | List(t) =>
      t.secret_of_none()
    Record(r) => r.items.iter().any(i => i.ty.secret_of_none())
    _ => false
  }
}

///|
/// Free text of which it is not said whether it is personal data.
pub fn TypePlan::unsaid(self : TypePlan) -> Bool {
  match self {
    Text(_, _) | Json | Blob => true
    Personal(_, ..) | NotPersonal(_, _) => false
    Opt(t) | Edit(t) | Secret(t) | List(t) => t.unsaid()
    Record(r) => r.items.iter().any(i => i.ty.unsaid())
    _ => false
  }
}

///|
/// Said to be personal data and said not to be, of the same value or of what is in a list of it. An
/// item of a record says it for itself: the record may stand where it is personal and where it is not.
pub fn TypePlan::said_both(self : TypePlan) -> Bool {
  match self {
    Personal(t, ..) => t.denies() || t.said_both()
    NotPersonal(t, _) => t.personal() || t.said_both()
    Opt(t) | Edit(t) | Secret(t) | List(t) => t.said_both()
    Record(r) => r.items.iter().any(i => i.ty.said_both())
    _ => false
  }
}

///|
/// It is said not to be personal, all of it or what is in a list of it.
fn TypePlan::denies(self : TypePlan) -> Bool {
  match self {
    NotPersonal(_, _) => true
    Opt(t) | Edit(t) | Secret(t) | Personal(t, ..) | List(t) => t.denies()
    _ => false
  }
}

///|
/// Personal data under another word that has to be inside: an optional one, a secret one, a list of
/// them. Erased, such a value could not be read back.
pub fn TypePlan::personal_inside(self : TypePlan) -> Bool {
  match self {
    Opt(t) | Secret(t) | List(t) | Personal(t, ..) =>
      t.personal() || t.personal_inside()
    Edit(t) | NotPersonal(t, _) => t.personal_inside()
    Record(r) => r.items.iter().any(i => i.ty.personal_inside())
    _ => false
  }
}

///|
/// A record with personal data in it, while the whole is not marked.
pub fn TypePlan::holds_personal(self : TypePlan) -> Bool {
  if self.personal() {
    return false
  }
  match self.bare() {
    List(t) => t.holds_personal()
    Record(r) =>
      r.items.iter().any(i => i.ty.personal() || i.ty.holds_personal())
    _ => false
  }
}

///|
/// Some of it is personal data, wherever the word stands: marked as a whole, inside another one, or an
/// item of a record in it. The others ask for one of these ways, this one for whether there is any.
pub fn TypePlan::any_personal(self : TypePlan) -> Bool {
  self.personal() || self.personal_inside() || self.holds_personal()
}

///|
/// The reasons an author gave inside it, each with the word it was given to.
pub fn TypePlan::reasons(self : TypePlan) -> Array[(String, String)] {
  match self {
    NotPersonal(t, why) => [("not_personal", why), ..t.reasons()]
    Points(_, why) => [("points_to", why)]
    Opt(t) | Edit(t) | Secret(t) | Personal(t, ..) | List(t) => t.reasons()
    Record(r) => r.items.map(i => i.ty.reasons()).flatten()
    _ => []
  }
}

///|
/// Every entity an id in it is of.
pub fn TypePlan::targets(self : TypePlan) -> Array[String] {
  match self.bare() {
    Id(to) | Points(to, _) => [to]
    List(t) => t.targets()
    Record(r) => r.items.map(i => i.ty.targets()).flatten()
    _ => []
  }
}

///|
/// Visits it and every type in it.
pub fn TypePlan::walk(self : TypePlan, visit : (TypePlan) -> Unit) -> Unit {
  visit(self)
  match self {
    List(t)
    | Opt(t)
    | Edit(t)
    | Secret(t)
    | Personal(t, ..)
    | NotPersonal(t, _) => t.walk(visit)
    Record(r) => r.items.each(i => i.ty.walk(visit))
    _ => ()
  }
}

///|
/// Whether there is anything personal or secret in a value of this type, however deep.
pub fn TypePlan::hides(self : TypePlan) -> Bool {
  match self {
    Secret(_) | Personal(_, ..) => true
    NotPersonal(t, _) | Opt(t) | Edit(t) | List(t) => t.hides()
    Record(r) => r.items.iter().any(i => i.ty.hides())
    _ => false
  }
}
