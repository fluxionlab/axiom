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
/// Which goes first where several rules, or one rule for several causes, meet in the same row in the same
/// layer. The owner of that row says it, and it goes wherever these cases go: by `place`, and among those
/// of the same place by `by`, what each was given or what the row that caused it says. Where that is the
/// same too, the ids of what caused them tell. So two rules that one and the same row sets off are to be
/// given different places: they have nothing else to be told apart by. It is compared with what this pen
/// says of others, and never with what another pen says: a rule about two owners' rows has a turn from each.
///
/// `cases` may be about a row of somebody else, where what is made there moves a total of this one.
pub fn[E, H, V] Pen::in_turn(
  self : Pen[E],
  cases : Cases[H, V],
  place~ : Int32 = 0,
  by~ : Array[InTurn[H, V]] = [],
) -> Cases[H, V] {
  let name = self.entity.plan.name
  let unfit = []
  if cases.bag.turns.iter().any(t => t.pen == name) {
    unfit.push(
      (
        @plan.MistakeKind::TurnGivenTwice,
        "the pen of \{name} gives it a turn twice: only one can be meant",
      ),
    )
  }
  let turn : @plan.TurnPlan = {
    pen: name,
    line: { place, by: by.map(t => (t.ast, t.up)), },
  }
  let bag = self.signs({
    ..cases.bag,
    turns: [..cases.bag.turns, turn],
    unfit: [..cases.bag.unfit, ..unfit],
  })
  { ..cases, bag, }
}

///|
/// In which order `each` goes through its rows, where what is done for one has a bearing on the next: by
/// columns of theirs, the id last. The owner of what they meet in says it, be the rows its own or not.
pub fn[E, H] Pen::rows_in_turn(
  self : Pen[E],
  first : RowOrder[H],
  more~ : Array[RowOrder[H]] = [],
) -> Through[H] {
  {
    order: ordered(first, more),
    from: Some([self.entity.plan.name]),
    take: None,
    bag: self.signs(Bag::empty()),
  }
}

///|
/// This pen says the same of the order of these rows. What is done for one of them may have a bearing on the next in
/// rows of several owners, and then each of these has to say it.
pub fn[E, H] Pen::also_in_turn(
  self : Pen[E],
  through : Through[H],
) -> Through[H] {
  let from = [..through.from.unwrap_or([]), self.entity.plan.name]
  { ..through, from: Some(from), bag: self.signs(through.bag), }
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
