// Who may write a row: the package that declares the entity, and no other. The pen stays with it; what it
// lets out is the entity, to be read and referred to, and rules with a name of their own that others hang
// on what happens on their side.

///|
/// Tells one declaration from every other, those that say the same included.
priv struct Mark {
  unit : Ref[Unit]
}

///|
fn Mark::new() -> Mark {
  { unit: { val: (), }, }
}

///|
fn Mark::same(self : Mark, other : Mark) -> Bool {
  physical_equal(self.unit, other.unit)
}

///|
/// An entity as its owner has it. Whoever has the pen can make its rows and change them. One made anew
/// for an entity that somebody else declares is not its pen: an application with a rule that wrote with
/// it cannot be opened, and a decision that hands over a row with it stops.
pub struct Pen[E] {
  priv entity : Entity[E]
}

///|
/// Declares an entity, as `entity` does, and gives the pen.
pub fn[E] pen(
  name : Name[E],
  columns : (Columns[E]) -> E,
  keys~ : (E) -> Array[Key[E]] = _ => [],
  gates~ : (E) -> Array[Gate[E]] = _ => [],
  checks~ : (E) -> Array[Check[E]] = _ => [],
  apart~ : (E) -> Array[Apart[E]] = _ => [],
) -> Pen[E] {
  { entity: entity(name, columns, keys~, gates~, checks~, apart~), }
}

///|
/// What everybody may have: nothing can be written with it.
pub fn[E] Pen::entity(self : Pen[E]) -> Entity[E] {
  self.entity
}

///|
fn[E] Pen::signs(self : Pen[E], bag : Bag) -> Bag {
  {
    ..bag,
    used: [..bag.used, self.entity.plan],
    signed: [..bag.signed, (self.entity.plan.name, self.entity.mark)],
  }
}

///|
/// A decision hands over a row: here the pen is seen only when it runs.
fn[E] Pen::writes_in(self : Pen[E], mark : Mark) -> Unit raise {
  guard self.entity.mark.same(mark) else {
    raise @code.Misused(
      "a row of \{self.entity.plan.name} is written with a pen that is not its own: only what declares it can",
    )
  }
}

///|
/// Changes the row the rule is about, and does what goes with it.
pub fn[E, V] Pen::apply(
  self : Pen[E],
  first : Effect[E, V],
  more~ : Array[Effect[E, V]] = [],
) -> Then[E, V] {
  let then = apply(first, more~)
  { ..then, bag: self.signs(then.bag), }
}

///|
/// Makes a row. The one the rule is about may be somebody else's: it is only read.
pub fn[E, H, V] Pen::born(
  self : Pen[E],
  cells : (After[H, V]) -> Array[Cell[H, V, E]],
) -> Effect[H, V] {
  let made = born(self.entity, cells)
  { ..made, bag: self.signs(made.bag), }
}

///|
/// An arm that only makes rows, and leaves the one the rule is about as it is.
pub fn[E, H, V] Pen::births(
  self : Pen[E],
  cells : (After[H, V]) -> Array[Cell[H, V, E]],
) -> Then[H, V] {
  apply(self.born(cells))
}

///|
/// The row with this key, or a new one.
pub fn[E, V] Pen::or_born(
  self : Pen[E],
  key : Array[Match[E, V, E]],
  rest : Array[Cell[E, V, E]],
) -> Target[E, V] {
  let target = or_born(key, rest)
  {
    find: limits => {
      let (plan, bag) = (target.find)(limits)
      (plan, self.signs(bag))
    },
  }
}

///|
/// A row a decision hands over.
pub fn[E, I] Pen::row(
  self : Pen[E],
  into : Appends[I, E],
  cells : Array[Cell[Plain, Plain, E]],
) -> NewRow[I] raise {
  self.writes_in(into.mark)
  into.row(cells)
}

///|
/// The same with its id told beforehand.
pub fn[E, I, U] Pen::numbered(
  self : Pen[E],
  ctx : Ctx[I, U],
  into : Appends[I, E],
  cells : Array[Cell[Plain, Plain, E]],
) -> Numbered[I, E] raise {
  self.writes_in(into.mark)
  ctx.numbered(into, cells)
}

///|
/// A new version of a row that a decision hands over.
pub fn[E, I] Pen::version(
  self : Pen[E],
  into : Rewrites[I, E],
  old : Row[E],
  cells : Array[Rewritten[E]],
) -> NewRow[I] raise {
  self.writes_in(into.mark)
  into.version(old, cells)
}

///|
/// What is done outside for a row, see `process`: it moves the state of that row.
pub fn[E, S : State, P] Pen::process(
  self : Pen[E],
  name : String,
  state~ : (E) -> Field[E, S, Staged],
  starts~ : Array[S],
  sends~ : (Host[E, Plain]) -> Array[Sent[E]],
  retry~ : Retry,
  receipt~ : (Columns[P]) -> P,
  completed~ : (P) -> Array[Step[Answer[E, P]]],
  failed~ : Array[Step[Answer[E, Failure]]],
  unknown~ : S,
  look_up~ : LookUp,
  turned~ : Turned[E, P],
  late? : Late[E, P],
) -> Process[E, P] {
  let made = process(
    name,
    of=self.entity,
    state~,
    starts~,
    sends~,
    retry~,
    receipt~,
    completed~,
    failed~,
    unknown~,
    look_up~,
    turned~,
    late?,
  )
  made.gathered.signed.push((name, self.entity.plan.name, self.entity.mark))
  made
}

///|
/// The same entity, of which it is not put on record what becomes of its rows. Without this it is: which
/// dispatch, which row, which column, what stood there and what does now, and by which rules; of personal
/// data and of secrets only that they have changed. For rows that change so often that nobody would ever
/// look, or that tell all of it themselves. The listing names it, and `why`.
pub fn[E] Pen::unrecorded(self : Pen[E], why? : String) -> Pen[E] {
  let gathered = self.entity.gathered
  let unrecorded = [(self.entity.plan.name, why)]
  { entity: { ..self.entity, gathered: { ..gathered, unrecorded, }, }, }
}

///|
/// Where something is written with a pen that is not the one of the entity in the modules. Only a package
/// of the framework can ask.
pub fn forged(
  modules : Array[Module],
  _cap : @kernel.Cap,
) -> Array[(String, String)] {
  let owns : Map[String, Mark] = Map([])
  for m in modules {
    for one in m.owns {
      owns[one.0] = one.1
    }
  }
  let out = []
  for m in modules {
    for one in m.signed {
      let (at, entity, mark) = one
      if owns.get(entity) is Some(own) && !own.same(mark) {
        out.push(
          (
            at,
            "it writes a \{entity} with a pen that is not its own: only what declares it can",
          ),
        )
      }
    }
  }
  out
}
