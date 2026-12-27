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
/// what the payload says, or a column that never changes, also of the very row that is written, and its id;
/// and neither asks for the cell. Adding comes to the same in whatever order, and so does writing one value twice. As neither asks for the cell, nothing
/// else that they do hangs on what stands in it in between.
///
/// **The fifth case.** What meets is a key, and both do no more than give it to a row or take it from one.
/// Which row has the key when all is done does not hang on who was first, and it is asked only then: two
/// rows with one key are refused with the words of the key. It is the same with a row that is pointed at
/// and is removed.
pub fn either_way(a : Act, b : Act, asks : Bool) -> Bool {
  match (a, b) {
    (Counts, Counts) => true
    (Makes(false) | Rekeys, Makes(false) | Rekeys) => true
    // Both take the row that is there, and neither makes one.
    (Takes, Takes) => true
    (Adds, Adds) => !asks
    (Same(x), Same(y)) => x == y && !asks
    _ => false
  }
}

///|
/// The other one, where what meets with a rule is a row that the decision hands over.
pub const WHAT_IS_HANDED_OVER : String = "what the decision hands over"

///|
/// Whether both are one transition: out of the same states into the same one, and the same is written
/// along with it and born of it. The values may be others, as those of a parameter are.
pub fn same_way(
  a : Array[@plan.EffectPlan],
  b : Array[@plan.EffectPlan],
) -> Bool {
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
/// What tells which row it is about may go by the cause, for that has come to the same for both. It would
/// come to another one if either wrote what it goes by, and the second were told anew. But then it is not
/// told what they are about, for what may be written before it is not known (`Around::loose`).
fn same_twice(ground : &Ground, a : Rule, b : Rule, x : May, y : May) -> Bool {
  same_rule_twice(a, b) && about_one(ground, x, y)
}

///|
/// What of this is told by the rules alone.
fn same_rule_twice(a : Rule, b : Rule) -> Bool {
  physical_equal(a.step, b.step) && !goes_by_event(a.step)
}

///|
/// Whether both are about the same row, key or set.
pub fn about_one(ground : &Ground, x : May, y : May) -> Bool {
  x.about is Some(a) && y.about is Some(b) && are_one(ground, a, b)
}

///|
/// One rule, and what has caused it. `payload`: that is what the dispatch begins with, and it is no row.
pub(all) struct Rule {
  step : @plan.StepPlan
  payload : Bool
}

///|
/// A rule that makes sure of a row: it takes the one with a key, or makes one with this key where there is
/// none. It is written in two ways. With `or_born` what is done to the row is done to the new one as well.
/// Where a row is looked for by its key and it is said which one is born if there is none (`by_key`,
/// `by_key_while`), nothing more is done to the new one.
pub struct Sure {
  key : Int32
  /// What the new row is given besides its key.
  rest : Array[@plan.CellPlan]
  /// The new row is given for its key the very values that were looked for.
  same_key : Bool
  /// What else is done where the row is made, and which of all this the birth is.
  along : Array[@plan.EffectPlan]
  at : Int32
  /// The arms are gone through for the new row too.
  goes_on : Bool
}

///|
/// Whether the rule is one that makes sure of a row, in whichever way it is written. A birth of which it is
/// not said that it is given the key is one of these as well (`same_key`). What it is this time, when the
/// values are known, `Guess::born` tells.
///
/// A row that stands for others is made sure of by one of these: what is born has to have in its columns what was
/// looked for.
pub fn Facts::sure_of(self : Facts, step : @plan.StepPlan) -> Sure? {
  match step.host {
    At(OrBorn(key~, _, rest~)) =>
      Some({ key, rest, same_key: true, along: [], at: 0, goes_on: true, })
    At(ByKey(key~, cells, missing=Apply(effects))) => {
      guard self.limits_of(step.entity) is Some(limits) &&
        limits.keys.get(key) is Some(plan) else {
        return None
      }
      // By which column of what is born each column of the key is told.
      let (of, by) = match self.projects.get(step.entity) {
        Some({ source, by: Alike(pairs), .. }) => (source, pairs)
        _ => (step.entity, plan.columns.map(c => (c, c)))
      }
      let mut out : Sure? = None
      for at, effect in effects {
        guard effect is Born(entity~, given) && entity == of else { continue }
        let same_key = by
          .iter()
          .all(pair => {
            cells
            .iter()
            .any(x => {
              x.column == pair.1 &&
              given.iter().any(y => y.column == pair.0 && y.value == x.value)
            })
          })
        if out is None || same_key {
          out = Some({
            key,
            rest: given.filter(c => !by.iter().any(pair => pair.0 == c.column)),
            same_key,
            along: [..effects[:at], ..effects[at + 1:]],
            at,
            goes_on: false,
          })
        }
        if same_key {
          break
        }
      }
      out
    }
    _ => None
  }
}

///|
/// Whether this time it makes sure of the row it looks for: the one it makes, or would make if there were
/// none, has the key that was looked for, or it cannot be told that it has not. Where it is known that it has
/// another one, or none, it only goes by there being no row with the key. A row that stands for others is brought about
/// by adding to it.
pub fn May::makes_sure(self : May) -> Bool {
  self.does
  .iter()
  .any(x => {
    x.1
    .iter()
    .any(d => {
      d.act is (Makes(true) | Takes) || (d.act is Adds && self.key == Some(x.0))
    })
  })
}

///|
/// The same is written into the same columns, and the cause has no say in it.
fn same_cells(a : Array[@plan.CellPlan], b : Array[@plan.CellPlan]) -> Bool {
  a.length() == b.length() &&
  a
  .iter()
  .all(x => {
    !by_event(x.value) &&
    b.iter().any(y => x.column == y.column && x.value == y.value)
  })
}

///|
/// Whether nothing is done to the row that is found, whichever it is.
fn does_nothing(step : @plan.StepPlan) -> Bool {
  step.arms.iter().all(arm => arm.then is Skip(_))
}

///|
/// Whether what is done to the row that is found may leave its key with nobody: it is removed, gets another
/// key, or comes into a state in which it has none. Whoever is next makes a row then.
fn Facts::gives_up(self : Facts, step : @plan.StepPlan, key : Int32) -> Bool {
  guard self.limits_of(step.entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) &&
    step.host is At(OrBorn(cells, ..) | ByKey(cells, ..)) else {
    return true
  }
  let is_state = (column : String) => {
    plan.while_ is Some((state, _)) && state == column
  }
  step.arms
  .iter()
  .any(arm => {
    guard arm.then is Apply(effects) else { return false }
    effects
    .iter()
    .any(effect => {
      match effect {
        Remove => true
        Set(c) | SetIfGiven(c) =>
          is_state(c.column) ||
          (
            plan.columns.contains(c.column) &&
            // Unless it is the very one it was looked for by.
            !cells.iter().any(x => x.column == c.column && x.value == c.value)
          )
        Rewrite(columns) =>
          columns.iter().any(c => is_state(c) || plan.columns.contains(c))
        Moves(column~, to~, ..) =>
          plan.while_ is Some((state, all)) &&
          state == column &&
          !all.contains(to)
        Born(_, ..) => false
      }
    })
  })
}

///|
/// **The fourth case.** Both make sure of a row with one key, and would give it the same values, in which
/// the cause has no say. Whoever is first makes the row, or finds it; the second finds that row, which is what
/// it would have made itself. Asked whether the row is new, it is so to both, for that is whether this
/// dispatch has made it, and not whether this rule has.
///
/// What is done to the row that is found counts in as well, for not every rule does it to the row it makes:
///
/// * `Alike`: both do it (`or_born`). Then it is looked at like everything else.
/// * `Alike`: one does it, and the other makes the row and nothing more, and does nothing to one that it
///   finds. Whoever is first, the row is made and the first of these is done to it, once.
/// * `Twice`: neither does it to a row that it has made. The one that is first does nothing more to the new
///   row, and the other does its own; so both have to do the same to a row that they find, in which the cause
///   has no say, or nothing at all. Then they are one and the same function of the rows, done twice, as in
///   the second case.
///
/// None of this holds where what is done to a row that is found leaves the key with nobody (`gives_up`): the
/// second would find none, and make another.
///
/// If one does it to the new row and the other does not, it is not enough that both do the same to a row
/// they find. Both add 1: one makes the row, adds 1 and the other finds it and adds 1; but if the other makes
/// it, 1 is added only once.
priv enum BothSure {
  Alike
  Twice
  No
}

///|
fn both_sure(
  ground : &Ground,
  a : Rule,
  b : Rule,
  x : May,
  y : May,
) -> BothSure {
  guard x.makes_sure() && y.makes_sure() && about_one(ground, x, y) else {
    return No
  }
  ground.facts().sure_alike(a, b)
}

///|
/// What of this is told by the rules alone.
fn Facts::sure_alike(self : Facts, a : Rule, b : Rule) -> BothSure {
  guard self.sure_of(a.step) is Some(p) && self.sure_of(b.step) is Some(q) else {
    return No
  }
  guard a.step.entity == b.step.entity &&
    p.key == q.key &&
    p.same_key &&
    q.same_key &&
    same_cells(p.rest, q.rest) &&
    !self.gives_up(a.step, p.key) &&
    !self.gives_up(b.step, q.key) else {
    return No
  }
  let bare = (one : Sure, step : @plan.StepPlan) => {
    one.along is [] && does_nothing(step)
  }
  match (p.goes_on, q.goes_on) {
    (true, true) => Alike
    (true, false) => if bare(q, b.step) { Alike } else { No }
    (false, true) => if bare(p, a.step) { Alike } else { No }
    (false, false) => {
      // Without what tells which row it is about, that is without its key and what is born with it.
      let found = (step : @plan.StepPlan) => { ..step, host: At(OwnRow), }
      let along = p.at == q.at &&
        p.along == q.along &&
        !goes_by_event({
          ..found(a.step),
          arms: [{ if_: Always, then: Apply(p.along), }],
        })
      let same = a.step.arms == b.step.arms && !goes_by_event(found(a.step))
      if along && (same || (does_nothing(a.step) && does_nothing(b.step))) {
        Twice
      } else {
        No
      }
    }
  }
}

///|
/// **The third case.** One and the same thing may be done to the row r by both, or by one of the two only
/// while the other looks at r to tell whether to do it as well. This thing is an arm that moves r to
/// another state or removes it. What it writes of r is called S here, and that is all of r where it is
/// removed.
///
/// 1. Whatever either of the two may do that writes anything of S is this arm, on r; and what the arm writes
///    is constant, or what never changes of r itself (`Facts::same_for_both`).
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
/// None of this asks whether both do it this time: it is told from what they may do, so that the same two
/// rules are not let through with some rows and refused with others.
///
/// Where neither does the arm to r, neither writes anything of S. Else one of them is the first to do it,
/// and leaves r as the arm leaves it. By 3 the other does the arm to r or nothing: if it comes later, it
/// finds that r has been brought there already, and nothing more is done to it, and nothing goes along with
/// it once more; if it came earlier and did nothing, r was as before. All else that either does goes by
/// nothing the other has written, by 2 and 3, and so is the same whoever is first; by 4 it matters to no
/// other row that this one is out. So both orders come to: the arm done to r once, with the same values, and
/// the rest of both.
pub fn same_arm(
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
/// Whether the arm writes the same whichever of the two does it, and whenever. It is done to one row, so
/// that what never changes of this row is the same for both as well.
fn Facts::same_for_both(
  self : Facts,
  a : Rule,
  b : Rule,
  arm : Array[@plan.EffectPlan],
) -> Bool {
  let fixed = (cell : @plan.CellPlan) => {
    self.always(cell.value, payload=a.payload, of=a.step.entity) &&
    self.always(cell.value, payload=b.payload, of=b.step.entity)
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
/// done where it is not there. One that is said always to be there is not. Who finds it by its key goes by
/// the key, which goes with the row: that is no case of 2, and nothing is asked here.
fn finds_quietly(step : @plan.StepPlan, arm : Array[@plan.EffectPlan]) -> Bool {
  let stays = !arm.iter().any(e => e is Remove)
  match step.host {
    At(ById(_, missing~)) | At(ByMaybe(_, none=_, missing~)) =>
      stays || missing is Some(Skip(_))
    At(OwnRow) => stays
    At(ByKey(_, ..) | OrBorn(_, ..)) => true
    Each(each) => each.take is None && each.if_none is None
  }
}

///|
/// Whether these arms of the two are the one thing both may do to a row, as far as that is told by the rules alone.
fn Facts::arm_alike(
  self : Facts,
  a : Rule,
  p : Array[@plan.EffectPlan],
  b : Rule,
  q : Array[@plan.EffectPlan],
) -> Bool {
  same_arm(p, q) &&
  self.same_for_both(a, b, p) &&
  finds_quietly(a.step, p) &&
  finds_quietly(b.step, p)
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
/// 3 of the third case: whether the reader asks for `at` only to tell whether an arm is done to the row, where the arm
/// is the one by which the other has written it, or none. Then it comes to the same whether it is read before that or
/// after.
fn asks_whether(
  ground : &Ground,
  reader : Rule,
  at : Place,
  use_ : Use,
  by : Does,
) -> Bool {
  !use_.finds &&
  !use_.more &&
  use_.decides is Some(from) &&
  by.row is Some(row) &&
  is_of(ground, at, row) &&
  arms_only(reader.step, from, by.arm)
}

///|
/// Whether the two are one and the same function of the rows, or make the same row: then the later one finds what the
/// earlier one has done, and nobody goes by what was there before.
pub fn do_the_same(
  ground : &Ground,
  a : Rule,
  b : Rule,
  x : May,
  y : May,
) -> Bool {
  same_twice(ground, a, b, x, y) || !(both_sure(ground, a, b, x, y) is No)
}

///|
/// Two that nothing says the order of: where they meet, for a reason that is none of the five; and whether
/// the later one has to find what the earlier one has done.
pub fn between(
  ground : &Ground,
  a : Rule,
  b : Rule,
  x : May,
  y : May,
) -> (Array[Place], Bool) {
  if same_twice(ground, a, b, x, y) {
    if !x.does.is_empty() {
      ground.saw(LetOff(2), None, None)
    }
    return ([], true)
  }
  let makes = match both_sure(ground, a, b, x, y) {
    Twice => {
      ground.saw(LetOff(4), None, None)
      return ([], true)
    }
    Alike => true
    No => false
  }
  let hits = []
  let mut together = false
  // Of two arms whether they are the one thing both may do to a row.
  let known : Array[(Array[@plan.EffectPlan], Array[@plan.EffectPlan], Bool)] = []
  let alike = (p : Array[@plan.EffectPlan], q : Array[@plan.EffectPlan]) => {
    match
      known
      .iter()
      .find_first(k => physical_equal(k.0, p) && physical_equal(k.1, q)) {
      Some((_, _, yes)) => yes
      None => {
        let yes = ground.facts().arm_alike(a, p, b, q)
        known.push((p, q, yes))
        yes
      }
    }
  }
  let one_thing = (p : Does, q : Does) => {
    p.row is Some(row) &&
    q.row is Some(other) &&
    alike(p.arm, q.arm) &&
    one_row(ground, row, other)
  }
  let made = (d : Does) => makes && d.act is (Makes(true) | Takes)
  for its, mine in x.does {
    let matters = (theirs : Array[Does]) => {
      mine
      .iter()
      .any(p => {
        theirs
        .iter()
        .any(q => made(p) || made(q) || !either_way(p.act, q.act, true))
      })
    }
    for one in y.done_near(ground, its, matters) {
      let (at, theirs) = one
      let mut asks : Bool? = None
      for p in mine {
        for q in theirs {
          if made(p) || made(q) {
            together = true
            ground.saw(LetOff(4), Some((its, p)), Some((at, q)))
            continue
          }
          if one_thing(p, q) {
            together = true
            ground.saw(LetOff(3), Some((its, p)), Some((at, q)))
            continue
          }
          if either_way(p.act, q.act, true) {
            if its is Key(_, _, _) {
              ground.saw(LetOff(5), Some((its, p)), Some((at, q)))
            }
            continue
          }
          if either_way(p.act, q.act, false) {
            let asks = match asks {
              Some(yes) => yes
              None => {
                let yes = x.asked(ground, at) || y.asked(ground, at)
                asks = Some(yes)
                yes
              }
            }
            guard asks else {
              ground.saw(LetOff(1), Some((its, p)), Some((at, q)))
              continue
            }
          }
          ground.saw(Meets, Some((its, p)), Some((at, q)))
          if !hits.contains(at) {
            hits.push(at)
          }
        }
      }
    }
  }
  guard together else { return (hits, false) }
  for one in [(a, x, y), (b, y, x)] {
    let (reader, may, writer) = one
    for at, use_ in may.asks {
      let left = (d : Does) => {
        d.act.changes() &&
        !made(d) &&
        !(asks_whether(ground, reader, at, use_, d) && alike(d.arm, d.arm))
      }
      for one in writer.done_near(ground, at, all => all.iter().any(left)) {
        ground.saw(AllBut, Some((at, one.1[0])), Some((one.0, one.1[0])))
        if !hits.contains(at) {
          hits.push(at)
        }
      }
    }
  }
  (hits, true)
}
