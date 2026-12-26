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
  let n = calls.length()
  let mut mays : Array[May] = Array::makei(n, _ => May::new())
  let stands = []
  for call in calls {
    stands.push(call.event.stand(was))
  }
  let after = Array::make(n, 0)
  let earlier : Array[Map[Int32, Unit]] = before.map(all => {
    let out = Map([])
    for j in all {
      after[j] += 1
      out[j] = ()
    }
    out
  })
  // A new row may be the host of another that makes a row, and so on.
  let mut known = -1
  let mut wide = -1
  for pass = 0; pass < 6; pass = pass + 1 {
    let came = mays.fold(init=0, (s, m) => s + m.came.length())
    // Who may write which column.
    let writers : Map[(String, String), Array[Int32]] = Map([])
    for i in line {
      for at, all in mays[i].does {
        if at is Cell(row, column) && all.iter().any(d => !(d.act is Makes(_))) {
          let who = writers.get_or_init((row.entity, column), () => [])
          if who.last() != Some(i) {
            who.push(i)
          }
        }
      }
    }
    let mut width = 0
    for _, who in writers {
      width += who.length()
    }
    if pass > 1 && came == known && width == wide {
      break
    }
    known = came
    wide = width
    let next : Array[May] = Array::makei(n, _ => May::new())
    // Those about the same row, by the same rule or by the same key: what one of them writes the
    // other may find written.
    let alike : Map[String, Array[Int32]] = Map([])
    for i, may in mays {
      if may.about != "" {
        let name = if calls[i].step.host is At(OrBorn(key=_, _, rest=_)) {
          may.about
        } else {
          "\{calls[i].step.name} \{may.about}"
        }
        alike.get_or_init(name, () => []).push(i)
      }
    }
    let twin : Map[Int32, Array[Int32]] = Map([])
    for _, all in alike {
      if all.length() > 1 {
        for i in all {
          twin[i] = all
        }
      }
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
          Key(_, _, _) => ()
        }
      }
      takes
    }
    for at, i in line {
      let keyed = []
      let keys_of = (may : May) => {
        for at, all in may.does {
          if at is Key(_, _, _) {
            for d in all {
              if d.act is Rekeys {
                keyed.push((at, d.row))
              }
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
          ignore(tell(loose, mays[j]))
        }
      }
      let shifting = Map([])
      if after[i] + 1 < n {
        for at, who in writers {
          if who.iter().any(j => j != i && !earlier[j].contains(i)) {
            shifting[at] = ()
          }
        }
      }
      let coming = handed.came.copy()
      let place = Map([])
      for j in before[i] {
        place[j] = ()
        for one in next[j].came {
          coming.push({ ..one, said: true, })
        }
      }
      if known > 0 {
        for j, may in mays {
          if j != i &&
            may.came is [_, ..] &&
            !place.contains(j) &&
            !before[j].contains(i) {
            coming.append(may.came)
          }
        }
      }
      let guess : Guess = {
        work: was,
        piece: i,
        call: calls[i],
        stand: stands[i],
        loose,
        shifting,
        goes: may_go,
        keyed,
        coming,
      }
      next[i] = was.ask(() => {
        was.quietly(() => {
          guess.look() catch {
            NotRead(_, _) as error => raise error
            // What cannot be worked out here stops the rule itself, and that is told in its turn.
            Wrong(_) => { ..May::new(), lost: true, }
          }
        })
      })
      if tell(written, next[i]) {
        goes = true
      }
    }
    mays = next
  }
  ignore(self)
  mays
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
  while out.length() < n {
    guard left
      .mapi((i, l) => (i, l))
      .iter()
      .find_first(x => !done[x.0] && x.1 == 0)
      is Some((i, _)) else {
      return None
    }
    done[i] = true
    out.push(i)
    for j in after[i] {
      left[j] -= 1
    }
  }
  Some(out)
}

///|
/// A layer being done.
priv struct Turns {
  was : Work
  start : Map[@plan.RowKey, @plan.Stored?]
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
  let on = over.fork(over.store.now.copy())
  let call = self.calls[i]
  // Taken away by one that wanted the same: that is what was asked for.
  let gone = self.beside[i] is [_, ..] &&
    call.step.host is At(OwnRow | ById(_, missing=None)) &&
    self.mays[i].host is Some(row) &&
    on.ask(() => on.store.get(row)) is None
  let one = if gone {
    Piece::{ call, parts: [], aside: Map([]), err: None, }
  } else {
    on.go_through(call)
  }
  over.same_moment(on)
  was.same_moment(on)
  was.swept.append(on.swept)
  if one.err is Some(error) {
    raise error
  }
  if self.mays[i].lost {
    raise @run.Stop::Broken(
      "NOT-FORESEEN \{call.step.name}: it could not be looked through, and has been done all the same",
    )
  }
  if need is [_, ..] {
    was.run.engine.notes.val.push(
      "after \{need.length()} others: \{call.step.name}",
    )
  }
  was.as_foreseen(one, self.mays[i])
  if whole {
    self.whole[i] = Some(one)
  } else {
    self.done[name] = one
  }
  one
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
    if op is Up(key, _, _, _) &&
      self.ask(() => self.store.get(key)) is None &&
      !one.ops.iter().any(o => o is In(k, _, _, _) && k == key) {
      return false
    }
  }
  true
}

///|
/// Does them all, and gives them back in the order in which they are put together.
async fn Work::in_order(
  self : Work,
  was : Work,
  calls : Array[Call],
  start : Map[@plan.RowKey, @plan.Stored?],
  first : Bool,
) -> Array[Ran] {
  let n = calls.length()
  let notes = self.run.engine.notes.val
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
  let handed = if first && !self.made.is_empty() {
    self.handed(calls[0].step)
  } else {
    May::new()
  }
  let mays = self.foresee(was, calls, before, line, handed)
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
      let hits = self.rows_clash(may)
      if hits is [_, ..] {
        raise @run.Stop::Broken(
          "NEEDS-ORDER \{calls[i].step.name} ; itself meet in \{name(hits)}, and nothing says which of them is first",
        )
      }
    }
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
  }
  let ran : Array[Piece?] = Array::make(n, None)
  for i in line {
    ran[i] = Some(turns.piece(i, None))
  }
  let out = []
  for i in line {
    guard ran[i] is Some(one) else { continue }
    for part in one.parts {
      if part.work.met {
        notes.push("reached already: \{part.call.step.name}")
      }
      out.push(part)
    }
  }
  out
}

///|
/// What it has asked and written is among what was foreseen, or what was told before it began says
/// nothing. An error of the kernel.
fn Work::as_foreseen(
  self : Work,
  one : Piece,
  may : May,
) -> Unit raise @run.Stop {
  guard self.run.engine.env.in_test else { return }
  let known = (at : Place) => {
    match at {
      There(row) | Cell(row, _) =>
        !self.made.contains(row) &&
        self.peek(row) is Some(_) &&
        !self.steady(at)
      Key(_, _, _) => true
    }
  }
  for part in one.parts {
    for at, _ in part.turn.seen {
      if known(at) && !part.turn.from_only.contains(at) && !may.asked(at) {
        raise @run.Stop::Broken(
          "NOT-FORESEEN \{one.call.step.name} asks for \{at.text()}",
        )
      }
    }
    for at, _ in part.turn.wrote {
      if known(at) && !part.turn.still.contains(at) && may.done(at) is [] {
        raise @run.Stop::Broken(
          "NOT-FORESEEN \{one.call.step.name} writes \{at.text()}",
        )
      }
    }
  }
  for at, _ in one.aside {
    if known(at) && !may.asked(at) {
      raise @run.Stop::Broken(
        "NOT-FORESEEN \{one.call.step.name} asks for \{at.text()}",
      )
    }
  }
}

///|
/// One goes by what the other may change in the same layer, and nothing says who is first: it goes by
/// what was. That is what a layer means, and it is told all the same.
fn Work::note_old(self : Work, a : Call, x : May, b : Call, y : May) -> Unit {
  for one in [(a, x, b, y), (b, y, a, x)] {
    let (reader, r, writer, w) = one
    for at, _ in r.asks {
      guard w.done(at).iter().any(d => !(d.act is Counts)) else { continue }
      let what = match at {
        Cell(row, column) => "\{row.entity}.\{column}"
        There(row) => row.entity
        Key(entity, _, _) => "a key of \{entity}"
      }
      self.run.engine.notes.val.push(
        "goes by what was: \{reader.step.name} reads \{what}, which \{writer.step.name} changes",
      )
    }
  }
}
