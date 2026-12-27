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
  /// Those of one place that can be compared have the same number here: see `level`. Below nought where it cannot be
  /// compared with any other.
  strand : Int32
  /// What it goes by, each from the least to the greatest or the other way.
  by : Array[(@plan.Value, Bool)]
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
  /// By which row it has been caused.
  cause : Array[Int32]
  /// Of which two it is not said, though the numbers tell it.
  priv apart : Apart?
}

///|
/// Which rule each turn is of, and of which two rules it is not said which is first (`Seats::apart`).
priv struct Apart {
  seats : Seats
  rules : Array[String]
}

///|
/// Whether it is said that `k` comes before `i`, so that `i` finds what it has done.
pub fn Places::finds(self : Places, i : Int32, k : Int32) -> Bool {
  self.place[k] >= 0 &&
  (
    self.place[k] < self.place[i] ||
    (
      self.strand[k] == self.strand[i] &&
      self.at[k] < self.at[i] &&
      self.cause[k] != self.cause[i]
    )
  ) &&
  !(self.apart is Some(apart) &&
  apart.seats.apart(apart.rules[i], apart.rules[k]))
}

///|
/// Whether the numbers alone tell it of every two.
pub fn Places::even(self : Places) -> Bool {
  self.apart is None
}

///|
/// The same, where of some of the rules that have their turns here it is not said which is first. `rules`: of each turn
/// the name of its rule. This is rare, and then every two are asked for by themselves.
pub fn Places::but_for(
  self : Places,
  seats : Seats,
  rules : Array[String],
) -> Places {
  if seats.even() {
    return self
  }
  let there : Map[String, Int32] = Map([])
  for name in rules {
    there[name] = there.get(name).unwrap_or(0) + 1
  }
  let any = seats.apart
    .keys()
    .any(two => {
      if two.0 == two.1 {
        there.get(two.0) is Some(n) && n > 1
      } else {
        there.contains(two.0) && there.contains(two.1)
      }
    })
  if any {
    { ..self, apart: Some({ seats, rules, }), }
  } else {
    self
  }
}

///|
/// Whether nothing is said of the two, which are not one.
pub fn Places::unsaid(self : Places, i : Int32, k : Int32) -> Bool {
  i != k && !self.finds(i, k) && !self.finds(k, i)
}

///|
/// Those of them that have another among them of which nothing says whether it is first.
pub fn Places::with_another(self : Places, all : Array[Int32]) -> Array[Int32] {
  guard all is [_, _, ..] else { return [] }
  if !self.even() {
    return all.filter(i => all.iter().any(k => self.unsaid(i, k)))
  }
  let mut free = false
  let at_place : Map[Int32, Int32] = Map([])
  let in_strand : Map[Int32, Int32] = Map([])
  let of_cause : Map[(Int32, Int32), Int32] = Map([])
  let more = (so_many : Map[Int32, Int32], by : Int32) => {
    so_many[by] = so_many.get(by).unwrap_or(0) + 1
  }
  for i in all {
    if self.place[i] < 0 {
      free = true
    } else {
      more(at_place, self.place[i])
      more(in_strand, self.strand[i])
      let by = (self.strand[i], self.cause[i])
      of_cause[by] = of_cause.get(by).unwrap_or(0) + 1
    }
  }
  all.filter(i => {
    free ||
    at_place[self.place[i]] > in_strand[self.strand[i]] ||
    of_cause[(self.strand[i], self.cause[i])] > 1
  })
}

///|
/// Where nothing is said of any of so many.
pub fn Places::none(n : Int32) -> Places {
  Places::of(Array::make(n, None))
}

///|
pub fn Places::of(turns : Array[Said?]) -> Places {
  let n = turns.length()
  let none = () => Array::make(n, -1)
  let places = {
    place: none(),
    strand: none(),
    at: none(),
    cause: none(),
    apart: None,
  }
  let causes : Map[@plan.RowKey, Int32] = Map([])
  let placed : Array[(Int32, Said)] = []
  let mut alone = 0
  for i, said in turns {
    guard said is Some(said) else { continue }
    let told = said.strand >= 0 &&
      said.cause is Some(_) &&
      said.by.iter().all(one => one.0 is (Null | Int(_) | Bool(_) | Text(_)))
    // One that cannot be compared with any other of its place is in a strand of its own.
    if told {
      placed.push((i, said))
    } else {
      alone -= 1
      placed.push((i, { ..said, strand: alone, }))
    }
    places.cause[i] = match said.cause {
      Some(row) => causes.get_or_init(row, () => causes.length())
      None => -2 - i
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
/// Those of one strand by when their turns come. Nought where nothing tells them apart, but for the ones that have one
/// cause: of these it is never said, even where they go by two columns that differ in that row.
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
    let c = compare(one.0, other.by[n].0)
    if c != 0 {
      return if one.1 { c } else { -c }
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
/// Those of one strand, as they get their turns.
priv struct Strand {
  /// Those that stand at one, by where that is.
  all : Array[Array[Int32]]
  /// How many of these have not had their turn, the first of which that is so, and up to where they may have it.
  left : Array[Int32]
  mut first : Int32
  mut open : Int32
}

///|
/// Who may have his turn now and could not before. That is whoever stands first; and behind him those that the same row
/// has caused, for of these it is not said that they wait for him.
fn Strand::next(self : Strand, places : Places) -> Array[Int32] {
  let out = []
  while self.first < self.all.length() && self.left[self.first] == 0 {
    self.first += 1
  }
  while self.open < self.all.length() &&
        places.cause[self.all[self.open][0]] ==
        places.cause[self.all[self.first][0]] {
    out.append(self.all[self.open])
    self.open += 1
  }
  out
}

///|
/// A line in which each comes after those that are said to be before it, and else as they are numbered: always the first
/// of all that may have their turn now.
pub fn Places::line(self : Places) -> Array[Int32] {
  let strands : Array[Strand] = []
  // Of each place its strands, and how many have not had their turn.
  let of_place : Array[Array[Strand]] = []
  let left : Array[Int32] = []
  // The greatest is given back first.
  let ready : @priority_queue.PriorityQueue[Int32] = @priority_queue.PriorityQueue([],
  )
  for i, place in self.place {
    if place < 0 {
      ready.push(-i)
      continue
    }
    while left.length() <= place {
      left.push(0)
      of_place.push([])
    }
    left[place] += 1
    while strands.length() <= self.strand[i] {
      strands.push({ all: [], left: [], first: 0, open: 0, })
    }
    let strand = strands[self.strand[i]]
    if strand.all is [] {
      of_place[place].push(strand)
    }
    while strand.all.length() <= self.at[i] {
      strand.all.push([])
      strand.left.push(0)
    }
    strand.all[self.at[i]].push(i)
    strand.left[self.at[i]] += 1
  }
  let open = (all : Array[Strand]) => {
    for strand in all {
      for i in strand.next(self) {
        ready.push(-i)
      }
    }
  }
  if of_place is [all, ..] {
    open(all)
  }
  let line = []
  while ready.pop() is Some(next) {
    let i = -next
    line.push(i)
    let place = self.place[i]
    guard place >= 0 else { continue }
    let strand = strands[self.strand[i]]
    strand.left[self.at[i]] -= 1
    left[place] -= 1
    if left[place] > 0 {
      open([strand])
    } else if place + 1 < of_place.length() {
      open(of_place[place + 1])
    }
  }
  line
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
    guard by.1 == other.1 else { return Some(OneIsTurned) }
    guard by.0 != other.0 else { continue }
    guard (kind_of(by.0), kind_of(other.0)) is (Some(x), Some(y)) && x == y else {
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
