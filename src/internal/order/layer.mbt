// What those of one layer may have done by the time each of them has its turn, told from what each may do. And what
// each may do hangs on what the others may have done: so it is gone through again and again, until nothing is added.
//
// **The step from one round to the next is here, and only here**: what the others may have written, whether they may
// have taken a row away, which rows and which keys of theirs are found. Who goes through it says two things himself.
// How the turns stand to each other (`Standing`): a dispatch has its turns before it, and knows of each two; the check
// at the start has the rules, and goes by every way in which two may come of one dispatch. And when it is over: a
// dispatch stops in between to read what it lacks.

///|
/// How the turns of one layer stand to each other. `i` and `k` are numbers of turns, or of rules that each may have
/// several: then it is asked of any two of theirs, and of one number of two turns that are not the same.
pub(open) trait Standing {
  /// Whether `k` may come before `i` by what is said of the order, so that `i` finds what it has done.
  fn finds(Self, Int32, Int32) -> Bool
  /// Whether it is said that `k` comes after `i`, whatever the two do.
  fn comes_after(Self, Int32, Int32) -> Bool
  /// Whether both may have a turn in one dispatch.
  fn both(Self, Int32, Int32) -> Bool
  /// Whether nothing is said of the two, and they are about the very same row and do the same to it, or make the same:
  /// then the one that comes later finds what the earlier one has done. Of one number: whether there is any like it.
  fn twins(Self, Int32, Int32) -> Bool
}

///|
/// Who may write and take away what. It only ever grows: what may have been done may have been done, also where more
/// is known later.
pub struct Layer {
  priv facts : Facts
  /// By column, who may write it in a row that is there, and what.
  priv writes : Map[(String, String), Map[Int32, Loose]]
  /// Who may take a row away.
  priv removes : Array[Int32]
}

///|
pub fn Layer::new(facts : Facts) -> Layer {
  { facts, writes: Map([]), removes: [], }
}

///|
pub fn Layer::copy(self : Layer) -> Layer {
  let writes = Map([])
  for at, all in self.writes {
    writes[at] = all.copy()
  }
  { ..self, writes, removes: self.removes.copy(), }
}

///|
/// What this one may do counts from now on.
///
/// A row that is removed is gone, or has still what stood in it, and gone it moves nothing: so to remove it writes no
/// other value into its columns. That two are about one row is told by the row itself.
pub fn Layer::add(self : Layer, i : Int32, may : May) -> Unit {
  for at, all in may.does {
    match at {
      Cell(row, column) => {
        guard !self.facts.steady(row.entity, column) else { continue }
        let mut what : Loose = Kept
        for d in all {
          what = what.or(
            match d.act {
              Makes(_) => Kept
              // The end of a column is written along with it, and that is no state.
              Moves(of, to) if of == column => To([to])
              Goes => To([])
              _ => Unknown
            },
          )
        }
        if what != Kept {
          let who = self.writes.get_or_init((row.entity, column), () => Map([]))
          who[i] = who.get(i).unwrap_or(Kept).or(what)
        }
      }
      There(_) =>
        if all.iter().any(d => d.act is Goes) && !self.removes.contains(i) {
          self.removes.push(i)
        }
      Key(_, _, _) | Next(_, _, _) => ()
    }
  }
}

///|
/// Whether anybody may write this column of a row that is there.
pub fn Layer::is_written(
  self : Layer,
  entity : String,
  column : String,
) -> Bool {
  self.writes.contains((entity, column))
}

///|
/// How much may be written and taken away. It is the same only where nothing has been added.
pub fn Layer::size(self : Layer) -> Int32 {
  let mut out = self.removes.length()
  for _, who in self.writes {
    for _, what in who {
      out += match what {
        Kept => 0
        To(all) => 1 + all.length()
        Unknown => 1000
      }
    }
  }
  out
}

///|
fn Loose::or(self : Loose, other : Loose) -> Loose {
  match (self, other) {
    (Kept, x) | (x, Kept) => x
    (To(a), To(b)) => To([..a, ..b.filter(s => !a.contains(s))])
    _ => Unknown
  }
}

///|
/// The layer as one of its turns finds it, and what that one has been told of it.
pub struct Around {
  priv layer : Layer
  priv i : Int32
  priv loose : Map[(String, String), Loose]
  priv shifting : Map[(String, String), Bool]
  priv mut goes : Bool?
}

///|
pub fn Layer::around(self : Layer, i : Int32) -> Around {
  { layer: self, i, loose: Map([]), shifting: Map([]), goes: None, }
}

///|
/// What may stand in this column by its turn: written by one of those that may come before it, or, where another is
/// about the very same row, by that one and by itself.
pub fn Around::loose(
  self : Around,
  standing : &Standing,
  entity : String,
  column : String,
) -> Loose {
  self.loose.get_or_init((entity, column), () => {
    self.loose_now(standing, entity, column)
  })
}

///|
fn Around::loose_now(
  self : Around,
  standing : &Standing,
  entity : String,
  column : String,
) -> Loose {
  let mut out : Loose = Kept
  guard self.layer.writes.get((entity, column)) is Some(who) else { return out }
  for k, what in who {
    if standing.finds(self.i, k) || standing.twins(self.i, k) {
      out = out.or(what)
      if out is Unknown {
        break
      }
    }
  }
  out
}

///|
/// Whether one of the others may write this column at all, but for those that come after it.
pub fn Around::shifting(
  self : Around,
  standing : &Standing,
  entity : String,
  column : String,
) -> Bool {
  self.shifting.get_or_init((entity, column), () => {
    self.shifting_now(standing, entity, column)
  })
}

///|
fn Around::shifting_now(
  self : Around,
  standing : &Standing,
  entity : String,
  column : String,
) -> Bool {
  self.layer.writes.get((entity, column)) is Some(who) &&
  who
  .keys()
  .any(k => !standing.comes_after(self.i, k) && standing.both(self.i, k))
}

///|
/// Whether a row may have been taken away by its turn.
pub fn Around::goes(self : Around, standing : &Standing) -> Bool {
  match self.goes {
    Some(yes) => yes
    None => {
      let yes = self.goes_now(standing)
      self.goes = Some(yes)
      yes
    }
  }
}

///|
fn Around::goes_now(self : Around, standing : &Standing) -> Bool {
  self.layer.removes.iter().any(k => standing.finds(self.i, k))
}

///|
/// Whether it would be told something else now than what it was told. It has to be looked at again then, and is told
/// anew.
pub fn Around::told_otherwise(self : Around, standing : &Standing) -> Bool {
  let mut otherwise = false
  for at, was in self.loose.copy() {
    // More than this cannot become of it.
    guard !(was is Unknown) else { continue }
    let now = self.loose_now(standing, at.0, at.1)
    if now != was {
      self.loose[at] = now
      otherwise = true
    }
  }
  for at, was in self.shifting.copy() {
    if !was && self.shifting_now(standing, at.0, at.1) {
      self.shifting[at] = true
      otherwise = true
    }
  }
  if self.goes == Some(false) && self.goes_now(standing) {
    self.goes = Some(true)
    otherwise = true
  }
  otherwise
}

///|
/// Those that find a new row, and may write this column of it before this one looks: whoever comes after its maker, or
/// does the same for the same row, and does not come after this one.
pub fn Around::later(
  self : Around,
  standing : &Standing,
  maker : Int32,
  entity : String,
  column : String,
) -> Array[Int32] {
  guard self.layer.writes.get((entity, column)) is Some(who) else { return [] }
  who
  .keys()
  .filter(k => {
    !standing.comes_after(self.i, k) &&
    standing.both(k, maker) &&
    standing.both(self.i, k) &&
    (standing.finds(k, maker) || standing.twins(k, maker))
  })
  .collect()
}

///|
/// The rows that the others may make, those of whoever is found marked as said, and the keys that rows may have come to
/// have or left by the turn of `i`. `line`: the turns as they are gone through. `may`: what each may do, as far as that
/// has been told.
pub fn found_by(
  standing : &Standing,
  line : Array[Int32],
  i : Int32,
  handed : Array[Coming],
  may : (Int32) -> May,
) -> (Array[Coming], Array[(Place, Taker)]) {
  let coming = handed.copy()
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
  let found = (may : May) => {
    for one in may.came {
      coming.push({ ..one, said: true, })
    }
  }
  let passed = Array::make(line.length(), false)
  for j in line {
    if j == i {
      break
    }
    passed[j] = true
  }
  for j, passed in passed {
    guard j != i else { continue }
    if standing.finds(i, j) {
      keys_of(may(j))
      found(may(j))
    } else if standing.twins(i, j) {
      keys_of(may(j))
      if passed {
        found(may(j))
      }
    } else if !standing.comes_after(i, j) {
      coming.append(may(j).came)
    }
  }
  if standing.twins(i, i) {
    keys_of(may(i))
  }
  (coming, keyed)
}

///|
/// Nobody else is there.
priv struct Alone {}

///|
impl Others for Alone with fn loose(_, _, _) {
  Kept
}

///|
impl Others for Alone with fn shifting(_, _, _) {
  false
}

///|
impl Others for Alone with fn goes(_) {
  false
}

///|
impl Others for Alone with fn later(_, _, _, _) {
  []
}

///|
impl Others for Alone with fn none_made(_, _) {
  false
}

///|
impl Others for Alone with fn as_left(_) {
  false
}

///|
/// Where only the rule itself is asked about.
pub fn alone() -> &Others {
  Alone::{ }
}
