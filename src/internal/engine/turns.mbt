// Who sees whom within a layer. Each finds the rows as the layer has found them, and what those have
// done that are said to be before it. Two of which nothing says who is first find nothing of each
// other; and where that would make a difference, told from what the rules may do and not from what
// they have done, the layer is not begun at all.

///|
/// Looks at all of them before any is done. `before`: for each, those said to come before it. `line`:
/// an order in which each comes after those.
async fn Work::foresee(
  self : Work,
  was : Work,
  calls : Array[Call],
  before : Array[Array[Int32]],
  line : Array[Int32],
  handed : May,
) -> Array[May] {
  ignore(self)
  let n = calls.length()
  let place = Array::make(n, 0)
  for at, i in line {
    place[i] = at
  }
  let mut mays : Array[May] = Array::makei(n, _ => May::new())
  let stands = []
  for call in calls {
    stands.push(call.event.stand(was))
  }
  let after = Array::make(n, 0)
  // One bit for each two of them: with thousands there are millions of these.
  let earlier = Pairs::new(n)
  for i, all in before {
    for j in all {
      after[j] += 1
      earlier.put(i, j)
    }
  }
  // What one may change tells what is known of the rows of another, and the less is known, the more
  // there is that it may change: so it is gone through until there is nothing more.
  let mut last : Much? = None
  // What those about the same row may write, for each. It is kept once it has been told: whether they
  // are about the same row may hang on that itself, and what is not known does not come to be known.
  let kept : Array[Map[(String, String), Unit]] = Array::makei(n, _ => Map([]))
  for pass = 0; pass < most_passes; {
    let mut unread = false
    // Who may write which column. A row that is removed is gone or has still what never changes, and gone it
    // moves nothing; that two are about one row is told by the row itself.
    let writers : Map[(String, String), Array[Int32]] = Map([])
    for i in line {
      for at, all in mays[i].does {
        if at is Cell(row, column) &&
          !self.steady(at) &&
          all.iter().any(d => !(d.act is Makes(_))) {
          let who = writers.get_or_init((row.entity, column), () => [])
          if who.last() != Some(i) {
            who.push(i)
          }
        }
      }
    }
    let next : Array[May] = Array::makei(n, _ => May::new())
    // Those about the same row, by the same rule or by the same key, of which nothing says who is
    // first: what one of them writes the other may find written.
    let alike : Map[String, Array[Int32]] = Map([])
    for i, may in mays {
      if may.about != "" {
        let name = if self.sure_of(calls[i].step) is Some(_) && may.makes_sure() {
          may.about
        } else {
          "\{calls[i].step.name} \{may.about}"
        }
        alike.get_or_init(name, () => []).push(i)
      }
    }
    let twin : Map[Int32, Array[Int32]] = Map([])
    for _, all in alike {
      for i in all {
        let beside = all.filter(j => !earlier.has(i, j) && !earlier.has(j, i))
        if beside.length() > 1 {
          twin[i] = beside
        }
      }
    }
    // What each of them may write into a column of a new row: whoever makes it, and those that find it.
    let into_new : Map[
      (Int32, @plan.RowKey, String),
      Array[(Int32, Array[Holding?])],
    ] = Map([])
    let given_to = (one : Coming, column : String) => {
      into_new.get_or_init((one.piece, one.row, column), () => {
        let out = []
        for j in writers.get((one.row.entity, column)).unwrap_or([]) {
          guard j == one.piece ||
            earlier.has(j, one.piece) ||
            (twin.get(j) is Some(all) && all.contains(one.piece)) else {
            continue
          }
          let values = mays[j].given(Cell(one.row, column))
          if values is [_, ..] {
            out.push((j, values))
          }
        }
        out
      })
    }
    let written : Map[(String, String), Unit] = Map([])
    let mut goes = false
    let tell = (into : Map[(String, String), Unit], may : May) => {
      let mut takes = false
      for at, all in may.does {
        match at {
          Cell(row, column) =>
            if all.iter().any(d => !(d.act is Makes(_))) {
              into[(row.entity, column)] = ()
            }
          There(_) => if all.iter().any(d => d.act is Goes) { takes = true }
          Key(_, _, _) | Next(_, _, _) => ()
        }
      }
      takes
    }
    for at, i in line {
      let keyed : Array[(Place, Taker)] = []
      let keys_of = (may : May) => {
        for at, all in may.does {
          guard at is Key(_, _, _) else { continue }
          for d in all {
            if d.act is Rekeys {
              keyed.push((at, d.takes_it()))
            }
          }
        }
      }
      for j in before[i] {
        keys_of(next[j])
      }
      if twin.get(i) is Some(all) {
        for j in all {
          keys_of(mays[j])
        }
      }
      let (loose, may_go) = if before[i].length() == at {
        (written.copy(), goes)
      } else {
        let loose = Map([])
        let mut may_go = false
        for j in before[i] {
          if tell(loose, next[j]) {
            may_go = true
          }
        }
        (loose, may_go)
      }
      if twin.get(i) is Some(all) {
        for j in all {
          ignore(tell(kept[i], mays[j]))
        }
      }
      for at, _ in kept[i] {
        loose[at] = ()
      }
      let shifting = Map([])
      if after[i] + 1 < n {
        for at, who in writers {
          if who.iter().any(j => j != i && !earlier.has(j, i)) {
            shifting[at] = ()
          }
        }
      }
      let coming = handed.came.copy()
      // Those it finds the rows of: whoever is said to be before it, and of those that do the same for
      // the same row whoever comes first.
      let found = before[i].copy()
      if twin.get(i) is Some(all) {
        for j in all {
          if place[j] < at && !earlier.has(i, j) {
            found.push(j)
          }
        }
      }
      for j in found {
        for one in next[j].came {
          coming.push({ ..one, said: true, })
        }
      }
      for j, may in mays {
        if j != i &&
          may.came is [_, ..] &&
          !earlier.has(i, j) &&
          !earlier.has(j, i) &&
          !(twin.get(i) is Some(all) && all.contains(j)) {
          coming.append(may.came)
        }
      }
      let lacks = Ref(false)
      let guess : Guess = {
        work: was,
        piece: i,
        call: calls[i],
        stand: stands[i],
        loose,
        turn: None,
        own: mays[i],
        shifting,
        goes: may_go,
        keyed,
        coming,
        later: (one, column) => {
          let out = []
          for x in given_to(one, column) {
            if x.0 != i && !earlier.has(x.0, i) {
              out.append(x.1)
            }
          }
          out
        },
        lacks,
      }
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
      if lacks.val {
        unread = true
      }
      if tell(written, next[i]) {
        goes = true
      }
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
    let now = measure(mays)
    if last == Some(now) {
      return mays
    }
    last = Some(now)
    continue pass + 1
  }
  raise @run.Stop::Broken(
    "\{calls.map(c => c.step.name).join(" ; ")}: it cannot be told what they may do",
  )
}

///|
/// Far more than there can be: each time through some column is one more of those that may change.
let most_passes : Int32 = 1000

///|
/// How much they may do. Each time it is gone through it can only become more, or be less certain which
/// row it is about and what is written; so where this is the same everything is.
fn measure(mays : Array[May]) -> Much {
  let writes : Map[(Int32, String, String), Unit] = Map([])
  let much : Much = {
    writes: 0,
    came: 0,
    cells: 0,
    places: 0,
    any: 0,
    told: 0,
    untold: 0,
  }
  for i, may in mays {
    for at, all in may.does {
      if at is Cell(row, column) && all.iter().any(d => !(d.act is Makes(_))) {
        writes[(i, row.entity, column)] = ()
      }
    }
    much.came += may.came.length()
    for one in may.came {
      much.cells += one.cells.length()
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
  much.writes = writes.length()
  much
}

///|
#derive(Eq)
priv struct Much {
  mut writes : Int32
  /// The rows that may be made, and what is known of them.
  mut came : Int32
  mut cells : Int32
  mut places : Int32
  mut any : Int32
  /// What is written into cells of new rows, and the cells of which it cannot be told.
  mut told : Int32
  mut untold : Int32
}

///|
/// Which of so many go with which: a bit for each two.
priv struct Pairs {
  wide : Int32
  bits : FixedArray[UInt64]
}

///|
fn Pairs::new(n : Int32) -> Pairs {
  let wide = n / 64 + 1
  { wide, bits: FixedArray::make(wide * n, 0UL), }
}

///|
fn Pairs::put(self : Pairs, i : Int32, j : Int32) -> Unit {
  let at = i * self.wide + j / 64
  self.bits[at] = self.bits[at] | (1UL << (j % 64))
}

///|
fn Pairs::has(self : Pairs, i : Int32, j : Int32) -> Bool {
  (self.bits[i * self.wide + j / 64] & (1UL << (j % 64))) != 0UL
}

///|
/// Each after those said to be before it, the others as they are listed.
fn lined_up(before : Array[Array[Int32]]) -> Array[Int32]? {
  let n = before.length()
  let out = []
  let done = Array::make(n, false)
  let left = before.map(b => b.length())
  let after : Array[Array[Int32]] = Array::makei(n, _ => [])
  for i, all in before {
    for j in all {
      after[j].push(i)
    }
  }
  // None before this one can be the next.
  let mut at = 0
  while out.length() < n {
    while at < n && (done[at] || left[at] > 0) {
      at += 1
    }
    guard at < n else { return None }
    let i = at
    done[i] = true
    out.push(i)
    for j in after[i] {
      left[j] -= 1
      if left[j] == 0 && j < at {
        at = j
      }
    }
  }
  Some(out)
}

///|
/// A layer being done.
priv struct Turns {
  was : Work
  start : Touched
  calls : Array[Call]
  mays : Array[May]
  /// Those said to be before it.
  before : Array[Array[Int32]]
  /// Those it does not matter of which is first, as long as the second finds what the first has done.
  beside : Array[Array[Int32]]
  place : Array[Int32]
  /// Whom each finds where all are there, in turn, and what it does then.
  needs : Array[Array[Int32]?]
  whole : Array[Piece?]
  /// Whether those it finds have each found all of these before them.
  chain : Array[Bool?]
  /// By which it is, and whom it has found, where some are left out.
  done : Map[String, Piece]
  /// The rows with these done already, for the next that finds the same.
  mut over : (Work, Array[Piece])?
  /// The new rows, each with those it was foreseen as.
  foreseen : Map[@plan.RowKey, Array[@plan.RowKey]]
  /// What these need is held and read, as far as it could be told once those before them were done.
  ready : Array[Bool]
  /// The last one that did not come to an end was stopped by what it does itself.
  mut stopped : Bool
}

///|
/// This one done, where only those `among` are there to be found; all, where none are named. One that
/// is said to come after it finds what it does. Where a third has already done the same, of which
/// that one is to know nothing, it is done once more without the third.
async fn Turns::piece(self : Turns, i : Int32, among : Array[Int32]?) -> Piece {
  let all = self.need(i)
  let need = match among {
    // Those said to be before it are there for it, whoever looks.
    Some(some) =>
      all.filter(j => some.contains(j) || self.before[i].contains(j))
    None => all
  }
  let whole = need.length() == all.length()
  if whole && self.whole[i] is Some(one) {
    return one
  }
  let name = if whole { "" } else { "\{i} \{need.map(j => "\{j}").join(",")}" }
  if !whole && self.done.get(name) is Some(one) {
    return one
  }
  let found = []
  let alike = whole && self.is_chain(i)
  for j in need {
    found.push(self.piece(j, if alike { None } else { Some(need) }))
  }
  let was = self.was
  let (over, inside) = match self.over {
    Some((over, inside)) if inside.length() <= found.length() &&
      inside.mapi((n, p) => physical_equal(p, found[n])).all(yes => yes) =>
      (over, inside.length())
    _ => (was.fork(self.start.copy()), 0)
  }
  let mut all_in = true
  for n in inside..<found.length() {
    for part in found[n].parts {
      // What one of which nothing is said has done to a row that is only there by those before it is
      // nothing to this one, which does not find that row.
      if !self.before[i].contains(need[n]) && !over.has_rows_of(part) {
        all_in = false
        continue
      }
      over.take_over(part, [])
    }
  }
  self.over = if all_in { Some((over, found)) } else { None }
  if whole && need is [_, ..] {
    self.ahead(i, need, over)
  }
  let on = over.fork(over.store.now.copy())
  let call = self.calls[i]
  let one = on.go_through(call, need is [_, ..])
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
  if need is [_, ..] {
    was.run.engine.note("after \{need.length()} others: \{call.step.name}")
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
/// they are done: so it is held and read for all turns of the rule that wait for nobody else, at once and not for
/// each when it comes to it. `over`: the rows with all these done.
///
/// Those of one place come one after the other as well, and it is told of each as if none of them had been done
/// yet. Where one changes what the next goes by, that is held and read when its turn comes, as it cannot be known
/// any sooner; and what was held for it before is held in vain.
async fn Turns::ahead(
  self : Turns,
  i : Int32,
  need : Array[Int32],
  over : Work,
) -> Unit {
  guard !self.ready[i] &&
    (self.was.cut_short || !self.mays[i].any_asks.is_empty()) else {
    return
  }
  let there : Map[Int32, Unit] = Map([])
  for j in need {
    there[j] = ()
  }
  let step = self.calls[i].step
  let all = []
  for j, call in self.calls {
    if !self.ready[j] &&
      call.step.name == step.name &&
      self.before[j]
      .iter()
      .all(k => there.contains(k) || of_one_place(self.calls[k], call)) {
      self.ready[j] = true
      all.push(call)
    }
  }
  over.turns_ahead(all)
}

///|
/// Whether they have the same place in the order, and only what has caused them tells which is first.
fn of_one_place(one : Call, other : Call) -> Bool {
  one.line is Some([(a, _), ..]) && other.line is Some([(b, _), ..]) && a == b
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
  let n = calls.length()
  let line = Array::makei(n, i => i)
  let mays = self.foresee(
    self,
    calls,
    Array::makei(n, _ => []),
    line,
    May::new(),
  )
  self.mays_ahead(calls, mays, line)
}

///|
/// Reads and draws what it takes to do what they may do: for the new rows, for what others are made to point at,
/// and for what is taken from the rows below. `line`: the order in which they are done.
async fn Work::mays_ahead(
  self : Work,
  calls : Array[Call],
  mays : Array[May],
  line : Array[Int32],
) -> Unit {
  let coming : Map[@plan.RowKey, Unit] = Map([])
  for may in mays {
    for one in may.came {
      coming[one.row] = ()
    }
  }
  let ahead = []
  for i in line {
    for one in mays[i].came {
      ahead.push((one.row.entity, names_of(one.cells)))
    }
  }
  self.births_ahead(ahead, coming~)
  let into = self.pointed_at_ahead(calls, mays)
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
  let before = self.before[i]
  guard self.need(i).iter().any(j => !before.contains(j)) &&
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
  let alone = Some(self.piece(i, Some([]))) catch {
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
/// Of several that would all make one row, the first has made it, and the others have found it and gone on from
/// there. In the place of one of those this one would have done so, too: that is on record as well. What it does
/// whether it is the first or not is its own. `firsts`: what each does as the first.
async fn Turns::as_the_second(
  self : Turns,
  i : Int32,
  one : Piece,
  ran : Array[Piece?],
  firsts : Array[Piece?],
) -> Piece {
  // Those that have found a row that was made in this layer, and gone on from there.
  let went_on = self.beside[i].filter(j => {
    ran[j] is Some(other) &&
    other.parts
    .iter()
    .any(part => {
      !part.ops.is_empty() &&
      part.host is Some(row) &&
      self.was.is_of_layer(row, part)
    })
  })
  guard went_on is [other, ..] && firsts[i] is Some(first) else { return one }
  let before = self.before[i]
  let second = if self.need(i).iter().any(j => !before.contains(j)) {
    one
  } else {
    let over = self.was.fork(self.start.copy())
    let there = before.copy()
    for j in self.before[other] {
      if !there.contains(j) && j != i {
        there.push(j)
      }
    }
    there.sort_by((a, b) => self.place[a].compare(self.place[b]))
    self.stopped = false
    // Each of these finds those of them that come before it, as it does where it is really done.
    there.push(other)
    for j in there {
      let found = Some(self.piece(j, Some(there))) catch {
        error => if self.stopped { None } else { raise error }
      }
      guard found is Some(found) else { return one }
      for part in found.parts {
        over.take_over(part, [])
      }
    }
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
    for j in went_on {
      guard ran[j] is Some(other) && firsts[j] is Some(its_first) else {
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
fn Turns::need(self : Turns, i : Int32) -> Array[Int32] {
  if self.needs[i] is Some(need) {
    return need
  }
  let need = self.before[i].copy()
  for j in self.beside[i] {
    if self.place[j] < self.place[i] {
      need.push(j)
    }
  }
  need.sort_by((a, b) => self.place[a].compare(self.place[b]))
  self.needs[i] = Some(need)
  need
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
/// Those it finds are done as they are done for everybody: none of them has found one that it does not.
fn Turns::is_chain(self : Turns, i : Int32) -> Bool {
  if self.chain[i] is Some(yes) {
    return yes
  }
  let need = self.need(i)
  let yes = match need.last() {
    None => true
    Some(k) => {
      let before = self.need(k)
      before.length() == need.length() - 1 &&
      before.iter().zip(need.iter()).all(x => x.0 == x.1) &&
      self.is_chain(k)
    }
  }
  self.chain[i] = Some(yes)
  yes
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
      self.run.engine.index.groups.contains((step.entity, column))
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
    if (if there {
        d.formula is (Latest(..) | Earliest(..))
      } else {
        self.begins_with_all(d)
      }) {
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
  let before : Array[Array[Int32]] = Array::makei(n, _ => [])
  let unsaid = []
  for i in 0..<n {
    for j in (i + 1)..<n {
      match calls[i].first(calls[j]) {
        Some(c) if c < 0 => before[j].push(i)
        Some(_) => before[i].push(j)
        None => unsaid.push((i, j))
      }
    }
  }
  guard lined_up(before) is Some(line) else {
    raise @run.Stop::Broken(
      "\{calls.map(c => c.step.name).join(" ; ")}: what is said of who is first goes round in a circle",
    )
  }
  guard n > 0 else { return [] }
  let handed = if first { self.handed(calls[0].step) } else { May::new() }
  let mays = self.foresee(was, calls, before, line, handed)
  if self.run.engine.overlooks is Some(rule) {
    for i, call in calls {
      if call.step.name == rule {
        mays[i] = May::new()
      }
    }
  }
  let name = (hits : Array[Place]) => hits.map(p => p.text()).join(", ")
  if handed.does.length() > 0 {
    for i, may in mays {
      let hits = self.meets_handed(handed, may)
      if hits is [_, ..] {
        raise @run.Stop::Broken(
          "NEEDS-ORDER \{calls[i].step.name} ; what the decision hands over meet in \{name(hits)}, and nothing says which of them is first",
        )
      }
    }
  }
  for i, may in mays {
    if !(calls[i].step.host is Each({ order: By(_), .. })) {
      if self.run.engine.env.in_test && !self.once_more() {
        self.note_old_rows(calls[i], may)
      }
      let hits = self.rows_clash(may)
      if hits is [_, ..] {
        raise @run.Stop::Broken(
          "NEEDS-ORDER \{calls[i].step.name} ; itself meet in \{name(hits)}, and nothing says which of them is first",
        )
      }
    }
  }
  if self.run.engine.env.in_test && !self.once_more() {
    self.note_turns(calls, mays)
  }
  // Those that have to find what each other has done, though it does not matter who is first.
  let beside : Array[Array[Int32]] = Array::makei(n, _ => [])
  for pair in unsaid {
    let (i, j) = pair
    let (hits, together) = self.between(calls[i], calls[j], mays[i], mays[j])
    if hits is [_, ..] {
      raise @run.Stop::Broken(
        "NEEDS-ORDER \{calls[i].step.name} ; \{calls[j].step.name} meet in \{name(hits)}, and nothing says which of them is first",
      )
    }
    if together {
      beside[i].push(j)
      beside[j].push(i)
    } else if self.run.engine.env.in_test && !self.once_more() {
      self.note_old(calls[i], mays[i], calls[j], mays[j])
    }
  }
  self.mays_ahead(calls, mays, line)
  let place = Array::make(n, 0)
  for at, i in line {
    place[i] = at
  }
  let turns : Turns = {
    was: self,
    start,
    calls,
    mays,
    before,
    beside,
    place,
    needs: Array::make(n, None),
    whole: Array::make(n, None),
    chain: Array::make(n, None),
    done: Map([]),
    over: None,
    foreseen: Map([]),
    ready: Array::make(n, false),
    stopped: false,
  }
  let ran : Array[Piece?] = Array::make(n, None)
  // Where several refuse of which nothing says who is first, all are asked, and not only whichever is done
  // first here. What finds the work of one that refuses is not done.
  let halted = Array::make(n, false)
  let mut no : No? = None
  for i in line {
    if turns.need(i).iter().any(j => halted[j]) {
      halted[i] = true
      continue
    }
    ran[i] = Some(turns.piece(i, None)) catch {
      @run.Stop::Refused(plan, at~, about~) => {
        halted[i] = true
        no = Some(No::first(no, self.no(calls[i].step, plan, at, about)))
        None
      }
      error => raise error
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
  for i in line {
    if ran[i] is Some(one) {
      ran[i] = Some(turns.as_the_second(i, one, ran, firsts))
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
        !names(at, made).iter().any(x => may.asked(x)) {
        raise not_foreseen("asks for", at)
      }
    }
    for at, _ in part.turn.wrote {
      if !part.turn.still.contains(at) &&
        !names(at, made).iter().any(x => may.done(x) is [_, ..]) {
        raise not_foreseen("writes", at)
      }
    }
  }
  for at, _ in one.aside {
    if !was.steady(at) && !names(at, there).iter().any(x => may.asked(x)) {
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
      .get_or_init(Next(entity, column, group_of(group, one.birth)), () => [])
      .push(Next(entity, column, group_of(group, names_of(came.cells))))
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
    self.calls.search_by(c => c.same(call)) is Some(i) {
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
      if w.done(at).iter().any(d => d.act.changes()) {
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
      if who.iter().any(x => x.like(at) && by.get(x) is Some(j) && j != i) {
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
        if i != j && other.done(at).iter().any(d => d.act.changes()) {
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
