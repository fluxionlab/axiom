///|
/// Declares the columns of `E`. It is had only while the entity is declared.
pub struct Columns[E] {
  priv of : String
  priv columns : Array[@plan.ColumnPlan]
  priv sequences : Array[(String, Array[String])]
  priv on_remove : Map[String, @plan.OnRemove]
  priv one_of : Array[(Array[String], Bool)]
  /// Those that came with groups of columns.
  priv checks : Array[@plan.CheckPlan]
  priv gathered : Gathered
}

///|
/// What becomes of a row when the one it refers to is removed.
pub(all) enum OnRemove {
  /// That one cannot be removed.
  Refuse
  /// It goes too.
  RemoveToo
}

///|
fn[E] Columns::gone(
  self : Columns[E],
  name : String,
  on_remove : OnRemove,
) -> Unit {
  if on_remove is RemoveToo {
    self.on_remove[name] = RemoveToo
  }
}

///|
fn[E] Columns::new(of : String) -> Columns[E] {
  {
    of,
    columns: [],
    sequences: [],
    on_remove: Map([]),
    one_of: [],
    checks: [],
    gathered: Gathered::new(),
  }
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
  on_remove~ : OnRemove = Refuse,
) -> Field[E, Id[R], Link] {
  self.gone(name, on_remove)
  self.add(name, id_type(to.raw), Link)
}

///|
/// The same, and the row may be born without it. It is not filled in later: what comes later is a
/// row of its own.
pub fn[E, R] Columns::refers_opt(
  self : Columns[E],
  name : String,
  to : Name[R],
  on_remove~ : OnRemove = Refuse,
) -> Field[E, Id[R]?, Link] {
  self.gone(name, on_remove)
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
/// Which one it is among the rows with the same values in `within`, from 1 on. No number is given
/// twice; where a row is removed a gap stays, so it does not tell how many there are.
pub fn[E] Columns::sequence(
  self : Columns[E],
  name : String,
  within~ : Array[Col[E]],
) -> Field[E, Int64, Stamped] {
  self.sequences.push((name, within.map(c => c.name)))
  self.add(name, int, Sequence)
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
/// Personal data. A computed column may have none of it: no row to take it from.
pub trait OfSomebody {}

///|
pub impl[T] OfSomebody for Personal[T]

///|
pub impl[T] OfSomebody for Personal[T]?

///|
/// Whose the value is: erasing him clears it. It is one person's, so this is written once.
pub fn[E, T : OfSomebody, K : Own, U, K2 : Ties] Columns::held_by(
  self : Columns[E],
  what : Field[E, T, K],
  who : Field[E, Id[U], K2],
) -> Field[E, T, K] {
  self.owned(what, who.owner(shared=false, once=false))
}

///|
/// The row is that person: the name of an account.
pub fn[E, T : OfSomebody, K : Own] Columns::held_by_itself(
  self : Columns[E],
  what : Field[E, T, K],
) -> Field[E, T, K] {
  self.owned(what, itself(self.of))
}

///|
fn itself(of : String) -> @plan.OwnerPlan {
  {
    path: { from: of, hops: [], column: "id", ty: Id(of), },
    to: of,
    shared: false,
    once: false,
  }
}

///|
/// He may see it too, and his looks are not put on record. It stays the value of the one it is held
/// by: erasing this one leaves it.
pub fn[E, T : OfSomebody, K : Own, U, K2 : Shares] Columns::shared_with(
  self : Columns[E],
  what : Field[E, T, K],
  who : Field[E, Id[U], K2],
) -> Field[E, T, K] {
  self.owned(what, who.owner(shared=true, once=who.once))
}

///|
/// Text, or secret text.
pub trait Textual {
  fn letters(Self) -> String
}

///|
pub impl Textual for String with fn letters(self) {
  self
}

///|
pub impl[T : Textual] Textual for Secret[T] with fn letters(self) {
  self.value.letters()
}

///|
/// The same where there may be none.
pub trait TextualOpt {
  fn letters_opt(Self) -> String?
}

///|
pub impl[T : Textual] TextualOpt for T? with fn letters_opt(self) {
  self.map(x => x.letters())
}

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
  priv gathered : Gathered
  priv mark : Mark
}

///|
/// `keys`: what no two rows have the same. `gates`: what has to hold when a row comes into a state.
/// `checks`: what holds among its columns at any time. `apart`: which rows never overlap in time.
pub fn[E] entity(
  name : Name[E],
  columns : (Columns[E]) -> E,
  keys~ : (E) -> Array[Key[E]] = _ => [],
  gates~ : (E) -> Array[Gate[E]] = _ => [],
  checks~ : (E) -> Array[Check[E]] = _ => [],
  apart~ : (E) -> Array[Apart[E]] = _ => [],
) -> Entity[E] {
  let c : Columns[E] = Columns::new(name.raw)
  let f = columns(c)
  // Copies: whoever kept the `Columns` cannot change what was declared.
  {
    name,
    f,
    plan: { name: name.raw, columns: c.columns.copy(), },
    limits: {
      entity: name.raw,
      keys: keys(f).map(k => k.plan),
      gates: gates(f).map(g => g.plan),
      checks: [..c.checks, ..checks(f).map(c => c.plan)],
      aparts: apart(f).map(a => a.plan),
      one_of: c.one_of.map(g => (g.0.copy(), g.1)),
      on_remove: c.on_remove.copy(),
      sequences: c.sequences.copy(),
    },
    gathered: c.gathered,
    mark: Mark::new(),
  }
}

///|
/// Something a module holds.
pub struct Part {
  priv plan : @plan.PartPlan
  priv gathered : Gathered
}

///|
fn Part::of(plan : @plan.PartPlan, gathered : Gathered) -> Part {
  { plan, gathered, }
}

///|
pub fn[E] Entity::part(self : Entity[E]) -> Part {
  Part::of(Entity(self.plan, self.limits), {
    ..self.gathered,
    owns: [(self.plan.name, self.mark)],
  })
}

///|
/// A part of an application. Everything it uses has to be in one of its modules.
pub struct Module {
  priv plan : @plan.ModulePlan
  /// Its interactions as they were declared. In `plan` they have the rules `wires` gives them as well.
  priv declared : Array[@plan.AskPlan]
  priv codes : @code.Codes
  priv owns : Array[(String, Mark)]
  priv signed : Array[(String, String, Mark)]
  /// What it does when a moment comes, be the timer its own or of another module.
  priv due : Array[(@plan.TimerPlan, Array[@plan.StepPlan])]
}

///|
/// `wires`: which rules are done when something happens to a row, and how derived columns are
/// computed.
pub fn module_(
  name : String,
  parts : Array[Part],
  wires~ : (Wiring) -> Unit = _ => (),
) -> Module {
  let w : Wiring = {
    name,
    wires: [],
    derived: [],
    asked: [],
    due: [],
    gathered: Gathered::new(),
  }
  wires(w)
  for one in w.asked {
    if !parts.iter().any(p => p.plan is Interaction(i) && i.name == one.0) {
      w.gathered.wrong(
        GivenElsewhere,
        one.0,
        "module \{name} gives it rules, and it is no part of that module: they would never be done. Give them with when_asked in the module that holds it",
      )
    }
  }
  let declared = parts.filter_map(p => {
    if p.plan is Interaction(i) {
      Some(i)
    } else {
      None
    }
  })
  let parts = parts.map(p => {
    guard p.plan is Interaction(i) else { return p }
    let steps = i.steps.copy()
    for one in w.asked {
      if one.0 == i.name {
        steps.append(one.1)
      }
    }
    Part::of(Interaction({ ..i, steps, }), p.gathered)
  })
  let all = [..parts.map(p => p.gathered), w.gathered]
  let codes : @code.Codes = Map([])
  for one in all {
    for key, code in one.codes {
      codes[key] = code
    }
  }
  {
    plan: {
      name,
      parts: parts.map(p => p.plan),
      wires: w.wires.copy(),
      derived: w.derived.copy(),
      unrecorded: all.map(g => g.unrecorded).flatten(),
      used: all.map(g => g.used).flatten(),
      unfit: all.map(g => g.unfit).flatten(),
    },
    declared,
    codes,
    owns: all.map(g => g.owns).flatten(),
    signed: all.map(g => g.signed).flatten(),
    due: w.due.copy(),
  }
}

///|
/// What the modules of an application say, with the types taken off. They are asked together, for what is
/// done when a moment comes may be said in another module than the one that has the timer. Only a package
/// of the framework can ask.
pub fn plans_of_modules(
  modules : Array[Module],
  _cap : @kernel.Cap,
) -> Array[@plan.ModulePlan] {
  let held = modules
    .map(m => m.plan.parts)
    .flatten()
    .filter_map(p => if p is Timer(t) { Some(t) } else { None })
  modules.map(m => {
    let unfit = m.plan.unfit.copy()
    for one in m.due {
      if !held.contains(one.0) {
        unfit.push({
          kind: DueNowhere,
          at: one.0.name,
          what: "module \{m.plan.name} says what is done when it is due, and no module holds this timer: it would never be done. Put the timer among the parts of a module",
        })
      }
    }
    let parts = m.plan.parts.map(p => {
      guard p is Timer(t) else { return p }
      // What it is given itself comes first, as long as that can be written.
      let steps = t.steps.copy()
      for m in modules {
        for one in m.due {
          if one.0 == t {
            steps.append(one.1)
          }
        }
      }
      Timer({ ..t, steps, })
    })
    { ..m.plan, parts, unfit, }
  })
}

///|
/// The same of one module that stands alone.
pub fn Module::plan(self : Module, cap : @kernel.Cap) -> @plan.ModulePlan {
  plans_of_modules([self], cap)[0]
}

///|
/// Its interactions as they were declared, without the rules `Wiring::when_asked` gives them: whoever is
/// handed an interaction sees by it whether it is one of these. Only a package of the framework can ask.
pub fn Module::declared(
  self : Module,
  _cap : @kernel.Cap,
) -> Array[@plan.AskPlan] {
  self.declared
}

///|
/// The functions of the application in it, which no plan can hold. Only a package of the framework can
/// ask.
pub fn Module::codes(self : Module, _cap : @kernel.Cap) -> @code.Codes {
  self.codes
}
