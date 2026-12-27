// A rule may come to one row for several causes, one after the other, and each time change what the next goes by: then
// which group the row comes to next hangs on what the one before has left. It is worked out here beforehand, over the
// cells alone, so that what all of them need is held and read at once. Nothing is done by it, and nothing hangs on its
// being right: whoever has his turn asks again.
//
// It is of one rule only. Where several change the same row one after the other, and each goes by what the ones before
// have left, each rule reads for all its turns when the first of them comes. And it stops at a row that is removed on
// the way, or where an arm is told by a function of the application.

///|
/// What becomes of the rows that these turns come to more than once: at each node what is caused there, told of the row as
/// the turns before have left it. `calls`: all of one rule, in the order in which they have their turns. What is told of
/// each as if it were the first is not among them.
fn Work::one_by_one(self : Work, calls : Array[Call]) -> Array[Array[Stand]] {
  let out = Gathered::new(self.root.nodes.length())
  // None where it cannot be told what has been left there.
  let left : Map[@plan.RowKey, At?] = Map([])
  let nobody = []
  guard calls is [_, _, ..] else { return out.stands }
  for call in calls {
    // What is missing is noted. It is read, and then all of this is asked once more.
    let hosts = self.hosts_as_first(call, nobody) catch { _ => continue }
    for eyes in hosts {
      guard eyes.host is Some(host) else { continue }
      let key = self.known_as(call, eyes, host) catch { _ => continue }
      let (at, again) = match left.get(key) {
        None => (host, false)
        Some(None) => continue
        Some(Some(at)) => (at, true)
      }
      left[key] = self.leaves(
        call,
        key,
        at,
        eyes,
        if again {
          Some(out)
        } else {
          None
        },
      ) catch {
        _ => None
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
/// The row as this turn leaves it, where that can be told. What follows from its having changed is put into `out`.
fn Work::leaves(
  self : Work,
  call : Call,
  key : @plan.RowKey,
  at : At,
  eyes : Eyes,
  out : Gathered?,
) -> At? raise @eval.Short {
  let { step, event, .. } = call
  let cells = match at {
    Row(key) =>
      match self.store.get(key) {
        Some(row) => row.cells
        None => return None
      }
    Given(_, _, cells) | Kept(_, cells) | Caused(_, cells) => cells
  }
  let as_ = (cells : @plan.Cells) => {
    if is_foretold(key.id) {
      At::Given(key.entity, key.id, cells)
    } else {
      Kept(key, cells)
    }
  }
  let was = as_(cells)
  let eyes = on(eyes, { row: was, newborn: false, })
  for i, arm in step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => true
      When(cond) => @eval.holds(cond, eyes)
      Judged(_, _, _, ..) => return None
    }
    guard holds else { continue }
    guard arm.then is Apply(effects) else { return Some(was) }
    guard !effects.iter().any(e => e is Remove) else { return None }
    let now = self.written_over(step.entity, effects, cells, eyes)
    if out is Some(out) && now != cells {
      let stand : Stand = { event: as_(now), was: Some(was), }
      self.follows(out, event.node, step, i, arm.then, stand)
      self.goes_up(key, Some(cells), Some(now))
    }
    return Some(as_(now))
  }
  Some(was)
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
  guard then is Apply(effects) &&
    self
    .program()
    .caused_by(self.root.root, self.root.nodes[node])
    .search_by(one => one.name == step.name)
    is Some(place) else {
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
