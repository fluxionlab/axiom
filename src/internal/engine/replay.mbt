// A key says that the same thing told again gives back the row there is: whether it is the same, and
// what of that row he is given.

///|
/// What an interaction decides by, for deciding it once more.
priv struct Asked {
  ask : @plan.AskPlan
  cells : @plan.Cells
  decide : async (&@code.Port, @plan.Cells) -> Array[@code.Given]
  /// It has asked when it was received.
  mut by_received : Bool
  /// What it says at another moment, received at another; `None` where it declines. Rows that were born at one
  /// moment are held against one answer.
  then : Map[(Int64, Int64), Array[@code.Given]?]
}

///|
/// The row there is, where a key that replays finds one and what is said of it is the same. The same
/// key with something else is refused. `given`: what was said of the row, before anything was added
/// to it; `made_by`: what a rule works it out from.
async fn Work::replayed(
  self : Work,
  entity : @plan.EntityPlan,
  given : @plan.Cells,
  cells : @plan.Cells,
  doing : Doing,
  made_by : (Array[@plan.CellPlan], Eyes)?,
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
    // One that this very dispatch has made is not in the database yet. What is told of the two is told at one moment.
    let made = self.made.get(old)
    let birth = if made is None {
      self.births_known(entity.name, [id])
      guard self.old_births.get(old) is Some(birth) else {
        raise @run.Stop::Broken(
          "\{entity.name} \{id}: when it was born is lost",
        )
      }
      Some(birth)
    } else {
      None
    }
    let mut new_ids : Array[String] = []
    let received = if birth is Some(_) &&
      (
        (
          doing.branch is Decided &&
          self.asked is Some({ by_received: true, .. })
        ) ||
        (
          made_by is Some((cells, _)) &&
          cells.iter().any(cell => cell.value.goes_by_received())
        )
      ) {
      self.received_known(entity.name, [id])
      guard self.old_received.get(old) is Some(at) else {
        raise @run.Stop::Broken(
          "\{entity.name} \{id}: when it was asked for is lost",
        )
      }
      at
    } else {
      self.received
    }
    let said = if birth is Some(birth) &&
      doing.branch is Decided &&
      self.asked is Some(asked) {
      guard self.decided_then(asked, birth.at, received) is Some(then) else {
        raise different
      }
      then
    } else if made_by is Some((cells, eyes)) {
      new_ids = self.with_a_new_id(cells, eyes)
      if birth is Some(birth) {
        self.worked_out_then(
          entity.name,
          given,
          cells,
          eyes,
          birth.at,
          received,
        )
      } else {
        given
      }
    } else {
      given
    }
    let compared : @plan.Cells = Map([])
    for column in entity.columns {
      if new_ids.contains(column.name) ||
        limits.sequences.iter().any(s => s.0 == column.name) {
        continue
      }
      match (column.how, said.get(column.name)) {
        (Caller(_) | Derived, _) => ()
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
    let was = match (made, birth) {
      (Some(made), _) => {
        let was = row.cells.copy()
        for column in may_change {
          if made.birth.get(column) is Some(value) {
            was[column] = value
          }
        }
        was
      }
      (None, Some(birth)) => birth.cells(row, may_change)
      (None, None) => row.cells
    }
    let new = was.copy()
    for column, value in compared {
      new[column] = value
    }
    guard self.store.tables.same_row(entity.name, old=was, new~) else {
      raise different
    }
    return Some(old)
  }
  None
}

///|
/// The columns that say which row has caused it, where that one was not there before: its id is another each time,
/// and says nothing of whether it is the same thing.
fn Work::with_a_new_id(
  self : Work,
  made : Array[@plan.CellPlan],
  eyes : Eyes,
) -> Array[String] {
  if eyes.event is Some(Row(key)) && !self.made.contains(key) {
    return []
  }
  made
  .filter(cell => {
    let mut out = false
    cell.value.walk(a => if a is IdOf(Event) { out = true })
    out
  })
  .map(cell => cell.column)
}

///|
/// What a rule says of this row, as at the moment the old one was born, and received when that was: see
/// `decided_then`. Nothing is held for it and nothing is kept.
async fn Work::worked_out_then(
  self : Work,
  entity : String,
  given : @plan.Cells,
  made : Array[@plan.CellPlan],
  eyes : Eyes,
  born : Int64,
  received : Int64,
) -> @plan.Cells {
  let by_moment = made.filter(cell => {
    let mut out = false
    cell.value.walk(a => if a is (Now | EvenLate(_) | Received) { out = true })
    out
  })
  guard by_moment is [_, ..] else { return given }
  let then = {
    ..self,
    now: Some(born),
    received,
    quiet: 1,
    settings: self.settings.copy(),
    ledger: Ledger::new(),
  }
  let said = given.copy()
  for
    column, value in then.ask(() => {
      then.cells(entity, by_moment, { ..eyes, work: then, })
    }) {
    said[column] = value
  }
  said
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
/// Reads when that was received which put these rows there, where it is not known yet.
async fn Work::received_known(
  self : Work,
  entity : String,
  ids : Array[String],
) -> Unit {
  let rows = []
  for id in ids {
    let key : @plan.RowKey = { entity, id, }
    if !self.old_received.contains(key) &&
      self.old_births.get(key) is Some(birth) {
      rows.push((id, birth.at))
    }
  }
  guard rows is [_, ..] else { return }
  for
    id, at in @land.received_of_births(
      self.tx(),
      self.store.tables,
      entity,
      rows,
    ) {
    self.old_received[{ entity, id, }] = at
  }
}

///|
/// What the decision says of this row when it is asked once more, as at the moment the old one was
/// born, and received when that was: a moment it has worked out from its own is then the same, and one
/// it has worked out from the payload is another as soon as the payload is. None where it declines now,
/// or hands over something else. Nothing is held for it and nothing is kept.
async fn Work::decided_then(
  self : Work,
  asked : Asked,
  born : Int64,
  received : Int64,
) -> @plan.Cells? {
  let then = match asked.then.get((born, received)) {
    Some(then) => then
    None => {
      let then = self.decides_at(asked, born, received)
      asked.then[(born, received)] = then
      then
    }
  }
  guard then is Some(given) else { return None }
  let kind = (one : @code.Given) => {
    match one {
      Append(entity~, _, ..) => entity
    }
  }
  guard self.handed_over is Some((now, _)) &&
    now.map(kind) == given.map(kind) &&
    given.get(self.ledger.nth) is Some(Append(cells, ..)) else {
    return None
  }
  Some(cells)
}

///|
/// The decision once more, at this moment and by what there was before anything was done. What it has read is there.
async fn Work::decides_at(
  self : Work,
  asked : Asked,
  born : Int64,
  received : Int64,
) -> Array[@code.Given]? {
  let run = self.run
  let ids = run.ids
  defer {
    run.ids = ids
  }
  run.ids = self.decided_from
  let then = {
    ..self,
    store: self.store.anew(),
    read: Map([]),
    chosen: Map([]),
    choosing: None,
    now: Some(born),
    received,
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
  Some(given)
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
  { ..outcome, given: Some((old, given)), result, }
}
