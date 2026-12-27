// Who sees whom within a layer. Each finds the rows as the layer has found them, and what those have
// done that are said to be before it. Two of which nothing says who is first find nothing of each
// other; and where that would make a difference, told from what the rules may do and not from what
// they have done, the layer is not begun at all.

///|
/// The others as one of them finds them.
priv struct Beside {
  standing : Standing
  around : @order.Around
  /// What each may do, as far as that has been told.
  mays : (Int32) -> May
}

///|
impl @order.Others for Beside with fn loose(self, entity, column) {
  self.around.loose(self.standing, entity, column)
}

///|
impl @order.Others for Beside with fn shifting(self, entity, column) {
  self.around.shifting(self.standing, entity, column)
}

///|
impl @order.Others for Beside with fn goes(self) {
  self.around.goes(self.standing)
}

///|
impl @order.Others for Beside with fn later(self, _, one, column) {
  // One that has been handed over is nobody's: nothing is said of who finds it.
  guard one.piece >= 0 else { return [] }
  let out = []
  for k in self.around.later(self.standing, one.piece, one.row.entity, column) {
    out.append((self.mays)(k).given_to(one.row, column))
  }
  out
}

///|
/// Of a row that is there it is known.
impl @order.Others for Beside with fn none_made(_, _) {
  false
}

///|
impl @order.Others for Beside with fn as_left(_) {
  false
}

///|
/// Looks at all of them before any is done. `places`: who is said to come before whom. `line`: see `Places::line`.
///
/// What one may change tells what is known of the rows of another, and the less is known, the more there is that it may
/// change: so it is gone through until there is nothing more. What follows from one round for the next is told by
/// `@order.Layer`. Here it is only seen to that what is missing gets read, and that there is an end.
async fn Work::foresee(
  self : Work,
  was : Work,
  calls : Array[Call],
  places : @order.Places,
  line : Array[Int32],
  handed : May,
) -> Array[May] {
  ignore(self)
  let n = calls.length()
  let stands = []
  for call in calls {
    stands.push(call.event.stand(was))
  }
  let rules = calls.map(c => was.held_against(c))
  let steps = calls.map(c => c.step)
  // Of what one like it may write it stays so once it has been told: whether they are about the same row may hang on
  // that itself, and what is not known does not come to be known.
  let twins = Twins::new(places, n)
  let kept = twins.ever
  let place = Array::make(n, 0)
  for at, i in line {
    place[i] = at
  }
  let mut mays : Array[May] = Array::makei(n, _ => May::new())
  let mut layer = @order.Layer::new(was.facts())
  let mut last : Much? = None
  // These too only become more, and where one of them is not told apart any more it stays so.
  let mut crowds : Array[Crowds] = Array::makei(n, _ => Map([]))
  let ways : Map[@plan.RowKey, Array[Array[Int32]]] = Map([])
  // The same by the turn that comes last in it.
  let ending : Map[(@plan.RowKey, Int32), Array[Array[Int32]]] = Map([])
  for pass = 0; pass < most_passes; {
    let now = twins.pair_up(steps, mays, was.facts())
    let mut unread = false
    // What is only not read yet does not count as not known for good.
    let crowded = crowds.map(all => {
      let out : Crowds = Map([])
      for by, common in all {
        out[by] = common.copy()
      }
      out
    })
    let round = layer.copy(standing=kept)
    let next = mays.copy()
    let making = @order.Making::of(next, apart=true)
    for i in line {
      let lacks = Ref(false)
      let guess : @order.Guess = {
        ground: was,
        others: Beside::{
          standing: kept,
          around: round.around(i),
          mays: j => next[j],
        },
        piece: i,
        rule: rules[i],
        stand: stands[i],
        only_about: false,
        turn: None,
        own: mays[i],
        near: making.near(now, place, i, handed.came),
        crowds: crowded[i],
        ways,
        lacks,
      }
      for again = true; again; {
        was.quietly(() => {
          next[i] = guess.look() catch {
            NotRead(_, _) => {
              lacks.val = true
              May::new()
            }
            // What cannot be worked out here stops the rule itself, and that is told in its turn.
            Wrong(_) => { ..May::new(), lost: true, }
          }
        })
        // Now that they are too many, they are worked out once more as one.
        continue next[i].crowded(crowded[i], 4 * (if n < 8 { 8 } else { n }))
      }
      if lacks.val {
        unread = true
      }
      if !unread {
        for one in next[i].came {
          let all = ways.get_or_init(one.row, () => [])
          for its in one.ways {
            // Where it comes about through fewer of them, it does so for all the others too.
            let goes = (way : Array[Int32]) => {
              way.iter().all(j => its.contains(j))
            }
            if !its
              .iter()
              .any(j => {
                ending.get((one.row, j)) is Some(all) && all.iter().any(goes)
              }) {
              all.push(its)
              if its is [.., last] {
                ending.get_or_init((one.row, last), () => []).push(its)
              }
            }
          }
        }
      }
      round.add(i, next[i])
      making.tell(i, next[i])
    }
    // What was missing for any of them is read for all at once, and then they are gone through again.
    if unread {
      guard !was.store.lacks.is_empty() else {
        raise @run.Stop::Broken(
          "something could not be read, and nobody can say what",
        )
      }
      was.store.fetch(was.tx())
      continue pass
    }
    mays = next
    layer = round
    crowds = crowded
    let much = measure(mays, crowds, layer)
    if last == Some(much) {
      return mays
    }
    last = Some(much)
    continue pass + 1
  }
  raise @run.Stop::Broken(
    "\{calls.map(c => c.step.name).join(" ; ")}: it cannot be told what they may do",
  )
}

///|
/// Each time through there is more that may change, or less that is known, and there is an end to both: see
/// `Coming::ways` and `May::crowded`. A few times are enough where the rules are few. This many only keep a
/// mistake in here from holding its locks for ever.
let most_passes : Int32 = 1000

///|
/// How much they may do. Each time it is gone through it can only become more, or be less certain which
/// row it is about and what is written; so where this is the same everything is.
fn measure(
  mays : Array[May],
  crowds : Array[Crowds],
  layer : @order.Layer,
) -> Much {
  let much : Much = {
    writes: layer.size(),
    came: 0,
    cells: 0,
    places: 0,
    any: 0,
    told: 0,
    untold: 0,
    crowds: 0,
    common: 0,
  }
  for may in mays {
    much.came += may.births()
    for one in may.came {
      much.cells += one.cells.length() * one.ways.length()
    }
    much.places += may.asks.length() + may.does.length()
    much.any += may.any_asks.length() + may.any_does.length()
    for _, all in may.gives {
      if all.contains(None) {
        much.untold += 1
      } else {
        much.told += all.length()
      }
    }
  }
  for all in crowds {
    much.crowds += all.length()
    for _, common in all {
      much.common += common.length()
    }
  }
  much
}

///|
#derive(Eq)
priv struct Much {
  writes : Int32
  /// The rows that may be made, and what is known of them.
  mut came : Int32
  mut cells : Int32
  mut places : Int32
  mut any : Int32
  /// What is written into cells of new rows, and the cells of which it cannot be told.
  mut told : Int32
  mut untold : Int32
  /// The births that are not told apart any more, and what is still known of them.
  mut crowds : Int32
  mut common : Int32
}

///|
/// A layer being done.
priv struct Turns {
  was : Work
  start : Touched
  calls : Array[Call]
  mays : Array[May]
  whom : Whom
  /// What each does where all are there whom it finds.
  whole : Array[Piece?]
  /// By which it is, and whom it has found, where some are left out.
  done : Map[String, Piece]
  over : Over
  /// The new rows, each with those it was foreseen as.
  foreseen : Map[@plan.RowKey, Array[@plan.RowKey]]
  /// By the rule and what has caused it, which turns these are.
  by_cause : Map[(String, @plan.RowKey?), Array[Int32]]
  /// The rules of which that is held and read which could not be told before others of the layer were done.
  ready : Map[String, Unit]
  /// The last one that did not come to an end was stopped by what it does itself.
  mut stopped : Bool
}

///|
/// The rows with some of the turns done already, for the next that finds the same and one more. In each case how many.
priv struct Over {
  /// Of those that stand in one of the first places; of one strand, and all that stand before it; of one lot, and all
  /// that it comes after.
  mut places : (Work, Int32)
  strands : Map[Int32, (Work, Int32)]
  lots : Map[Int32, (Work, Int32)]
  /// Those that are listed one by one.
  mut listed : (Work, Array[Piece])?
}

///|
/// The rows as the layer has found them.
fn Turns::nobody(self : Turns) -> Work {
  self.was.fork(self.start.copy())
}

///|
/// The rows with all of these done as they are done where all are there whom they find.
async fn Turns::take(self : Turns, over : Work, all : ArrayView[Int32]) -> Unit {
  for i in all {
    for part in self.piece(i, self.whom.all(i)).parts {
      over.take_over(part, [])
    }
  }
}

///|
/// The rows with all done that are said to come before this one, which is even.
async fn Turns::over_said(self : Turns, i : Int32) -> Work {
  let whom = self.whom
  let place = whom.places.place[i]
  if self.over.places.1 > (if place < 0 { 0 } else { place }) {
    self.over.places = (self.nobody(), 0)
  }
  let (over, so_far) = self.over.places
  guard place >= 0 else { return over }
  for at in so_far..<place {
    self.take(over, whom.of_place[at])
    self.over.places = (over, at + 1)
  }
  let before = whom.before[i]
  guard before > 0 else { return over }
  let strand = whom.places.strand[i]
  let (mine, so_far) = match self.over.strands.get(strand) {
    Some((mine, so_far)) if so_far <= before => (mine, so_far)
    _ => (over.fork(over.store.now.copy()), 0)
  }
  self.take(mine, whom.of_strand[strand][so_far:before])
  self.over.strands[strand] = (mine, before)
  mine
}

///|
/// What it does is done here too. What one of which nothing is said has done to a row that is only there by those before
/// it is nothing to one that does not find that row. Whether it was all of it.
async fn Work::take_beside(self : Work, one : Piece) -> Bool {
  let mut all = true
  for part in one.parts {
    if self.has_rows_of(part) {
      self.take_over(part, [])
    } else {
      all = false
    }
  }
  all
}

///|
/// The rows as this one finds them.
async fn Turns::over_all(self : Turns, i : Int32, who : Who) -> Work {
  let whom = self.whom
  match who {
    First(0) => self.over_said(i)
    First(so_many) => {
      let lot = whom.lot[i]
      let (over, so_far) = match self.over.lots.get(lot) {
        Some((over, so_far)) if so_far <= so_many => (over, so_far)
        _ => {
          let over = self.over_said(i)
          (over.fork(over.store.now.copy()), 0)
        }
      }
      let mut all = true
      for j in whom.alike[lot][so_far:so_many] {
        if !over.take_beside(self.piece(j, whom.all(j))) {
          all = false
        }
      }
      if all {
        self.over.lots[lot] = (over, so_many)
      } else {
        self.over.lots.remove(lot)
      }
      over
    }
    These(need) => {
      // Where a third has already done the same, of which this one is to know nothing, it is done once more without
      // the third.
      let there = Array::make(self.calls.length(), false)
      for j in need {
        there[j] = true
      }
      let found = []
      for j in need {
        found.push(self.piece(j, whom.among(j, there)))
      }
      let (over, so_far) = match self.over.listed {
        Some((over, inside)) if inside.length() <= found.length() &&
          inside.mapi((n, p) => physical_equal(p, found[n])).all(yes => yes) =>
          (over, inside.length())
        _ => (self.nobody(), 0)
      }
      let mut all = true
      for n in so_far..<found.length() {
        if whom.places.finds(i, need[n]) {
          for part in found[n].parts {
            over.take_over(part, [])
          }
        } else if !over.take_beside(found[n]) {
          all = false
        }
      }
      self.over.listed = if all { Some((over, found)) } else { None }
      over
    }
  }
}

///|
/// This one done, where only those are there to be found. One that is said to come after it finds what it does.
async fn Turns::piece(self : Turns, i : Int32, who : Who) -> Piece {
  let whole = match (who, self.whom.all(i)) {
    (First(some), First(all)) => some == all
    (These(some), These(all)) => some.length() == all.length()
    _ => false
  }
  if whole && self.whole[i] is Some(one) {
    return one
  }
  let name = match who {
    _ if whole => ""
    First(so_many) => "\{i}:\{so_many}"
    These(all) => "\{i} \{all.map(j => "\{j}").join(",")}"
  }
  if !whole && self.done.get(name) is Some(one) {
    return one
  }
  let was = self.was
  let over = self.over_all(i, who)
  let others = self.whom.so_many(i, who)
  if whole && others > 0 {
    self.ahead(i, over)
  }
  let on = over.fork(over.store.now.copy())
  let call = self.calls[i]
  let one = on.go_through(call, others > 0)
  over.same_moment(on)
  was.same_moment(on)
  was.swept.append(on.swept)
  if one.err is Some(error) {
    let error = if error is Broken(_) {
      try {
        on.nothing_points_at_removed()
        error
      } catch {
        @run.Stop::Refused(plan, at~, about~) =>
          @run.Stop::Refused(plan, at~, about~)
        error => raise error
      }
    } else {
      error
    }
    self.stopped = true
    raise error
  }
  if self.mays[i].lost {
    raise @run.Stop::Broken(
      "NOT-FORESEEN \{call.step.name}: it could not be looked through, and has been done all the same",
    )
  }
  if others > 0 {
    was.run.engine.note("after \{others} others: \{call.step.name}")
  }
  self.as_foreseen(one, self.mays[i], on.made)
  if whole {
    self.whole[i] = Some(one)
  } else {
    self.done[name] = one
  }
  one
}

///|
/// What a turn needs may hang on what those before it write, and could not be told when the layer began. By now
/// they are done: so it is held and read for all turns of the rule, at once and not for each when it comes to it.
/// Whatever comes before one of them comes before all, but for the others of the rule itself. `over`: the rows with
/// all these done.
///
/// Those of one place come one after the other as well, and it is told of each as if none of them had been done
/// yet. Where one changes what the next goes by, that is held and read when its turn comes, as it cannot be known
/// any sooner; and what was held for it before is held in vain.
async fn Turns::ahead(self : Turns, i : Int32, over : Work) -> Unit {
  let name = self.calls[i].step.name
  guard !self.ready.contains(name) &&
    (
      self.was.cut_short ||
      !self.mays[i].any_asks.is_empty() ||
      self.was.regroups(self.calls[i].step)
    ) else {
    return
  }
  self.ready[name] = ()
  over.turns_ahead(self.calls.filter(call => call.step.name == name))
}

///|
/// Whether the rule writes something by which it is told what a row counts for. Which rows these are is looked for by
/// what it writes, and that may go by what others have written.
fn Work::regroups(self : Work, step : @plan.StepPlan) -> Bool {
  let groups = self.facts().groups
  let is_one = (column : String) => groups.contains((step.entity, column))
  step.arms
  .iter()
  .any(arm => {
    arm.then is Apply(effects) &&
    effects
    .iter()
    .any(effect => {
      match effect {
        Set(cell) | SetIfGiven(cell) => is_one(cell.column)
        Rewrite(columns) => columns.iter().any(is_one)
        _ => false
      }
    })
  })
}

///|
/// Holds and reads what these turns of one rule need, for all of them at once. What cannot be told of one is told
/// when it comes to it.
async fn Work::turns_ahead(self : Work, calls : Array[Call]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let from = calls.map(call => (call.event.node, call.event.stand(self)))
  let rule = calls[0].step.name
  // What is foretold of these alone is not to be taken for all that comes in this layer.
  let apart = {
    ..self,
    coming: [],
    coming_as: Map([]),
    coming_with: ByValue::new(),
    coming_by: Map([]),
    makers: Map([]),
    turning: Map([]),
    turning_as: ByValue::new(),
  }
  let starts : Map[Int32, Unit] = Map([])
  for one in from {
    starts[one.0] = ()
  }
  for _ in 0..<most_rounds {
    let wanted = apart.ask(() => {
      apart.quietly(() => {
        let stands = apart.foreseen(from, rule~)
        let wanted = @hold.Wanted::new()
        for n, node in self.root.nodes {
          guard stands[n] is [_, ..] else { continue }
          if starts.contains(n) {
            wanted.also(apart.collect(_ => stands[n], hint=true, only=n, rule~))
          } else if node.from is Some(by) && starts.contains(by.node) {
            // What it does to a row takes no more than this before the next layer begins.
            wanted.also(
              apart.collect(_ => stands[n], hint=true, only=n, now_only=true),
            )
          }
        }
        if !self.store.lacks.is_empty() {
          raise @eval.Short::NotRead(Host, [])
        }
        wanted
      })
    })
    guard wanted.weight() > 0 else { break }
    self.hold_late(wanted)
    guard self.dry is None else { break }
  }
  let places = @order.Places::none(calls.length())
  let line = places.line()
  let mays = self.foresee(self, calls, places, line, May::new())
  self.mays_ahead(calls, mays, line, calls.map(_ => []))
}

///|
/// Reads and draws what it takes to do what they may do: for the new rows, for what others are made to point at,
/// and for what is taken from the rows below. `line`: the order in which they are done. `as_first`: the rows each
/// would make if it were the first.
async fn Work::mays_ahead(
  self : Work,
  calls : Array[Call],
  mays : Array[May],
  line : Array[Int32],
  as_first : Array[Array[(String, @plan.Cells)]],
) -> Unit {
  let coming : Map[@plan.RowKey, Unit] = Map([])
  for may in mays {
    for one in may.came {
      coming[one.row] = ()
    }
  }
  let known = mays.map(may => {
    may.came.map(one => (one.row.entity, names_of(one.cells)))
  })
  let ahead = all_to_come(known, as_first, line)
  self.births_ahead(ahead, coming~)
  let into = self.pointed_at_ahead(calls, mays)
  for at, _ in self.lines_behind(ahead) {
    into[at] = ()
  }
  for at, _ in self.lines_begun_anew(mays) {
    into[at] = ()
  }
  self.lines_ahead(self.lines_of(mays, coming, into))
}

///|
/// Of those of which nothing says who is first, each might have been that one: so it is told of it what it
/// does by itself, and not what the others have left for it to do. `born`: all rows that are made in this
/// layer. And what it does by itself is handed over as well.
async fn Turns::by_itself(
  self : Turns,
  i : Int32,
  one : Piece,
  born : Map[@plan.RowKey, Unit],
) -> (Piece, Piece) {
  guard self.whom.finds_unsaid(i) &&
    (
      one.call.step.host is Each(_) ||
      one.parts
      .iter()
      .any(part => {
        part.ops.is_empty() ||
        !part.turn.still.is_empty() ||
        (part.host is Some(row) && self.was.is_of_layer(row, part))
      })
    ) else {
    return (one, one)
  }
  self.stopped = false
  let alone = Some(self.piece(i, self.whom.said(i))) catch {
    // Then it could not have been the first.
    error => if self.stopped { None } else { raise error }
  }
  guard alone is Some(alone) else { return (one, one) }
  let parts = one.parts.map(part => {
    match alone.parts.iter().find_first(a => a.call.row == part.call.row) {
      Some(first) => part.as_the_first(first, born)
      None => part
    }
  })
  // One that found the row no more in its set has nothing to show for it, and might have been the first.
  for first in alone.parts {
    if !parts.iter().any(p => p.call.row == first.call.row) {
      parts.push({ ..first, ops: [], work: { ..first.work, met: true, }, })
    }
  }
  ({ ..one, parts, }, alone)
}

///|
/// Whether the row was made in this layer, and by another.
fn Work::is_of_layer(self : Work, row : @plan.RowKey, by : Ran) -> Bool {
  by.work.made.get(row) is Some(made) &&
  made.layer == self.layer &&
  !by.ops.iter().any(op => op is In(key, _, _, _) && key == row)
}

///|
/// The rows it makes.
fn Ran::births(self : Ran) -> Array[@plan.RowKey] {
  let out = []
  for op in self.ops {
    if op is In(key, _, _, _) {
      out.push(key)
    }
  }
  out
}

///|
/// What it is on record for is what it does as the first, and what it has done where it was not the first.
/// A row that is made for a key or along with a state has the same id whoever makes it, so whoever would have
/// made it is on record for it; any other it would have made is not there.
fn Ran::as_the_first(
  self : Ran,
  first : Ran,
  born : Map[@plan.RowKey, Unit],
) -> Ran {
  let made = first.births()
  let origins : Map[@plan.RowKey, @land.Origins] = Map([])
  for key, by in first.origins {
    if !made.contains(key) || born.contains(key) {
      origins[key] = by
    }
  }
  for key, by in self.origins {
    origins[key] = match origins.get(key) {
      Some(first) => by_both(first, by)
      None => by
    }
  }
  { ..self, origins, }
}

///|
/// By whoever is among the one or the other.
fn by_both(one : @land.Origins, other : @land.Origins) -> @land.Origins {
  let both = (a : Array[@land.Origin], b : Array[@land.Origin]) => {
    [..a, ..b.filter(by => !a.contains(by))]
  }
  let cells = one.cells.copy()
  for column, by in other.cells {
    cells[column] = both(cells.get(column).unwrap_or([]), by)
  }
  { row: both(one.row, other.row), cells, }
}

///|
/// Whether it has found a row that was made in this layer, and gone on from there.
fn Turns::went_on(self : Turns, one : Piece?) -> Bool {
  one is Some(one) &&
  one.parts
  .iter()
  .any(part => {
    !part.ops.is_empty() &&
    part.host is Some(row) &&
    self.was.is_of_layer(row, part)
  })
}

///|
/// Of several that would all make one row, the first has made it, and the others have found it and gone on from
/// there. In the place of one of those this one would have done so, too: that is on record as well. What it does
/// whether it is the first or not is its own. `firsts`: what each does as the first. `went_on`: see there.
async fn Turns::as_the_second(
  self : Turns,
  i : Int32,
  one : Piece,
  ran : Array[Piece?],
  firsts : Array[Piece?],
  went_on : Array[Bool],
) -> Piece {
  let whom = self.whom
  let beside = whom.all_beside(i)
  guard beside.iter().find_first(j => j != i && went_on[j]) is Some(other) &&
    firsts[i] is Some(first) else {
    return one
  }
  let second = if whom.finds_unsaid(i) {
    one
  } else {
    self.stopped = false
    let over = Some(self.over_with(i, other)) catch {
      error => if self.stopped { None } else { raise error }
    }
    guard over is Some(over) else { return one }
    let second = over
      .fork(over.store.now.copy())
      .go_through(self.calls[i], true)
    guard second.err is None else { return one }
    second
  }
  let parts = one.parts.map(part => {
    guard second.parts.iter().find_first(s => s.call.row == part.call.row)
      is Some(then) else {
      return part
    }
    let origins = part.origins.copy()
    let say = (key : @plan.RowKey, by : @land.Origins) => {
      origins[key] = match origins.get(key) {
        Some(mine) => by_both(mine, by)
        None => by
      }
    }
    let made = part.births()
    for key, by in then.origins {
      if made.contains(key) {
        say(key, by)
      }
    }
    let mine = only_as_the_second(then, first)
    guard mine is [_, ..] else { return { ..part, origins, } }
    for j in beside {
      guard j != i &&
        went_on[j] &&
        ran[j] is Some(other) &&
        firsts[j] is Some(its_first) else {
        continue
      }
      for its in other.parts {
        guard its.host == then.host else { continue }
        // The first Slip of the one stands for the first Slip of the other.
        let left = only_as_the_second(its, its_first)
        for key in mine {
          guard left.search_by(k => k.entity == key.entity) is Some(at) &&
            then.origins.get(key) is Some(by) else {
            continue
          }
          say(left.remove(at), by)
        }
      }
    }
    { ..part, origins, }
  })
  { ..one, parts, }
}

///|
/// The rows it makes only where it is not the first.
fn only_as_the_second(then : Ran, first : Piece) -> Array[@plan.RowKey] {
  then
  .births()
  .filter(key => !first.parts.iter().any(part => part.births().contains(key)))
}

///|
/// The rows as the first finds them, with the other done as well, of which nothing is said. Each of these finds those of
/// them that come before it, as it does where it is really done.
async fn Turns::over_with(self : Turns, i : Int32, other : Int32) -> Work {
  let whom = self.whom
  if whom.even[i] {
    let over = self.over_said(i)
    let over = over.fork(over.store.now.copy())
    for part in self.piece(other, First(0)).parts {
      over.take_over(part, [])
    }
    return over
  }
  let there = Array::make(self.calls.length(), false)
  let all = whom.line.filter(j => {
    j != i && (whom.places.finds(i, j) || whom.places.finds(other, j))
  })
  all.push(other)
  for j in all {
    there[j] = true
  }
  let over = self.nobody()
  for j in all {
    for part in self.piece(j, whom.among(j, there)).parts {
      over.take_over(part, [])
    }
  }
  over
}

///|
/// A refusal of a rule, and where it is written: in which rule, and how far down in it.
priv struct No {
  plan : @plan.RefusalPlan
  at : String
  about : @run.About?
  rule : Int32
  part : Int32
}

///|
fn No::stop(self : No) -> @run.Stop {
  Refused(self.plan, at=self.at, about=self.about)
}

///|
/// Which of two is told where nothing says who is first: the one that is written first. Neither in what
/// order they are done here nor which id a row has makes a difference to that.
fn No::first(one : No?, other : No) -> No {
  match one {
    Some(one) if one.rule < other.rule ||
      (one.rule == other.rule && one.part <= other.part) => one
    _ => other
  }
}

///|
fn Work::no(
  self : Work,
  step : @plan.StepPlan,
  plan : @plan.RefusalPlan,
  at : String,
  about : @run.About?,
) -> No {
  let codes = []
  if step.host is Each({ missing: Some(missing), .. }) {
    codes.push(missing.code)
  }
  for one in step.branches() {
    match one.1 {
      Refuse(plan) => codes.push(plan.code)
      Apply(effects) =>
        for effect in effects {
          if effect is Moves(or_refuse=Some(plan), ..) {
            codes.push(plan.code)
          }
        }
      Skip(_) => ()
    }
  }
  if step.host is Each({ if_none: Some(plan), .. }) {
    codes.push(plan.code)
  }
  {
    plan,
    at,
    about,
    rule: self.run.engine.index.nth.get(step.name).unwrap_or(-1),
    // What is not written in the rule is about the row it starts from, or about what it gives a new one.
    part: codes.search(plan.code).unwrap_or(-1),
  }
}

///|
/// Whether the rows it writes are there, but for those it makes itself.
async fn Work::has_rows_of(self : Work, one : Ran) -> Bool {
  for op in one.ops {
    guard op is Up(key, _, _, _) else { continue }
    let there = match self.store.now.get(key) {
      Some(found) => found is Some(_)
      // One that was made here is not in the database: nobody looks for it there.
      None =>
        !one.work.made.contains(key) &&
        self.ask(() => self.store.get(key)) is Some(_)
    }
    guard there || one.ops.iter().any(o => o is In(k, _, _, _) && k == key) else {
      return false
    }
  }
  true
}

///|
/// A rule may make rows point at others, and those have to be there. Reads them for all rows of all rules at
/// once, as far as it can be told now which they are; the rest is read when its turn comes. Gives back the lines
/// that rows come into where a rule says of which group they are: the place of the column, and the group.
async fn Work::pointed_at_ahead(
  self : Work,
  calls : Array[Call],
  mays : Array[May],
) -> Map[(Int32, String), Unit] {
  let into : Map[(Int32, String), Unit] = Map([])
  let all : Array[(@plan.StepPlan, @plan.RowKey?, Eyes)] = []
  for i, call in calls {
    let step = call.step
    let leads = (column : String) => {
      self.leads_to(step.entity, column) is Some(_) ||
      self.run.engine.index.facts.groups.contains((step.entity, column))
    }
    guard step.arms
      .iter()
      .any(arm => {
        arm.then is Apply(effects) &&
        effects
        .iter()
        .any(effect => {
          match effect {
            Set(cell) | SetIfGiven(cell) => leads(cell.column)
            Rewrite(columns) => columns.iter().any(leads)
            _ => false
          }
        })
      }) else {
      continue
    }
    let stand = call.event.stand(self)
    let none = self.eyes(event=stand.event, was?=stand.was, rule=step.name)
    let hosts = if step.host is Each(_) {
      mays[i].each.map(may => may.host)
    } else {
      [mays[i].host]
    }
    for host in hosts {
      match host {
        Some(row) if !is_any(row.id) && !is_foretold(row.id) =>
          all.push((step, host, on(none, { row: Row(row), newborn: false, })))
        _ => all.push((step, None, none))
      }
    }
  }
  self.read_ahead(all, even_one=true, one => {
    let (step, host, eyes) = one
    let then : @plan.Cells = Map([])
    let look = (column : String, value : @plan.Value) => {
      then[column] = value
      if self.leads_to(step.entity, column) is Some(entity) &&
        value is Text(id) &&
        !is_foretold(id) {
        ignore(self.store.get({ entity, id, }))
      }
    }
    for arm in step.arms {
      let yes = match arm.if_ {
        Always | Otherwise => Some(true)
        When(cond) => Some(@eval.holds(cond, eyes))
        Judged(_, _, _, called=_) => None
      }
      if yes == Some(false) {
        continue
      }
      if arm.then is Apply(effects) {
        for effect in effects {
          match effect {
            Set(cell) => look(cell.column, @eval.value(cell.value, eyes))
            SetIfGiven(cell) =>
              if @eval.value(cell.value, eyes) is One(m) &&
                m.get("to") is Some(value) {
                look(cell.column, value)
              }
            Rewrite(columns) =>
              for one in self.versions {
                if Some(one.row) == host {
                  for column in columns {
                    look(column, one.cells.get(column).unwrap_or(Null))
                  }
                }
              }
            _ => ()
          }
        }
        if host is Some(row) && self.store.get(row) is Some(was) {
          self.comes_into(row.entity, was.cells, then, into)
        }
        then.clear()
      }
      if yes == Some(true) {
        break
      }
    }
  })
  into
}

///|
/// The lines a row comes into when these columns of it are written.
fn Work::comes_into(
  self : Work,
  entity : String,
  was : @plan.Cells,
  then : @plan.Cells,
  into : Map[(Int32, String), Unit],
) -> Unit raise @eval.Short {
  let now = was.copy()
  for column, value in then {
    now[column] = value
  }
  for place, d in self.program().derived {
    guard d.source == entity &&
      !(d.formula is Lookup(_)) &&
      d.by.columns().iter().any(c => then.contains(c)) &&
      self.store.group_in(d, now) is Some(of) &&
      self.store.group_in(d, was) != Some(of) &&
      !is_foretold(of) else {
      continue
    }
    let there = self.store
      .hosts_in(d, of)
      .iter()
      .any(id => self.store.get({ entity: d.entity, id, }) is Some(_))
    if !there {
      for at, _ in self.lines_begun(d, now) {
        into[at] = ()
      }
    } else if d.formula is (Latest(..) | Earliest(..)) {
      into[(place, of)] = ()
    }
  }
}

///|
/// The entity this column refers to.
fn Work::leads_to(self : Work, entity : String, column : String) -> String? {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(column) is Some(column) else {
    return None
  }
  column.ty.points_to()
}

///|
/// Does them all, and gives them back in the order in which they are put together.
async fn Work::in_order(
  self : Work,
  was : Work,
  calls : Array[Call],
  start : Touched,
  first : Bool,
) -> Array[Ran] {
  let n = calls.length()
  guard n > 0 else { return [] }
  let places = @order.Places::of(calls.map(call => call.said))
  let line = places.line()
  let handed = if first { self.handed(calls[0].step) } else { May::new() }
  let mays = self.foresee(was, calls, places, line, handed)
  if self.run.engine.overlooks is Some(rule) {
    for i, call in calls {
      if call.step.name == rule {
        mays[i] = May::new()
      }
    }
  }
  // Those that have to find what each other has done, though it does not matter who is first.
  let whom = Whom::of(
    places,
    self.run.engine.table.lots(self, calls.map(c => c.step.name), mays),
  )
  if self.run.engine.env.in_test {
    self.judge_once_more(calls, mays, handed, whom)
  }
  self.mays_ahead(calls, mays, line, was.as_if_first(calls))
  let by_cause : Map[(String, @plan.RowKey?), Array[Int32]] = Map([])
  for i, call in calls {
    by_cause.get_or_init((call.step.name, call.event.row), () => []).push(i)
  }
  let turns : Turns = {
    was: self,
    start,
    calls,
    mays,
    whom,
    whole: Array::make(n, None),
    done: Map([]),
    over: {
      places: (self.fork(start.copy()), 0),
      strands: Map([]),
      lots: Map([]),
      listed: None,
    },
    foreseen: Map([]),
    by_cause,
    ready: Map([]),
    stopped: false,
  }
  let ran : Array[Piece?] = Array::make(n, None)
  // Where several refuse of which nothing says who is first, all are asked, and not only whichever is done
  // first here. What is said to come after one that refuses is not done. One that only happens to be done after it
  // might have been the first: it is asked as if the other were not there, and nothing of it is kept.
  let halted = Halted::new(whom)
  let mut no : No? = None
  for i in line {
    let left = halted.left(i)
    let alone = left is Some(_)
    if alone {
      halted.put(i)
      if halted.waited_for(i) {
        continue
      }
    }
    let one = Some(turns.piece(i, left.unwrap_or(whom.all(i)))) catch {
      @run.Stop::Refused(plan, at~, about~) => {
        halted.put(i)
        no = Some(No::first(no, self.no(calls[i].step, plan, at, about)))
        None
      }
      error => raise error
    }
    if !alone {
      ran[i] = one
    }
  }
  if no is Some(no) {
    raise no.stop()
  }
  let born : Map[@plan.RowKey, Unit] = Map([])
  for one in ran {
    guard one is Some(one) else { continue }
    for part in one.parts {
      for key in part.births() {
        born[key] = ()
      }
    }
  }
  let firsts : Array[Piece?] = Array::make(n, None)
  for i in line {
    if ran[i] is Some(one) {
      let (told, first) = turns.by_itself(i, one, born)
      ran[i] = Some(told)
      firsts[i] = Some(first)
    }
  }
  let went_on = ran.map(one => turns.went_on(one))
  for i in line {
    if ran[i] is Some(one) {
      ran[i] = Some(turns.as_the_second(i, one, ran, firsts, went_on))
    }
  }
  let out = []
  for i in line {
    guard ran[i] is Some(one) else { continue }
    for part in one.parts {
      if part.work.met {
        self.run.engine.note("reached already: \{part.call.step.name}")
      }
      out.push(part)
    }
  }
  out
}

///|
/// In a test, and only there: every two are looked at once more, with the rows there are, by the same that the check at
/// the start goes by (`@order.between`). Where they meet and nothing says which is first, it has to have asked for it; and
/// those that have to find what each other has done have to be the very ones that the table tells. So whatever it leaves
/// out comes to light in every test that does it, whether or not it makes a difference this time.
fn Work::judge_once_more(
  self : Work,
  calls : Array[Call],
  mays : Array[May],
  handed : May,
  whom : Whom,
) -> Unit raise @run.Stop {
  let notes = !self.once_more()
  if handed.does.length() > 0 {
    for i, may in mays {
      let hits = @order.meets_handed(self, handed, may)
      if hits is [_, ..] {
        raise self.needs_order(
          calls[i].step.name,
          @order.WHAT_IS_HANDED_OVER,
          hits,
        )
      }
    }
  }
  for i, may in mays {
    if !(calls[i].step.host is Each({ order: By(_), .. })) {
      if notes {
        self.note_old_rows(calls[i], may)
      }
      // Of a set of which one row is taken there is no second to meet it.
      guard !(calls[i].step.host is Each({ take: Some(1), .. })) else {
        continue
      }
      let hits = @order.rows_clash(self, may)
      if hits is [_, ..] {
        raise self.needs_order(calls[i].step.name, calls[i].step.name, hits)
      }
    }
  }
  if notes {
    self.note_turns(calls, mays)
  }
  let rules = calls.map(c => self.held_against(c))
  for i in 0..<calls.length() {
    for j in (i + 1)..<calls.length() {
      guard whom.places.unsaid(i, j) else { continue }
      let (hits, together) = @order.between(
        self,
        rules[i],
        rules[j],
        mays[i],
        mays[j],
      )
      if hits is [_, ..] {
        raise self.needs_order(calls[i].step.name, calls[j].step.name, hits)
      }
      guard together == whom.beside(i, j) else {
        raise @run.Stop::Broken(
          "NOT-IN-THE-TABLE \{calls[i].step.name} ; \{calls[j].step.name}: the later one \{if together { "has" } else { "need not have" }} to find what the earlier one has done, and the table tells otherwise",
        )
      }
      if !together && notes {
        self.note_old(calls[i], mays[i], calls[j], mays[j])
      }
    }
  }
}

///|
/// These two meet, and nothing says which is first. The check at the start has told of them, or it is wrong.
fn Work::needs_order(
  self : Work,
  a : String,
  b : String,
  hits : Array[Place],
) -> @run.Stop {
  let text = "\{a} ; \{if a == b { "itself" } else { b }} meet in \{hits.map(p => p.text()).join(", ")}, and nothing says which of them is first"
  if self.run.engine.table.asks_of(a, b) {
    Broken("NEEDS-ORDER \{text}")
  } else {
    Broken("NOT-ASKED-AT-THE-START \{text}")
  }
}

///|
/// What it has asked and written is among what was foreseen, or what was told before it began says
/// nothing: two could have met without anybody having been asked for an order. That is an error of the
/// kernel, and in service as in a test nothing of the dispatch is done then. `there`: the new rows it could
/// find.
fn Turns::as_foreseen(
  self : Turns,
  one : Piece,
  may : May,
  there : Shared[@plan.RowKey, Made],
) -> Unit raise @run.Stop {
  let was = self.was
  let name = one.call.step.name
  let not_foreseen = (does : String, at : Place) => {
    was.run.memory.unforeseen = Some(name)
    @run.Stop::Broken("NOT-FORESEEN \{name} \{does} \{at.text()}")
  }
  // A key or a number may be one of those that point at a new row, and go by its name then.
  let others : Map[Place, Array[Place]] = Map([])
  for part in one.parts {
    for op in part.ops {
      if op is In(key, _, _, _) {
        self.names_of_new(key, part.work.made, may, others)
      }
    }
  }
  for part in one.parts {
    for row, it in part.work.ledger.stands_for {
      self.names_of_stand(row, it.1, part.work.made, others)
    }
  }
  // Under which names it was foreseen: a row that is made in this layer has one of its own only now.
  let names = (at : Place, made : Shared[@plan.RowKey, Made]) => {
    match at {
      There(row) =>
        match self.new_row(row, made) {
          Some(rows) => rows.map(r => Place::There(r))
          None => [at, ..others.get(at).unwrap_or([])]
        }
      Cell(row, column) =>
        match self.new_row(row, made) {
          Some(rows) => rows.map(r => Place::Cell(r, column))
          None =>
            [
              at,
              ..others
              .get(There(row))
              .unwrap_or([])
              .filter_map(x => {
                if x is There(r) {
                  Some(Place::Cell(r, column))
                } else {
                  None
                }
              }),
            ]
        }
      Key(_, _, _) | Next(_, _, _) => [at, ..others.get(at).unwrap_or([])]
    }
  }
  for part in one.parts {
    let made = part.work.made
    for op in part.ops {
      if op is In(key, _, _, _) && names(There(key), made) is [] {
        raise not_foreseen("makes", There(key))
      }
    }
    for at, _ in part.turn.seen {
      if !was.steady(at) &&
        !part.turn.from_only.contains(at) &&
        !names(at, made).iter().any(x => may.asked(was, x)) {
        raise not_foreseen("asks for", at)
      }
    }
    for at, _ in part.turn.wrote {
      if !part.turn.still.contains(at) &&
        !names(at, made).iter().any(x => may.done(was, x) is [_, ..]) {
        raise not_foreseen("writes", at)
      }
    }
  }
  for at, _ in one.aside {
    if !was.steady(at) && !names(at, there).iter().any(x => may.asked(was, x)) {
      raise not_foreseen("asks for", at)
    }
  }
}

///|
/// Under which names a row that stands for others was foreseen, and its key, where that points at rows which are
/// made in this layer.
fn Turns::names_of_stand(
  self : Turns,
  row : @plan.RowKey,
  key : @plan.Cells,
  made : Shared[@plan.RowKey, Made],
  into : Map[Place, Array[Place]],
) -> Unit {
  let program = self.was.program()
  guard program.entity(row.entity) is Some(entity) &&
    entity.projects is Some(d) &&
    program.key_of_group(d) is Some(nth) &&
    program.limits_of(row.entity) is Some(limits) else {
    return
  }
  let mut all : Array[@plan.Cells] = [key]
  for column, value in key {
    guard value is Text(id) &&
      entity.column(column) is Some(plan) &&
      plan.ty.points_to() is Some(to) &&
      self.new_row({ entity: to, id, }, made) is Some(names) else {
      continue
    }
    all = all
      .map(cells => {
        names.map(one => {
          let cells = cells.copy()
          cells[column] = Text(one.id)
          cells
        })
      })
      .flatten()
  }
  guard @names.key_lock(row.entity, nth, limits.keys[nth], key) is Some(now) else {
    return
  }
  for cells in all {
    guard @names.key_lock(row.entity, nth, limits.keys[nth], cells)
      is Some(name) &&
      name != now else {
      continue
    }
    into
    .get_or_init(There(row), () => [])
    .push(There({ entity: row.entity, id: id_of_group(name), }))
    into
    .get_or_init(Key(row.entity, nth, now), () => [])
    .push(Key(row.entity, nth, name))
  }
}

///|
/// Under which names the keys and the numbers of this new row were foreseen.
fn Turns::names_of_new(
  self : Turns,
  row : @plan.RowKey,
  made : Shared[@plan.RowKey, Made],
  may : May,
  into : Map[Place, Array[Place]],
) -> Unit {
  guard self.new_row(row, made) is Some(rows) &&
    made.get(row) is Some(one) &&
    self.was.program().limits_of(row.entity) is Some(limits) else {
    return
  }
  let entity = row.entity
  for came in may.came {
    guard rows.contains(came.row) else { continue }
    for i, plan in limits.keys {
      guard @names.key_lock(entity, i, plan, one.birth) is Some(name) else {
        continue
      }
      for at in came.keys {
        if at is Key(_, j, _) && i == j {
          into.get_or_init(Key(entity, i, name), () => []).push(at)
        }
      }
    }
    for sequence in limits.sequences {
      let (column, group) = sequence
      into
      .get_or_init(
        Next(entity, column, @order.group_of(self.was, group, one.birth)),
        () => [],
      )
      .push(
        Next(
          entity,
          column,
          @order.group_of(self.was, group, names_of(came.cells)),
        ),
      )
    }
  }
}

///|
/// The rows it was foreseen as: those made by the same rule for the same cause, of which nothing that is
/// known is otherwise. None where it was not made in this layer.
fn Turns::new_row(
  self : Turns,
  row : @plan.RowKey,
  made : Shared[@plan.RowKey, Made],
) -> Array[@plan.RowKey]? {
  guard made.get(row) is Some(one) && one.layer == self.was.layer else {
    return None
  }
  if self.foreseen.get(row) is Some(rows) {
    return Some(rows)
  }
  let rows = []
  // It may point at another that is made in this layer as well: that one was foreseen by its own name.
  let is_it = (column : String, foreseen : @plan.Value) => {
    guard one.birth.get(column) is Some(value) && value != foreseen else {
      return one.birth.contains(column)
    }
    value is Text(id) &&
    foreseen is Text(name) &&
    self.was.program().entity(row.entity) is Some(plan) &&
    plan.column(column) is Some(plan) &&
    plan.ty.points_to() is Some(entity) &&
    self.new_row({ entity, id, }, made) is Some(names) &&
    names.contains({ entity, id: name, })
  }
  if one.call is Some(call) &&
    self.by_cause.get((call.step.name, call.event.row)) is Some(all) &&
    all.iter().find_first(i => self.calls[i].same(call)) is Some(i) {
    for came in self.mays[i].came {
      if came.row.entity == row.entity &&
        came.cells.iter().all(c => is_it(c.0, c.1.names())) {
        rows.push(came.row)
      }
    }
  }
  self.foreseen[row] = rows
  Some(rows)
}

///|
/// One goes by what the other may change in the same layer, and nothing says who is first: it goes by
/// what was. That is what a layer means, and it is told all the same.
fn Work::note_old(self : Work, a : Call, x : May, b : Call, y : May) -> Unit {
  for one in [(a, x, b, y), (b, y, a, x)] {
    let (reader, r, writer, w) = one
    for at, _ in r.asks {
      if w.done(self, at).iter().any(d => d.act.changes()) {
        self.note_read(reader, at, writer)
      }
    }
  }
}

///|
/// The same of the rows of one set, where nothing says which of them is first.
fn Work::note_old_rows(self : Work, call : Call, may : May) -> Unit {
  guard may.each.length() > 1 else { return }
  // Which row does something there; -1 where several do.
  let by : Map[Place, Int32] = Map([])
  for i, one in may.each {
    for at, all in one.does {
      if all.iter().any(d => d.act.changes()) {
        by[at] = if by.contains(at) { -1 } else { i }
      }
    }
  }
  // Which place one of the two is at may be more than can be told.
  let vague = by.keys().filter(at => at.any()).collect()
  for i, one in may.each {
    for at, _ in one.asks {
      let who = if at.any() { by.keys().collect() } else { [at, ..vague] }
      if who
        .iter()
        .any(x => {
          @order.may_be_one(self, x, at) && by.get(x) is Some(j) && j != i
        }) {
        self.note_read(call, at, call)
      }
    }
  }
}

///|
/// Whose turn is first among several is told when the layer begins. Where somebody of the layer changes
/// what that goes by, also one who comes before all of them, they are lined up by what was.
fn Work::note_turns(
  self : Work,
  calls : Array[Call],
  mays : Array[May],
) -> Unit {
  for i, may in mays {
    for at, _ in may.turns {
      for j, other in mays {
        if i != j && other.done(self, at).iter().any(d => d.act.changes()) {
          self.run.engine.note(
            "goes in turn by what was: \{calls[i].step.name} reads \{at.what()}, which \{calls[j].step.name} changes",
          )
        }
      }
    }
  }
}

///|
fn Place::what(self : Place) -> String {
  match self {
    Cell(row, column) => "\{row.entity}.\{column}"
    There(row) => row.entity
    Key(entity, _, _) => "a key of \{entity}"
    Next(entity, column, _) => "the next \{entity}.\{column}"
  }
}

///|
fn Work::note_read(
  self : Work,
  reader : Call,
  at : Place,
  writer : Call,
) -> Unit {
  guard !(at is Next(_, _, _)) else { return }
  self.run.engine.note(
    "goes by what was: \{reader.step.name} reads \{at.what()}, which \{writer.step.name} changes",
  )
}
