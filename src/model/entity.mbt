///|
/// Declares the columns of `E`. It is had only while the entity is declared.
pub struct Columns[E] {
  priv of : String
  priv columns : Array[@plan.ColumnPlan]
}

///|
fn[E, T, K] Columns::add(
  self : Columns[E],
  name : String,
  ty : Type[T],
  how : @plan.How,
) -> Field[E, T, K] {
  self.columns.push({ name, ty: ty.plan, how, owners: [], group: None, })
  { of: self.of, hops: [], name, ty, kept: None, once: false, }
}

///|
/// Changes what is said of a column that was declared before.
fn[E] Columns::change(
  self : Columns[E],
  name : String,
  to : (@plan.ColumnPlan) -> @plan.ColumnPlan,
) -> Unit {
  for i, c in self.columns {
    if c.name == name {
      self.columns[i] = to(c)
    }
  }
}

///|
/// A plain column: given at birth, never changed.
pub fn[E, T] Columns::col(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, Fixed] {
  self.add(name, ty, Fixed)
}

///|
/// Given at birth, changed by rules.
pub fn[E, T] Columns::mutable(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, Mutable] {
  self.add(name, ty, Mutable)
}

///|
/// Born with `starts`, whoever makes the row; no one gives it another. Changed by rules.
pub fn[E, T] Columns::kept(
  self : Columns[E],
  name : String,
  ty : Type[T],
  starts~ : T,
) -> Field[E, T, Kept] {
  let starts = Ok((ty.enc)(starts)) catch { BadValue(why) => Err(why) }
  self.add(name, ty, Kept(starts))
}

///|
/// Points at a row of another entity. Given at birth, never changed.
pub fn[E, R] Columns::refers(
  self : Columns[E],
  name : String,
  to : Name[R],
) -> Field[E, Id[R], Link] {
  self.add(name, id_type(to.raw), Link)
}

///|
/// The same, and the row may be born without it. It is not filled in later: what comes later is a
/// row of its own.
pub fn[E, R] Columns::refers_opt(
  self : Columns[E],
  name : String,
  to : Name[R],
) -> Field[E, Id[R]?, Link] {
  self.add(name, opt(id_type(to.raw)), Link)
}

///|
/// Who made the row: the kernel writes the caller, a row of `who`.
pub fn[E, U] Columns::caller(
  self : Columns[E],
  name : String,
  who : Name[U],
) -> Field[E, Id[U], Stamped] {
  self.add(name, id_type(who.raw), Caller(who.raw))
}

///|
/// The same where the row may also be made by no one of that kind: when something falls due, when
/// another system answers. It is empty then.
pub fn[E, U] Columns::may_caller(
  self : Columns[E],
  name : String,
  who : Name[U],
) -> Field[E, Id[U]?, Stamped] {
  self.add(name, opt(id_type(who.raw)), Caller(who.raw))
}

///|
/// The state of the row. `all` lists every state, so that one nothing leads to is found.
pub fn[E, S : State] Columns::state(
  self : Columns[E],
  name : String,
  all~ : Array[S],
  born~ : Array[S],
) -> Field[E, S, Staged] {
  let texts = all.map(s => Choice::text(s))
  self.add(
    name,
    choice(all, OneOf(texts)),
    State({
      all: texts,
      born: born.map(s => Choice::text(s)),
      next: all.map(s => (Choice::text(s), s.next().map(n => Choice::text(n)))),
      erases: [],
      said_erases: false,
    }),
  )
}

///|
/// Entering one of these states erases the person the row stands for, in the same transaction:
/// every column that is his is cleared. Without it no state erases him.
pub fn[E, S : State] Columns::erases(
  self : Columns[E],
  state : Field[E, S, Staged],
  on~ : Array[S],
) -> Field[E, S, Staged] {
  self.change(state.name, c => {
    guard c.how is State(plan) else { c }
    {
      ..c,
      how: State({
        ..plan,
        erases: [..plan.erases, ..on.map(s => Choice::text(s))],
        said_erases: true,
      }),
    }
  })
  state
}

///|
/// A column the kernel computes. How is said in a module, after every entity is declared, so two
/// entities can be computed from each other.
pub fn[E, T] Columns::derived(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, Derived] {
  self.add(name, ty, Derived)
}

///|
fn[E, T, K] Columns::owned(
  self : Columns[E],
  what : Field[E, T, K],
  owner : @plan.OwnerPlan,
) -> Field[E, T, K] {
  self.change(what.name, c => { ..c, owners: [..c.owners, owner], })
  what
}

///|
fn[E, T, K] Field::owner(
  self : Field[E, T, K],
  shared~ : Bool,
  once~ : Bool,
) -> @plan.OwnerPlan {
  let path = self.path()
  { path, to: path.ty.points_to().unwrap_or(""), shared, once, }
}

///|
/// Whose the value is: erasing him clears it. It is one person's, so this is written once.
pub fn[E, T, K : Own, U, K2 : Ties] Columns::held_by(
  self : Columns[E],
  what : Field[E, Personal[T], K],
  who : Field[E, Id[U], K2],
) -> Field[E, Personal[T], K] {
  self.owned(what, who.owner(shared=false, once=false))
}

///|
/// The row is that person: the name of an account.
pub fn[E, T, K : Own] Columns::held_by_itself(
  self : Columns[E],
  what : Field[E, Personal[T], K],
) -> Field[E, Personal[T], K] {
  self.owned(what, {
    path: { from: self.of, hops: [], column: "id", ty: Id(self.of), },
    to: self.of,
    shared: false,
    once: false,
  })
}

///|
/// He may see it too, and his looks are not put on record. It stays the value of the one it is held
/// by: erasing this one leaves it.
pub fn[E, T, K : Own, U, K2 : Shares] Columns::shared_with(
  self : Columns[E],
  what : Field[E, Personal[T], K],
  who : Field[E, Id[U], K2],
) -> Field[E, Personal[T], K] {
  self.owned(what, who.owner(shared=true, once=who.once))
}

///|
/// Text, or secret text.
pub trait Textual {}

///|
pub impl Textual for String

///|
pub impl[T : Textual] Textual for Secret[T]

///|
/// The last `keep` characters of a column, such as those of a telephone number. The kernel writes
/// them with the column. They are not secret and no look at them is put on record, but they are his
/// and are erased with him.
pub fn[E, T : Textual, K : Own] Columns::tail(
  self : Columns[E],
  name : String,
  of~ : Field[E, Personal[T], K],
  keep~ : Int32,
) -> Field[E, Personal[String], Derived] {
  self.add(name, personal(text(least=0, most=keep)), Tail(of.name, keep))
}

///|
/// The same of a column that may be empty. Where it is, so is this one.
pub fn[E, T : Textual, K : Own] Columns::tail_opt(
  self : Columns[E],
  name : String,
  of~ : Field[E, Personal[T?], K],
  keep~ : Int32,
) -> Field[E, Personal[String?], Derived] {
  self.add(name, personal(opt(text(least=0, most=keep))), Tail(of.name, keep))
}

///|
/// A kind of row. `f` holds its columns.
pub struct Entity[E] {
  name : Name[E]
  f : E
  priv plan : @plan.EntityPlan
  priv limits : @plan.LimitsPlan
}

///|
/// `keys`: what no two rows have the same.
pub fn[E] entity(
  name : Name[E],
  columns : (Columns[E]) -> E,
  keys~ : (E) -> Array[Key[E]] = _ => [],
) -> Entity[E] {
  let c : Columns[E] = { of: name.raw, columns: [], }
  let f = columns(c)
  // A copy: whoever kept the `Columns` cannot change what was declared.
  {
    name,
    f,
    plan: { name: name.raw, columns: c.columns.copy(), },
    limits: {
      entity: name.raw,
      keys: keys(f).map(k => k.plan),
      gates: [],
      checks: [],
      one_of: [],
      on_remove: Map([]),
      sequences: [],
    },
  }
}

///|
/// Columns that no two rows of `E` have all the same.
pub struct Key[E] {
  priv plan : @plan.KeyPlan
}

///|
/// Whoever would make the second row is answered with `or_refuse`.
pub fn[E] key(columns : Array[Col[E]], or_refuse~ : Refusal) -> Key[E] {
  {
    plan: {
      columns: columns.map(c => c.name),
      while_: None,
      or_refuse: or_refuse.plan,
      replays: false,
      gives_back: [],
      pair: false,
      itself: None,
    },
  }
}

///|
/// Something a module holds.
pub struct Part {
  priv plan : @plan.PartPlan
  /// The entities it was declared with, as its author had them in hand.
  priv used : Array[(String, @plan.EntityPlan)]
}

///|
pub fn[E] Entity::part(self : Entity[E]) -> Part {
  { plan: Entity(self.plan, self.limits), used: [], }
}

///|
/// A part of an application. Everything it uses has to be in one of its modules.
pub struct Module {
  priv plan : @plan.ModulePlan
}

///|
pub fn module_(name : String, parts : Array[Part]) -> Module {
  {
    plan: {
      name,
      parts: parts.map(p => p.plan),
      used: parts.map(p => p.used).flatten(),
    },
  }
}

///|
/// What the module says, with the types taken off. Only a package of the framework can ask.
pub fn Module::plan(self : Module, _cap : @kernel.Cap) -> @plan.ModulePlan {
  self.plan
}
