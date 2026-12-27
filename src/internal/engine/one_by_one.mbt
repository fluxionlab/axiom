// A rule may come to one row for several causes, one after the other, and each time change what the next goes by: then
// which group the row comes to next hangs on what the one before has left. It is worked out here beforehand, over the
// cells alone, so that what all of them need is held and read at once. Nothing is done by it, and nothing hangs on its
// being right: whoever has his turn asks again.
//
// It is of one rule only. Where several change the same row one after the other, and each goes by what the ones before
// have left, each rule reads for all its turns when the first of them comes.

///|
/// What a turn has left of a row, as far as it can be told.
priv enum Left {
  Stands(At)
  /// It has been removed.
  Gone
  Unknown
}

///|
/// What becomes of the rows that these turns come to more than once: at each node what is caused there, told of the row as
/// the turns before have left it. `calls`: all of one rule, in the order in which they have their turns. What is told of
/// each as if it were the first is not among them.
fn Work::one_by_one(self : Work, calls : Array[Call]) -> Array[Array[Stand]] {
  let out = Gathered::new(self.root.nodes.length())
  let left : Map[@plan.RowKey, Left] = Map([])
  let nobody = []
  guard calls is [_, _, ..] else { return out.stands }
  for call in calls {
    // What is missing is noted. It is read, and then all of this is asked once more.
    let hosts = self.hosts_as_first(call, nobody) catch { _ => continue }
    for eyes in hosts {
      guard eyes.host is Some(host) else { continue }
      let key = self.known_as(call, eyes, host) catch { _ => continue }
      let at = match left.get(key) {
        None => Some(host)
        Some(Stands(at)) => Some(at)
        Some(Gone) => self.made_anew(out, call, eyes) catch { _ => None }
        Some(Unknown) => None
      }
      left[key] = match at {
        Some(at) => {
          let into = if left.contains(key) { Some(out) } else { None }
          self.leaves(call, at, eyes, into) catch {
            _ => Unknown
          }
        }
        None if left.get(key) is Some(Gone) &&
          !(call.step.host is At(OrBorn(_, ..))) => Gone
        None => Unknown
      }
    }
  }
  out.stands
}

///|
/// One that is still to be made goes by its key: whoever comes next for the same finds it.
fn Work::known_as(
  self : Work,
  call : Call,
  eyes : Eyes,
  host : At,
) -> @plan.RowKey raise @eval.Short {
  match (host, call.step.host) {
    (Row(key), _) => key
    (Given(entity, _, _), At(OrBorn(cells, ..))) => {
      let of = self.cells(entity, cells, { ..eyes, host: None, line: None, })
      { entity, id: "\{FORETOLD}\{spelled(entity, of)}", }
    }
    _ => raise Wrong("it is no row")
  }
}

///|
/// The row that this turn makes in the place of one that a turn before it has removed.
fn Work::made_anew(
  self : Work,
  out : Gathered,
  call : Call,
  eyes : Eyes,
) -> At? raise @eval.Short {
  let { step, event, .. } = call
  guard step.host is At(OrBorn(key=_, cells, rest~)) &&
    self.place_of(event.node, step) is Some(place) &&
    eyes.event is Some(cause) else {
    return None
  }
  let eyes = { ..eyes, host: None, line: None, }
  let born = self.cells(step.entity, [..cells, ..rest], eyes)
  self.comes_as_first(step.entity, born, [])
  self.foretell_birth(
    out,
    step.from(node=event.node, step=place, branch=Newborn, effect=0),
    step.entity,
    born,
    { rule: step.name, cause, },
    None,
  )
}

///|
/// What this turn leaves of the row. What follows from its having changed is put into `out`.
fn Work::leaves(
  self : Work,
  call : Call,
  at : At,
  eyes : Eyes,
  out : Gathered?,
) -> Left raise @eval.Short {
  let { step, event, .. } = call
  let (cells, as_) : (@plan.Cells, (@plan.Cells) -> At) = match at {
    Row(key) =>
      match self.store.get(key) {
        Some(row) => (row.cells, cells => Kept(key, cells))
        None => return Gone
      }
    Kept(key, cells) | Caused(key, cells) => (cells, cells => Kept(key, cells))
    Given(entity, id, cells) => (cells, cells => Given(entity, id, cells))
  }
  let was = as_(cells)
  let eyes = on(eyes, { row: was, newborn: false, })
  for i, arm in step.arms {
    guard self.holds_ahead(arm.if_, eyes) else { continue }
    guard arm.then is Apply(effects) else { return Stands(was) }
    guard !effects.iter().any(e => e is Remove) else { return Gone }
    let now = self.written_over(step.entity, effects, cells, eyes)
    if out is Some(out) && now != cells {
      let stand : Stand = { event: as_(now), was: Some(was), }
      self.follows(out, event.node, step, i, arm.then, stand)
      self.goes_up(
        { entity: at.entity(), id: at.id(), },
        Some(cells),
        Some(now),
      )
    }
    return Stands(as_(now))
  }
  Stands(was)
}

///|
/// Whether this arm would be the one. A judgement of the application goes by these two values and nothing else, so it may
/// be asked here too, and it will be asked again. Whatever it raises is told in its turn.
fn Work::holds_ahead(
  self : Work,
  if_ : @plan.GuardPlan,
  eyes : Eyes,
) -> Bool raise @eval.Short {
  match if_ {
    Always | Otherwise => true
    When(cond) => @eval.holds(cond, eyes)
    Judged(key, a, b, ..) => {
      let (a, b) = (@eval.value(a, eyes), @eval.value(b, eyes))
      self.run.judges("", key, a, b) catch {
        _ => raise Wrong("it is not judged beforehand")
      }
    }
  }
}

///|
/// Where the rule stands among those that are caused there.
fn Work::place_of(self : Work, node : Int32, step : @plan.StepPlan) -> Int32? {
  self
  .program()
  .caused_by(self.root.root, self.root.nodes[node])
  .search_by(one => one.name == step.name)
}

///|
/// What is caused by this arm of the rule having changed its row.
fn Work::follows(
  self : Work,
  out : Gathered,
  node : Int32,
  step : @plan.StepPlan,
  arm : Int32,
  then : @plan.ThenPlan,
  stand : Stand,
) -> Unit {
  guard then is Apply(effects) && self.place_of(node, step) is Some(place) else {
    return
  }
  let from = (effect : Int32) => {
    step.from(node~, step=place, branch=Arm(arm), effect~)
  }
  if self.child(from(then.change().unwrap_or(0)), step.entity, Changed([]))
    is Some(n) {
    stand.goes_to(out, n)
  }
  for i, effect in effects {
    if effect is Moves(column~, to~, ..) &&
      self.child(from(i), step.entity, Enters(column~, state=to)) is Some(n) {
      Stand::{ event: stand.event, was: Some(stand.event), }.goes_to(out, n)
    }
  }
}
