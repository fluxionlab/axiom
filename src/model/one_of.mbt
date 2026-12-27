///|
/// One of several references, of which exactly one is there: a note is about an order, or about a
/// visit. `or_none` where it may be none.
pub struct OneOf[E] {
  priv into : Columns[E]
  priv columns : Array[String]
}

///|
/// `points_to_one`: one of several references. It is given at birth together with the others, and never
/// changed.
#warnings("-unused_field")
pub struct Picked {
  priv unit : Unit
}

///|
pub impl Anchor for Picked

///|
pub impl Groups for Picked

///|
pub impl Own for Picked

///|
pub impl Stored for Picked

///|
pub impl InRule for Picked

///|
pub impl InEvent for Picked

///|
pub impl Readable for Picked

///|
/// A reference to a row of one entity or of another. Each kind is declared with `refers`.
pub fn[E] Columns::points_to_one(
  self : Columns[E],
  or_none~ : Bool = false,
) -> OneOf[E] {
  let columns = []
  self.one_of.push({ columns, may_be_none: or_none, })
  { into: self, columns, }
}

///|
/// One kind of row it may point at.
pub fn[E, R] OneOf::refers(
  self : OneOf[E],
  name : String,
  to : Name[R],
  on_remove~ : OnRemove = Refuse,
) -> Field[E, Id[R]?, Picked] {
  self.columns.push(name)
  self.into.gone(name, on_remove)
  self.into.add(name, opt(id_type(to.raw)), Link)
}

///|
fn[H, V, E, R] OneOf::cells(
  self : OneOf[E],
  which : Field[E, Id[R]?, Picked],
  picked : Cell[H, V, E],
) -> Array[Cell[H, V, E]] {
  let given = picked.value is Some(_)
  [
    picked,
    ..self.columns.filter(c => c != which.name).map(c => empty_cell(c, given~)),
  ]
}

///|
/// `given`: as a decision gives it, and not a rule.
fn[H, V, E] empty_cell(column : String, given~ : Bool) -> Cell[H, V, E] {
  {
    plan: { column, value: Lit(NoValue), left_out: [], over: None, },
    value: if given {
      Some(Ok(Null))
    } else {
      None
    },
  }
}

///|
/// In a rule: it points at this one, `[..n.f.about.from(n.f.visit, e.id()), ..]`.
pub fn[H, V, E, R] OneOf::from(
  self : OneOf[E],
  which : Field[E, Id[R]?, Picked],
  id : Expr[H, V, Id[R]],
) -> Array[Cell[H, V, E]] {
  self.cells(which, {
    plan: { column: which.name, value: id.ast, left_out: [], over: None, },
    value: None,
  })
}

///|
/// In a decision: it points at this one.
pub fn[H, V, E, R] OneOf::to(
  self : OneOf[E],
  which : Field[E, Id[R]?, Picked],
  id : Id[R],
) -> Array[Cell[H, V, E]] {
  let id : @plan.Value = Text(id.raw)
  self.cells(which, {
    plan: {
      column: which.name,
      value: Lit(written(which.ty.plan, id)),
      left_out: [],
      over: None,
    },
    value: Some(Ok(id)),
  })
}

///|
/// It points at none. Only where that was declared, with `or_none`.
pub fn[H, V, E] OneOf::none(self : OneOf[E]) -> Array[Cell[H, V, E]] {
  self.columns.map(c => empty_cell(c, given=true))
}

///|
/// A key for each kind: under the same `per` there is one row at most for each that is pointed at.
pub fn[E] OneOf::keys(
  self : OneOf[E],
  per~ : Array[Col[E]],
  while_? : InStates[E],
  or_refuse~ : Refusal,
) -> Array[Key[E]] {
  self.columns.map(name => {
    key([..per, { name, as_read: None, }], while_?, or_refuse~)
  })
}
