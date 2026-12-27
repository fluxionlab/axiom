///|
/// Declares the columns of rows that nobody makes: there is one for all rows of `R` that have the same in some
/// columns, as long as there are any. It is had only while such an entity is declared.
pub struct InCommon[E, R] {
  priv columns : Columns[E]
  priv pairs : Array[(String, String)]
}

///|
fn[E, R, T, U, K, L] InCommon::add(
  self : InCommon[E, R],
  name : String,
  ty : Type[T],
  from : Field[R, U, K],
  how : @plan.How,
) -> Field[E, T, L] {
  self.pairs.push((from.name, name))
  self.columns.add(name, ty, how)
}

///|
/// What is in it where it is not empty.
fn[T] inside(t : Type[T?]) -> Type[T] {
  {
    plan: match t.plan {
      Opt(plan) => plan
      plan => plan
    },
    enc: v => (t.enc)(Some(v)),
    dec: v => {
      match (t.dec)(v) {
        Some(v) => v
        None => raise BadValue("not empty")
      }
    },
  }
}

///|
/// One of the columns they have in common. There is a row for each value there is, or for each of what all such
/// columns have together.
pub fn[E, R, T, K : Stored] InCommon::by(
  self : InCommon[E, R],
  name : String,
  from : Field[R, T, K],
) -> Field[E, T, Fixed] {
  self.add(name, from.ty, from, Fixed)
}

///|
/// The same of one that may be empty. As long as it is, that row is of none.
pub fn[E, R, T, K : Stored] InCommon::maybe_by(
  self : InCommon[E, R],
  name : String,
  from : Field[R, T?, K],
) -> Field[E, T, Fixed] {
  self.add(name, inside(from.ty), from, Fixed)
}

///|
/// The same of a reference, which can be walked from here too. It is in the way of nobody who removes the one it
/// points at: when that goes, those it is made of are gone.
pub fn[E, R, X, K : Stored] InCommon::by_ref(
  self : InCommon[E, R],
  name : String,
  from : Field[R, Id[X], K],
) -> Field[E, Id[X], Link] {
  self.add(name, from.ty, from, Link)
}

///|
/// The same of a reference that may be empty. As long as it is, that row is of none.
pub fn[E, R, X, K : Stored] InCommon::maybe_by_ref(
  self : InCommon[E, R],
  name : String,
  from : Field[R, Id[X]?, K],
) -> Field[E, Id[X], Link] {
  self.add(name, inside(from.ty), from, Link)
}

///|
/// Another column of it, computed as those of any other entity are: say how with `compute` in a module.
pub fn[E, R, T] InCommon::derived(
  self : InCommon[E, R],
  name : String,
  ty : Type[T],
) -> Field[E, T, Derived] {
  self.columns.derived(name, ty)
}

///|
/// Whose a computed value is. See `Columns::held_by`.
pub fn[E, R, T : OfSomebody, U, K : Ties] InCommon::held_by(
  self : InCommon[E, R],
  what : Field[E, T, Derived],
  who : Field[E, Id[U], K],
) -> Field[E, T, Derived] {
  self.columns.held_by(what, who)
}

///|
/// Rows that are there because others are: one for all rows of `of` that have the same in some columns, as long as
/// one is there of which `where_` holds. `many` is the name of the column with how many there are; `columns` is
/// given that column too.
///
/// Nobody makes such a row, changes it or takes it away, so there is no rule and no decision that can be wrong
/// about it. It is made with the first and goes with the last, in the same dispatch, and the next one of the same
/// is the same row again, by the same id. That is no cause of rules: what has happened is that one of the others
/// came, changed or went, and that is. Nor does anything refer to it, for it goes by itself.
pub fn[E, R] projection(
  name : Name[E],
  of~ : Entity[R],
  many~ : String,
  columns : (InCommon[E, R], Field[E, Int64, Derived]) -> E,
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Entity[E] {
  let c : Columns[E] = Columns::new(name.raw)
  let g : InCommon[E, R] = { columns: c, pairs: [], }
  let f = columns(g, c.derived(many, int))
  let pairs = g.pairs.copy()
  c.gathered.add(name.raw, { ..Bag::empty(), used: [of.plan], })
  {
    name,
    f,
    plan: {
      name: name.raw,
      columns: c.columns.copy(),
      projects: Some({
        entity: name.raw,
        column: many,
        formula: Count,
        source: of.plan.name,
        by: Alike(pairs),
        where_: where_({ row: Line, }).ast,
      }),
    },
    limits: {
      entity: name.raw,
      keys: [
        {
          columns: pairs.map(p => p.1),
          while_: None,
          // Nobody is ever refused by it.
          or_refuse: { code: "", status: 0, },
          replays: false,
          gives_back: [],
          pair: false,
          itself: None,
        },
      ],
      gates: [],
      checks: c.checks.copy(),
      aparts: [],
      one_of: [],
      on_remove: Map([]),
      sequences: [],
    },
    gathered: c.gathered,
    mark: Mark::new(),
  }
}
