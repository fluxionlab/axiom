// Who comes first among the turns of one layer. There may be thousands of them, and so nothing is kept of each two: each
// has a few numbers, and of any two it is told by these.
//
// First comes the place, then what each goes by, and where that is the same, the ids of the rows that have caused them:
// whether two causes happen to have the same number has no say in whether an order is asked for. Two rules with one
// place and one cause have nothing to tell them apart, nor have two that were told to go by different things.

///|
/// What is said of when one turn comes.
pub(all) struct Said {
  place : Int32
  /// Those of one place that can be compared have the same number here: see `level`.
  strand : Int32
  /// What it goes by, each from the least to the greatest or the other way.
  by : Array[@plan.InOrder[@plan.Value]]
  /// The row that has caused it; None where a payload has.
  cause : @plan.RowKey?
}

///|
/// The turns of a layer as they stand to each other. All are numbered from nought on, and -1 stands for one of which
/// nothing is said.
pub struct Places {
  place : Array[Int32]
  /// Those of one place that can be compared; those of two places are never in one.
  strand : Array[Int32]
  /// Where it stands in its strand. Only two that one row has caused can stand at one.
  at : Array[Int32]
}

///|
/// Whether it is said that `k` comes before `i`, so that `i` finds what it has done.
pub fn Places::finds(self : Places, i : Int32, k : Int32) -> Bool {
  self.place[k] >= 0 &&
  (
    self.place[k] < self.place[i] ||
    (self.strand[k] == self.strand[i] && self.at[k] < self.at[i])
  )
}

///|
pub fn Places::of(turns : Array[Said?]) -> Places {
  let n = turns.length()
  let none = () => Array::make(n, -1)
  let places = { place: none(), strand: none(), at: none(), }
  let placed : Array[(Int32, Said)] = []
  let mut alone = 0
  for i, said in turns {
    guard said is Some(said) else { continue }
    let told = said.cause is Some(_) &&
      said.by.iter().all(one => one.of is (Null | Int(_) | Bool(_) | Text(_)))
    // One that cannot be compared with any other of its place is in a strand of its own.
    if told {
      placed.push((i, said))
    } else {
      alone -= 1
      placed.push((i, { ..said, strand: alone, }))
    }
  }
  placed.sort_by((x, y) => {
    let c = x.1.compare(y.1)
    if c == 0 {
      x.0.compare(y.0)
    } else {
      c
    }
  })
  let mut place = -1
  let mut strand = -1
  let mut at = -1
  let mut last : Said? = None
  for one in placed {
    let (i, said) = one
    let same = last is Some(was) && was.place == said.place
    if !same {
      place += 1
    }
    if !(same && last is Some(was) && was.strand == said.strand) {
      strand += 1
      at = 0
    } else if last is Some(was) && was.compare(said) != 0 {
      at += 1
    }
    places.place[i] = place
    places.strand[i] = strand
    places.at[i] = at
    last = Some(said)
  }
  places
}

///|
/// All of them in a line in which each comes after those that are said to be before it. `back`: of every two of which
/// nothing is said the one is first here that is second otherwise.
pub fn Places::line(self : Places, back~ : Bool = false) -> Array[Int32] {
  let turn = (c : Int32) => if back { -c } else { c }
  let line = Array::makei(self.place.length(), i => i)
  line.sort_by((i, k) => {
    // Those of which nothing is said come before all others, and back again behind them.
    guard self.place[i] >= 0 && self.place[k] >= 0 else {
      return if self.place[i] < 0 && self.place[k] < 0 {
        turn(i.compare(k))
      } else {
        turn(if self.place[i] < 0 { -1 } else { 1 })
      }
    }
    for
      c in [
        self.place[i].compare(self.place[k]),
        turn(self.strand[i].compare(self.strand[k])),
        self.at[i].compare(self.at[k]),
      ] {
      if c != 0 {
        return c
      }
    }
    turn(i.compare(k))
  })
  line
}

///|
/// Those of one strand by when their turns come. Nought where nothing tells them apart.
fn Said::compare(self : Said, other : Said) -> Int32 {
  for
    one in [self.place.compare(other.place), self.strand.compare(other.strand)] {
    if one != 0 {
      return one
    }
  }
  let compare = (x : @plan.Value, y : @plan.Value) => {
    // Only what can be compared is ever put into one strand.
    @eval.compare(x, y) catch {
      _ => 0
    }
  }
  for n, one in self.by {
    let c = compare(one.of, other.by[n].of)
    if c != 0 {
      return if one.rising { c } else { -c }
    }
  }
  guard (self.cause, other.cause) is (Some(x), Some(y)) else { return 0 }
  if x.entity == y.entity {
    compare(Text(x.id), Text(y.id))
  } else {
    x.entity.compare(y.entity)
  }
}

///|
/// Why nothing tells two rules of one place apart. All of it is seen from how they are written.
pub(all) enum Level {
  /// The one goes by more than the other.
  OneGoesByMore
  /// The one goes up by what the other goes down by.
  OneIsTurned
  /// The one goes by a time, say, and the other by a number. They could be compared, and it would mean nothing.
  OtherKinds
  /// One row has caused both, so that there are no two ids.
  OneCause
}

///|
/// Why two turns of one place cannot be compared, if that is so. What of the kind of one is not known is not
/// said to be of the kind of the other.
pub fn level(p : @plan.LinePlan, q : @plan.LinePlan) -> Level? {
  guard p.by.length() == q.by.length() else { return Some(OneGoesByMore) }
  for k, by in p.by {
    let other = q.by[k]
    guard by.rising == other.rising else { return Some(OneIsTurned) }
    guard by.of != other.of else { continue }
    guard (kind_of(by.of), kind_of(other.of)) is (Some(x), Some(y)) && x == y else {
      return Some(OtherKinds)
    }
  }
  None
}

///|
fn kind_of(x : @plan.Ast) -> @plan.TypePlan? {
  match x.type_of(_ => "").map(t => t.bare()) {
    // How many digits are before the point does not matter; those after it do, for a decimal is kept as a
    // whole number of the last of them.
    Some(Decimal(_, n)) => Some(Decimal(0, n))
    found => found
  }
}
