// What a rule writes, column by column, and what each of these values is made of. What an expression goes by is told by
// `Program::touches` alone; here it is only asked of one value at a time.

///|
/// One column that a rule writes.
pub(all) struct Put {
  entity : String
  column : String
  how : Puts
  /// What the value goes by. Nothing where it is a number that is written there, or one for the whole dispatch.
  by : Touches
}

///|
pub(all) enum Puts {
  /// Whatever stood there is gone. Where it is said that this is meant, it is said here.
  Instead(over~ : OverPlan?)
  /// It is added to what stands there, or taken away.
  Adds
  /// The row comes to be with it.
  New
}

///|
/// All that this rule may write. `event`: as for `Program::touches`.
pub fn Program::puts(
  self : Program,
  step : StepPlan,
  event : String,
) -> Array[Put] {
  let out : Array[Put] = []
  let { name: _, entity, host, arms, turns: _, } = step
  let nobody : Spoken = { host: ("", Other), line: ("", Other), event, }
  let about = { ..nobody, host: (entity, Own), }
  let of_value = (value : Ast?, of : Spoken) => {
    let look : Looking = {
      program: self,
      out: Touches::none(),
      into: [],
      been: Map([]),
    }
    if value is Some(value) {
      look.reads(value, of)
    }
    look.out
  }
  let put = (
    entity : String,
    cell : CellPlan,
    of : Spoken,
    how : (CellPlan) -> Puts,
  ) => {
    let how = how(cell)
    let value = if how is Adds { cell.adds() } else { Some(cell.value) }
    out.push({ entity, column: cell.column, how, by: of_value(value, of), })
  }
  let new_ = (entity : String, cells : Array[CellPlan], of : Spoken) => {
    cells.each(cell => put(entity, cell, of, _ => New))
  }
  let then = (then : ThenPlan, of : Spoken) => {
    match then {
      Apply(effects) =>
        for effect in effects {
          match effect {
            Set(cell) | SetIfGiven(cell) =>
              put(entity, cell, of, cell => {
                if cell.adds() is Some(_) {
                  Adds
                } else {
                  Instead(over=cell.over)
                }
              })
            // To which state it goes is written there.
            Moves(column~, from=_, to=_, or_refuse=_) =>
              out.push({
                entity,
                column,
                how: Instead(over=None),
                by: of_value(None, of),
              })
            Born(entity~, cells) => new_(entity, cells, of)
            Remove => ()
          }
        }
      Refuse(_) | Skip(_) => ()
    }
  }
  let if_any = (other : ThenPlan?) => {
    if other is Some(other) {
      then(other, nobody)
    }
  }
  match host {
    At(OwnRow) => ()
    At(ById(_, missing~)) => if_any(missing)
    At(ByMaybe(_, none~, missing~)) => {
      then(none, nobody)
      if_any(missing)
    }
    At(ByKey(key=_, _, missing~)) => then(missing, nobody)
    At(OrBorn(key=_, cells, rest~)) => {
      new_(entity, cells, nobody)
      new_(entity, rest, nobody)
    }
    // What is done where there is no anchor, or none of the set, is done to no row.
    Each(_) => ()
  }
  for arm in arms {
    then(arm.then, about)
  }
  out
}

///|
/// What is added to the cell where it is written as itself and something more or less, which does not go by the cell.
pub fn CellPlan::adds(self : CellPlan) -> Ast? {
  let is_it = (x : Ast) => {
    x is Cell(Host, { hops: [], column, .. }) && column == self.column
  }
  let free = (x : Ast) => {
    let mut yes = true
    x.walk(y => {
      if y is Cell(Host | After, { hops: [], column, .. }) &&
        column == self.column {
        yes = false
      }
    })
    yes
  }
  match self.value {
    Apply(Add | Sub, [it, x]) if is_it(it) && free(x) => Some(x)
    Apply(Add, [x, it]) if is_it(it) && free(x) => Some(x)
    _ => None
  }
}

///|
/// What a decision has read of rows, as the columns that are stored. It may have made of it whatever it hands over.
pub fn Program::read_by(
  self : Program,
  ask : AskPlan,
) -> Array[(String, String)] {
  let out = []
  for read in ask.reads {
    let (entity, columns) = match read {
      One(entity~, columns~, ..) | All(entity~, columns~, ..) =>
        (entity, columns)
    }
    for column in columns {
      self
      .stored(entity, column)
      .each(at => if !out.contains(at) { out.push(at) })
    }
  }
  out
}

///|
/// A column by what is stored: a computed one is all that it is computed from.
pub fn Program::stored(
  self : Program,
  entity : String,
  column : String,
) -> Array[(String, String)] {
  let formula = (entity : String, column : String) => {
    self.derived
    .iter()
    .find_first(d => d.entity == entity && d.column == column)
  }
  guard formula(entity, column) is Some(derived) else {
    return [(entity, column)]
  }
  let out = []
  for kind, _ in self.goes_by(derived).asks {
    if kind is Cell(entity, column) && formula(entity, column) is None {
      out.push((entity, column))
    }
  }
  out
}
