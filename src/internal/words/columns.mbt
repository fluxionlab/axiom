///|
/// Whose the column is and who else may see it. The last characters of a column are his whose the
/// column is, and whoever may see the column may see them.
pub fn owners_of(
  c : @plan.ColumnPlan,
  e : @plan.EntityPlan,
) -> Array[@plan.OwnerPlan] {
  if c.how is Tail(of, _) && e.column(of) is Some(source) {
    [..source.owners, ..c.owners]
  } else {
    c.owners
  }
}

///|
/// A column with its type, its marks and whose it is.
pub fn Teller::column(
  self : Teller,
  c : @plan.ColumnPlan,
  of : @plan.EntityPlan,
) -> String {
  let owners = owners_of(c, of)
  let out = StringBuilder()
  out.write_string(c.name)
  out.write_string(" ")
  if c.how is State(s) {
    out.write_string("state \{s.all.map(told).join("|")}")
  } else {
    out.write_string(self.value(c.ty))
  }
  out.write_string(self.marks(c.ty))
  if c.how is State({ erases: [_, ..] as erases, .. }) {
    out.write_string(" erases on \{erases.map(told).join("|")}")
  }
  out.write_string(arrow(c.ty))
  let whys = []
  for reason in c.ty.reasons() {
    guard reason.0 == "points_to" else { continue }
    let why = because(reason.1)
    if !whys.contains(why) {
      whys.push(why)
    }
  }
  if whys is [_, ..] {
    let changes = c.how is (Mutable | Kept(_) | Derived)
    out.write_string(if changes { ", MUTABLE " } else { ", " })
    out.write_string(whys.join(" and "))
  }
  match c.how {
    Caller(_) => out.write_string(", stamped: who is calling")
    Tail(of, keep) => out.write_string(" = last \{keep} of \{of}")
    _ => ()
  }
  for shared in [false, true] {
    let them = owners
      .filter(o => o.shared == shared)
      .map(o => "\{o.to}(\{o.path.text()})")
    if them is [_, ..] {
      if shared {
        self.note(Shared)
        if c.ty.secret() {
          self.note(SecretShared)
        }
      }
      out.write_string(if shared { " shared with " } else { " of " })
      out.write_string(them.join(" and "))
    }
  }
  out.to_string()
}

///|
/// An entity with all its columns.
pub fn Teller::entity(self : Teller, e : @plan.EntityPlan) -> String {
  "\{e.name}(\{e.columns.map(c => self.column(c, e)).join("; ")})"
}

///|
/// The type of a claim with its marks.
pub fn Teller::typed(self : Teller, ty : @plan.TypePlan) -> String {
  "\{self.value(ty)}\{self.marks(ty)}"
}

///|
/// Which entity an id points at a row of.
fn arrow(ty : @plan.TypePlan) -> String {
  ty.points_to().map_or("", to => " -> \{to}")
}

///|
/// The type as it is stored; `?` says that it may be absent.
fn Teller::value(self : Teller, ty : @plan.TypePlan) -> String {
  let absent = if ty.nullable() { "?" } else { "" }
  let secret = if ty.secret() {
    self.note(Secret)
    "secret "
  } else {
    ""
  }
  "\{secret}\{self.bare(ty)}\{absent}"
}

///|
fn Teller::bare(self : Teller, ty : @plan.TypePlan) -> String {
  match ty.bare() {
    Text(least, most) => "text(\{least}..\{most})"
    Int => "int"
    Bool => "bool"
    Time => "time"
    Span => "span"
    Decimal(precision, scale) => "decimal(\{precision}, \{scale})"
    Json => "json"
    Blob => "blob"
    Vector(n) => "vector(\{n})"
    Date => "date"
    Zone => "time zone"
    OneOf(all) => "one of \{all.map(told).join("|")}"
    Id(_) => "id"
    Points(_, _) => "points"
    List(t) => {
      let absent = if t.nullable() { "?" } else { "" }
      "list of \{self.bare(t)}\{absent}\{arrow(t)}"
    }
    Record(r) => {
      let cells = r.items.map(i => {
        "\{i.name} \{self.value(i.ty)}\{self.marks(i.ty)}\{arrow(i.ty)}"
      })
      "record(\{cells.join(", ")})"
    }
    Opt(_) | Edit(_) | Secret(_) | Personal(_, _) | NotPersonal(_, _) =>
      abort("a type without the words around it")
  }
}

///|
fn Teller::marks(self : Teller, ty : @plan.TypePlan) -> String {
  if ty.personal() {
    self.note(Personal)
    if ty.on_record() {
      self.note(OnRecord)
      " personal, on_record"
    } else {
      " personal"
    }
  } else {
    let why = ty
      .reasons()
      .filter(r => r.0 == "not_personal")
      .map(r => @plan.reason(r.1).map_or(no_reason, why => @text.quoted(why)))
    if why is [] {
      ""
    } else {
      self.note(NotPersonal)
      " not personal (\{why.join("; ")})"
    }
  }
}
