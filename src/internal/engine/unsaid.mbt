// Of two rules in one layer nothing says which is first. If they meet, the dispatch is refused before
// anything is done, but for the five cases here. Each says what has to hold, all of it, and why it then
// comes to the same whichever is first; whatever is not told for certain does not hold.
//
// Two that do not meet, or of which one only reads what the other writes, find nothing of each other:
// both go by the rows as the layer has found them. In the second, the third and the fourth case the later
// one finds what the earlier one has done; so there it must not go by anything else the earlier one does.

///|
/// Two of these on one place. `asks`: one of the two rules goes by what stands there.
///
/// **The first case.** Both add to a number, or both write the same value, which is a constant: a literal,
/// what the payload says, or a column that never changes; and neither asks for the cell. Adding comes to
/// the same in whatever order, and so does writing one value twice. As neither asks for the cell, nothing
/// else that they do hangs on what stands in it in between.
///
/// **The fifth case.** What meets is a key, and both do no more than give it to a row or take it from one.
/// Which row has the key when all is done does not hang on who was first, and it is asked only then: two
/// rows with one key are refused with the words of the key. It is the same with a row that is pointed at
/// and is removed.
fn Work::either_way(
  self : Work,
  at : Place,
  a : Act,
  b : Act,
  asks : Bool,
) -> Bool {
  ignore(self)
  ignore(at)
  match (a, b) {
    (Counts, Counts) => true
    (Makes(false) | Rekeys, Makes(false) | Rekeys) => true
    (Adds, Adds) => !asks
    (Same(x), Same(y)) => x == y && !asks
    _ => false
  }
}

///|
/// Whether both are one transition: out of the same states into the same one, and the same is written
/// along with it and born of it. The values may be others, as those of a parameter are.
fn same_way(a : Array[@plan.EffectPlan], b : Array[@plan.EffectPlan]) -> Bool {
  guard a.length() == b.length() else { return false }
  for i, x in a {
    let same = match (x, b[i]) {
      (
        Moves(column=c, from=f, to=t, or_refuse=_),
        Moves(column=d, from=g, to=u, or_refuse=_),
      ) =>
        c == d &&
        t == u &&
        f.length() == g.length() &&
        f.iter().all(s => g.contains(s))
      (Set(x) | SetIfGiven(x), Set(y) | SetIfGiven(y)) => x.column == y.column
      (Rewrite(x), Rewrite(y)) => x == y
      (Born(entity=x, cells), Born(entity=y, others)) =>
        x == y &&
        cells.length() == others.length() &&
        cells.iter().all(c => others.iter().any(o => o.column == c.column))
      (Remove, Remove) => true
      _ => false
    }
    guard same else { return false }
  }
  true
}

///|
/// **The second case.** Both are the same rule, about the same row, key or set, and nothing in it goes by
/// what has caused it. So they are one and the same function of the rows, done twice, and to change them
/// about changes nothing, whatever it reads and writes.
///
/// What tells which row it is about may go by the cause, for that has come to the same for both. But then
/// neither may write what it goes by: the second is told anew, and could come to another row than the
/// first would have in its place.
fn same_twice(a : Call, b : Call, x : May, y : May) -> Bool {
  guard physical_equal(a.step, b.step) &&
    x.about != "" &&
    x.about == y.about &&
    !goes_by_event(a.step) else {
    return false
  }
  let stays = (may : May) => {
    may.asks
    .iter()
    .all(one => {
      !one.1.finds ||
      [x, y].iter().all(w => w.done(one.0).iter().all(d => d.act is Counts))
    })
  }
  !found_by_event(a.step) || (stays(x) && stays(y))
}

///|
/// Whether what has caused the rule has a say in which row, key or set it is about.
fn found_by_event(step : @plan.StepPlan) -> Bool {
  match step.host {
    At(ById(ast, missing=_)) | At(ByMaybe(ast, none=_, missing=_)) =>
      by_event(ast)
    At(ByKey(key=_, cells, missing=_)) | At(OrBorn(key=_, cells, rest=_)) =>
      cells.iter().any(c => by_event(c.value))
    At(OwnRow) => true
    Each(each) => by_event(each.of)
  }
}

///|
/// **The fourth case.** Both take the row with one key, or make it where there is none, and would give it
/// the same values, in which the cause has no say. Whoever is first makes the row, or finds it; the second
/// finds that row, which is what it would have made itself. Asked whether the row is new, it is so to both,
/// for that is whether this dispatch has made it, and not whether this rule has. What both then do to the
/// row is looked at like everything else.
fn make_alike(a : Call, b : Call, x : May, y : May) -> Bool {
  guard a.step.host is At(OrBorn(key=_, _, rest~)) &&
    b.step.host is At(OrBorn(key=_, _, rest=other)) else {
    return false
  }
  x.about != "" &&
  x.about == y.about &&
  a.step.entity == b.step.entity &&
  rest == other &&
  !rest.iter().any(c => by_event(c.value))
}

///|
/// **The third case.** Both do one and the same thing to the row r, and this thing is `both`: an arm that
/// moves r to another state or removes it. What it writes of r is called S here, and that is all of r where
/// it is removed.
///
/// 1. Whatever either of the two may do that writes anything of S is this arm, on r; and what the arm writes
///    is constant (`Work::same_for_both`).
/// 2. What either of them writes besides, the other neither reads nor writes: totals, keys, rows that are
///    born or go along, other rows. The arm itself is left out where both write by it, for it is done once.
///    Where both only add, or both give or take a key, the first and the fifth case hold here too.
/// 3. S is read in two places only. The arm looks whether r is where it starts from. And a condition may
///    tell whether an arm is done to r, if that arm, and whichever is done instead, is this one or none
///    (`arms_only`). To find a row by it, to choose among others, to order them, to work out a value or to
///    decide on another arm is to read it otherwise.
/// 4. The rule is not kept to the first few of a set and does not ask for one at least; and where r is
///    removed, it says that nothing is done if there is none (`finds_quietly`).
///
/// Then the first of the two leaves r as the arm leaves it. By 3 the second does the arm to r or nothing:
/// it finds that r has been brought there already, and nothing more is done to it, and nothing goes along
/// with it once more. All else that the second does goes by nothing the first has written, by 2 and 3, and
/// so does what it does whoever is first; by 4 it matters to no other row that this one is out. So both
/// orders come to: the arm done to r once, with constants, and the rest of both.
fn same_arm(
  arm : Array[@plan.EffectPlan],
  other : Array[@plan.EffectPlan],
) -> Bool {
  guard arm.length() == other.length() &&
    arm.iter().any(e => e is (Moves(..) | Remove)) else {
    return false
  }
  for i, x in arm {
    let same = match (x, other[i]) {
      (
        Moves(column=c, from=f, to=t, or_refuse=_),
        Moves(column=d, from=g, to=u, or_refuse=_),
      ) =>
        c == d &&
        t == u &&
        f.length() == g.length() &&
        f.iter().all(s => g.contains(s))
      (x, y) => x == y
    }
    guard same else { return false }
  }
  true
}

///|
/// Whether the arm writes the same whichever of the two does it, and whenever.
fn Work::same_for_both(
  self : Work,
  a : Call,
  b : Call,
  arm : Array[@plan.EffectPlan],
) -> Bool {
  let fixed = (cell : @plan.CellPlan) => {
    self.always(cell.value, a.event.kind) &&
    self.always(cell.value, b.event.kind)
  }
  arm
  .iter()
  .all(effect => {
    match effect {
      Set(cell) | SetIfGiven(cell) => fixed(cell)
      Born(entity=_, cells) => cells.iter().all(fixed)
      Moves(..) | Remove => true
      Rewrite(_) => false
    }
  })
}

///|
/// Whether it is nothing to the rule that the other one has done this to the row before. Of a set the row
/// is out then. A row by itself is still found, but where it is removed: then it is said that nothing is
/// done where it is not there. One that is said always to be there is not, and one that would be made anew
/// is made and removed.
fn finds_quietly(step : @plan.StepPlan, arm : Array[@plan.EffectPlan]) -> Bool {
  let stays = !arm.iter().any(e => e is Remove)
  match step.host {
    At(ById(_, missing~)) | At(ByMaybe(_, none=_, missing~)) =>
      stays || missing is Some(Skip(_))
    At(ByKey(key=_, _, missing~)) => stays || missing is Skip(_)
    At(OwnRow | OrBorn(key=_, _, rest=_)) => stays
    Each(each) => each.take is None && each.if_none is None
  }
}

///|
/// Whether from this arm on there is only this one, and those that do nothing.
fn arms_only(
  step : @plan.StepPlan,
  from : Int32,
  arm : Array[@plan.EffectPlan],
) -> Bool {
  step.arms[from:]
  .iter()
  .all(one => {
    match one.then {
      Skip(_) => true
      Apply(effects) => same_arm(effects, arm)
      Refuse(_) => false
    }
  })
}

///|
/// Two that nothing says the order of: where they meet, for a reason that is none of the five; and whether
/// the later one has to find what the earlier one has done.
fn Work::between(
  self : Work,
  a : Call,
  b : Call,
  x : May,
  y : May,
) -> (Array[Place], Bool) {
  if same_twice(a, b, x, y) {
    return ([], true)
  }
  let makes = make_alike(a, b, x, y)
  let hits = []
  let mut together = false
  // What both do to a row, by the row; and of two arms whether they are one.
  let both : Map[@plan.RowKey, Array[@plan.EffectPlan]] = Map([])
  let known : Array[(Array[@plan.EffectPlan], Array[@plan.EffectPlan], Bool)] = []
  let one_thing = (p : Does, q : Does) => {
    guard p.row is Some(row) &&
      q.row is Some(other) &&
      row == other &&
      !is_any(row.id) else {
      return false
    }
    let yes = match
      known
      .iter()
      .find_first(k => physical_equal(k.0, p.arm) && physical_equal(k.1, q.arm)) {
      Some((_, _, yes)) => yes
      None => {
        let yes = same_arm(p.arm, q.arm) &&
          self.same_for_both(a, b, p.arm) &&
          finds_quietly(a.step, p.arm) &&
          finds_quietly(b.step, p.arm)
        known.push((p.arm, q.arm, yes))
        yes
      }
    }
    if yes {
      both[row] = p.arm
    }
    yes
  }
  let made = (d : Does) => makes && d.act is Makes(true)
  for at, mine in x.does {
    let theirs = y.done(at)
    guard theirs is [_, ..] else { continue }
    let asks = x.asked(at) || y.asked(at)
    let mut bad = false
    for p in mine {
      for q in theirs {
        if made(p) || made(q) || one_thing(p, q) {
          together = true
        } else if !self.either_way(at, p.act, q.act, asks) {
          bad = true
        }
      }
    }
    if bad {
      hits.push(at)
    }
  }
  guard together else { return (hits, false) }
  for one in [(a, x, y), (b, y, x)] {
    let (reader, may, writer) = one
    for at, use_ in may.asks {
      for p in writer.done(at) {
        if p.act is Counts || made(p) {
          continue
        }
        if !use_.finds &&
          !use_.more &&
          use_.decides is Some(from) &&
          at_row(at, p.row) &&
          p.row is Some(row) &&
          both.get(row) is Some(arm) &&
          same_arm(p.arm, arm) &&
          arms_only(reader.step, from, arm) {
          continue
        }
        if !hits.contains(at) {
          hits.push(at)
        }
      }
    }
  }
  (hits, true)
}
