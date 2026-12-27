// A key says that the same thing told again gives back the row there is: whether it is the same, and
// what of that row he is given.

///|
/// What an interaction decides by, for deciding it once more.
priv struct Asked {
  ask : @plan.AskPlan
  cells : @plan.Cells
  decide : async (&@code.Port, @plan.Cells) -> Array[@code.Given]
  /// What it says at another moment, and the random codes it was given; `None` where it declines. Rows that were
  /// born at one moment are held against one answer.
  then : Map[Int64, (Array[@code.Given], Array[String])?]
}

///|
/// The row there is, where a key that replays finds one and what is said of it is the same. The same
/// key with something else is refused. `given`: what was said of the row, before anything was added
/// to it; `by_kernel`: columns that are worked out from what is another each time.
async fn Work::replayed(
  self : Work,
  entity : @plan.EntityPlan,
  given : @plan.Cells,
  cells : @plan.Cells,
  doing : Doing,
  by_kernel : Array[String],
) -> @plan.RowKey? {
  guard self.program().limits_of(entity.name) is Some(limits) else {
    return None
  }
  for i, key in limits.keys {
    guard key.replays && key.holds_in(cells) else { continue }
    self.seeks_key(entity.name, i)
    guard self.ask(() => self.store.with_key(entity.name, i, cells)) is [id, ..] else {
      continue
    }
    let old : @plan.RowKey = { entity: entity.name, id, }
    guard self.ask(() => self.store.get(old)) is Some(row) else { continue }
    if self.dry is Some(_) {
      return Some(old)
    }
    let different = @run.Stop::Refused(
      key.or_refuse,
      at="\{entity.name}.key(\{key.columns.join(", ")})",
      about=None,
    )
    self.births_known(entity.name, [id])
    guard self.old_births.get(old) is Some(birth) else {
      raise @run.Stop::Broken("\{entity.name} \{id}: when it was born is lost")
    }
    let born = birth.at
    let codes : Array[String] = []
    let said = if doing.branch is Decided && self.asked is Some(asked) {
      guard self.decided_then(asked, born) is Some(then) else {
        raise different
      }
      codes.append(then.1)
      then.0
    } else {
      given
    }
    let compared : @plan.Cells = Map([])
    for column in entity.columns {
      if by_kernel.contains(column.name) ||
        limits.sequences.iter().any(s => s.0 == column.name) {
        continue
      }
      match (column.how, said.get(column.name)) {
        (Caller(_) | Derived | Tail(_, _), _) => ()
        (_, Some(value)) => compared[column.name] = value
        (Kept(Ok(value)), None) => compared[column.name] = value
        (Kept(Err(_)), None) => compared[column.name] = Null
        (_, None) => raise different
      }
    }
    let may_change = compared
      .keys()
      .filter(c => entity.column(c) is Some(column) && !(column.how is Fixed))
      .collect()
    let was = birth.cells(row, may_change)
    let new = was.copy()
    for column, value in compared {
      new[column] = value
    }
    let whole = compared
      .iter()
      .filter(c => c.1 is Text(text) && codes.contains(text))
      .map(c => c.0)
      .collect()
    guard self.store.tables.told_again(
      {
        entity: entity.name,
        now: born,
        decided: whole,
        codes: whole,
        times: [],
      },
      old=was,
      born~,
      new~,
    ) else {
      raise different
    }
    return Some(old)
  }
  None
}

///|
/// Whether there is a row already that this one is held against, for it has the same key and that one replays.
fn Work::is_told_again(
  self : Work,
  entity : String,
  cells : @plan.Cells,
) -> Bool raise @eval.Short {
  guard self.program().limits_of(entity) is Some(limits) else { return false }
  for i, key in limits.keys {
    if key.replays &&
      key.holds_in(cells) &&
      self.store.with_key(entity, i, cells) is [_, ..] {
      return true
    }
  }
  false
}

///|
/// Reads how these rows were born, where it is not known yet.
async fn Work::births_known(
  self : Work,
  entity : String,
  ids : Array[String],
) -> Unit {
  let ids = ids.filter(id => !self.old_births.contains({ entity, id, }))
  guard ids is [_, ..] else { return }
  for id, birth in @land.births_of(self.tx(), self.store.tables, entity, ids) {
    self.old_births[{ entity, id, }] = birth
  }
}

///|
/// What the decision says of this row when it is asked once more, as at the moment the old one was
/// born: a moment it has worked out from its own is then the same, and one it has worked out from
/// the payload is another as soon as the payload is. With it the random codes it was given. None
/// where it declines now, or hands over something else. Nothing is held for it and nothing is kept.
async fn Work::decided_then(
  self : Work,
  asked : Asked,
  born : Int64,
) -> (@plan.Cells, Array[String])? {
  let then = match asked.then.get(born) {
    Some(then) => then
    None => {
      let then = self.decides_at(asked, born)
      asked.then[born] = then
      then
    }
  }
  guard then is Some((given, codes)) else { return None }
  let kind = (one : @code.Given) => {
    match one {
      Append(entity~, _, ..) => (entity, -1)
      Version(rewrite~, id~, _, ..) => (id, rewrite)
    }
  }
  guard self.handed_over is Some((now, _)) &&
    now.map(kind) == given.map(kind) &&
    given.get(self.ledger.nth) is Some(Append(cells, ..)) else {
    return None
  }
  Some((cells, codes))
}

///|
/// The decision once more, at this moment and by what there was before anything was done. What it has read is there.
async fn Work::decides_at(
  self : Work,
  asked : Asked,
  born : Int64,
) -> (Array[@code.Given], Array[String])? {
  let run = self.run
  let (draws, ids) = (run.draws, run.ids)
  defer {
    run.draws = draws
    run.ids = ids
  }
  run.draws = self.decided_from.0
  run.ids = self.decided_from.1
  let then = {
    ..self,
    store: self.store.anew(),
    read: Map([]),
    now: Some(born),
    quiet: 1,
    ledger: Ledger::new(),
  }
  let (given, _) = then.decision(
    asked.ask,
    asked.cells,
    asked.decide,
    to_compare=true,
  ) catch {
    @run.Stop::Refused(_, ..) => return None
    error => raise error
  }
  let codes = run.memory.codes[self.decided_from.0:run.draws]
    .iter()
    .map(c => c.2)
    .collect()
  Some((given, codes))
}

///|
/// What he is told of a row that was there before, besides its id: its state, and the columns the
/// key names. That is a reading of its own, of one moment, and goes by what he may see at that
/// moment, which nobody holds: so it stands only where nothing at all is written, and the
/// transaction is there for this alone. Where he may not see one of them he is told the id.
async fn Work::gives_back(
  self : Work,
  ending : Ending,
  outcome : @run.Outcome,
) -> @run.Outcome {
  guard self.run.alone && self.by is Some(by) && self.come_upon is [old] else {
    return outcome
  }
  let columns = []
  if self.program().limits_of(old.entity) is Some(limits) {
    for key in limits.keys {
      if key.replays {
        columns.append(key.gives_back)
      }
    }
  }
  let state = match ending.outcome {
    StateOrNumber(entity~, column~) if entity == old.entity => Some(column)
    _ => None
  }
  let all = columns.copy()
  if state is Some(state) && !all.contains(state) {
    all.push(state)
  }
  guard all is [_, ..] else { return outcome }
  let now = self.now.unwrap_or(self.received)
  guard @read.gives_now(
      self.tx(),
      self.run.engine.env,
      self.store.tables,
      by,
      old,
      all,
      act=ending.what,
      now~,
    )
    is Given(cells) else {
    return outcome
  }
  let given : @plan.Cells = Map([])
  for column in columns {
    given[column] = cells.get(column).unwrap_or(Null)
  }
  let result = if state is Some(state) && cells.get(state) is Some(Text(word)) {
    Some((old, Some(word)))
  } else {
    outcome.result
  }
  { ..outcome, given, result, }
}
