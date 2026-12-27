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
  /// Where the four above are told by a number for each, these numbers. Then a layer with thousands of turns need not ask
  /// for every two of them.
  fn numbers(Self) -> Numbers? = _
}

///|
impl Standing with fn numbers(_) {
  None
}

///|
/// By which it is told of any two turns how they stand to each other. Each is one turn, and may come with any other.
/// `i` finds `k` where the places say so, and two of which nothing is said are twins where they are in one lot.
pub(all) struct Numbers {
  places : Places
  /// The lots each is in with others that do the same for the same row. One that has no other like it, of which nothing
  /// is said, is in none.
  lots : Array[Array[Int32]]
}

///|
/// Who may write and take away what. It only ever grows: what may have been done may have been done, also where more
/// is known later.
pub struct Layer {
  priv facts : Facts
  /// By column, who may write it in a row that is there, and what.
  priv writes : Map[(String, String), Map[Int32, Loose]]
  /// Who may take a row away.
  priv removes : Map[Int32, Unit]
  /// The same, sorted by the numbers of the turns, where these have any.
  priv sorted : Sorted?
}

///|
/// What is written and taken away, so that it need not be asked of everybody who does so whether a turn finds him.
priv struct Sorted {
  numbers : Numbers
  writes : Map[(String, String), Written]
  removes : Array[First]
}

///|
/// What is written into one column.
priv struct Written {
  /// Whatever is written, and in each strand the first who writes it.
  what : Array[(Loose, First)]
  /// In each strand the first who writes anything, and how many do so there because of one row.
  who : Array[First]
  of_cause : Map[(Int32, Int32), Int32]
  /// How many write it at all, and how many of which nothing is said.
  mut all : Int32
  mut free : Int32
  /// What is written by all of a lot, and by those of it that are at one place, in one strand, or caused by one row in
  /// one strand.
  by_lot : Map[InLot, Loose]
  strands : Map[(Int32, Int32), Array[Int32]]
}

///|
#derive(Eq, Hash)
priv enum InLot {
  All(Int32)
  Free(Int32)
  Strand(Int32, Int32)
  Cause(Int32, Int32, Int32)
}

///|
/// Who comes first of some that are in one strand. Of two that one row has caused it is not said, and so the first of
/// those that another row has caused is kept as well.
priv struct First {
  place : Int32
  strand : Int32
  mut at : Int32
  mut cause : Int32
  mut other : (Int32, Int32)?
}

///|
fn First::of(places : Places, i : Int32) -> First {
  {
    place: places.place[i],
    strand: places.strand[i],
    at: places.at[i],
    cause: places.cause[i],
    other: None,
  }
}

///|
fn First::put(self : First, places : Places, i : Int32) -> Unit {
  let at = places.at[i]
  let cause = places.cause[i]
  if cause == self.cause {
    if at < self.at {
      self.at = at
    }
  } else if at < self.at {
    self.other = Some((self.at, self.cause))
    self.at = at
    self.cause = cause
  } else if !(self.other is Some((other, _)) && other <= at) {
    self.other = Some((at, cause))
  }
}

///|
/// Whether `i` finds any of these.
fn First::is_found(self : First, places : Places, i : Int32) -> Bool {
  self.place >= 0 &&
  (
    self.place < places.place[i] ||
    (
      self.strand == places.strand[i] &&
      (
        (self.at < places.at[i] && self.cause != places.cause[i]) ||
        (
          self.other is Some((at, cause)) &&
          at < places.at[i] &&
          cause != places.cause[i]
        )
      )
    )
  )
}

///|
/// Puts him to those of his strand.
fn put_first(all : Array[First], places : Places, i : Int32) -> Unit {
  match all.iter().find_first(one => one.strand == places.strand[i]) {
    Some(one) => one.put(places, i)
    None => all.push(First::of(places, i))
  }
}

///|
/// `standing`: of turns that have numbers, these.
pub fn Layer::new(facts : Facts, standing? : &Standing) -> Layer {
  Layer::{ facts, writes: Map([]), removes: Map([]), sorted: None, }.copy(
    standing?,
  )
}

///|
/// For the next round. `standing`: how the turns stand to each other then.
pub fn Layer::copy(self : Layer, standing? : &Standing) -> Layer {
  let writes = Map([])
  for at, all in self.writes {
    writes[at] = all.copy()
  }
  let sorted : Sorted? = match standing {
    Some(standing) if standing.numbers() is Some(numbers) => {
      let sorted : Sorted = { numbers, writes: Map([]), removes: [], }
      for at, all in writes {
        for i, what in all {
          sorted.write(at, i, what, true)
        }
      }
      for i, _ in self.removes {
        put_first(sorted.removes, numbers.places, i)
      }
      Some(sorted)
    }
    _ => None
  }
  { ..self, writes, removes: self.removes.copy(), sorted, }
}

///|
/// `new`: until now it has written nothing there.
fn Sorted::write(
  self : Sorted,
  at : (String, String),
  i : Int32,
  what : Loose,
  new : Bool,
) -> Unit {
  let places = self.numbers.places
  let into = self.writes.get_or_init(at, () => {
    what: [],
    who: [],
    of_cause: Map([]),
    all: 0,
    free: 0,
    by_lot: Map([]),
    strands: Map([]),
  })
  let strand = places.strand[i]
  let cause = places.cause[i]
  match
    into.what.iter().find_first(one => one.1.strand == strand && one.0 == what) {
    Some(one) => one.1.put(places, i)
    None => into.what.push((what, First::of(places, i)))
  }
  if new {
    put_first(into.who, places, i)
    let by = (strand, cause)
    into.of_cause[by] = into.of_cause.get(by).unwrap_or(0) + 1
    into.all += 1
    if strand < 0 {
      into.free += 1
    }
  }
  let add = (by : InLot) => {
    into.by_lot[by] = into.by_lot.get(by).unwrap_or(Kept).or(what)
  }
  for lot in self.numbers.lots[i] {
    add(All(lot))
    if strand < 0 {
      add(Free(lot))
    } else {
      add(Strand(lot, strand))
      add(Cause(lot, strand, cause))
      let strands = into.strands.get_or_init((lot, places.place[i]), () => [])
      if !strands.contains(strand) {
        strands.push(strand)
      }
    }
  }
}

///|
/// What those write of which `i` finds what they have done.
fn Written::found(self : Written, numbers : Numbers, i : Int32) -> Loose {
  let places = numbers.places
  let mut out : Loose = Kept
  for one in self.what {
    if one.1.is_found(places, i) {
      out = out.or(one.0)
    }
  }
  for lot in numbers.lots[i] {
    let of = (by : InLot) => out = out.or(self.by_lot.get(by).unwrap_or(Kept))
    if places.place[i] < 0 {
      of(All(lot))
      continue
    }
    of(Free(lot))
    of(Cause(lot, places.strand[i], places.cause[i]))
    for strand in self.strands.get((lot, places.place[i])).unwrap_or([]) {
      if strand != places.strand[i] {
        of(Strand(lot, strand))
      }
    }
  }
  out
}

///|
/// Whether any other writes it that is not said to come after `i`. `also`: `i` writes it as well.
fn Written::by_another(
  self : Written,
  places : Places,
  i : Int32,
  also : Bool,
) -> Bool {
  let mine = if also { 1 } else { 0 }
  if places.place[i] < 0 {
    return self.all > mine
  }
  self.free > 0 ||
  self.of_cause.get((places.strand[i], places.cause[i])).unwrap_or(0) > mine ||
  self.who
  .iter()
  .any(one => {
    one.is_found(places, i) ||
    (one.place == places.place[i] && one.strand != places.strand[i])
  })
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
          let was = who.get(i).unwrap_or(Kept)
          let now = was.or(what)
          if self.sorted is Some(sorted) && now != was {
            sorted.write((row.entity, column), i, now, !who.contains(i))
          }
          who[i] = now
        }
      }
      There(_) =>
        if all.iter().any(d => d.act is Goes) && !self.removes.contains(i) {
          self.removes[i] = ()
          if self.sorted is Some(sorted) {
            put_first(sorted.removes, sorted.numbers.places, i)
          }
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
  if self.layer.sorted is Some(sorted) {
    guard sorted.writes.get((entity, column)) is Some(written) else {
      return out
    }
    return written.found(sorted.numbers, self.i)
  }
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
  if self.layer.sorted is Some(sorted) {
    guard sorted.writes.get((entity, column)) is Some(written) else {
      return false
    }
    return written.by_another(
      sorted.numbers.places,
      self.i,
      self.layer.writes.get((entity, column)) is Some(who) &&
      who.contains(self.i),
    )
  }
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
  if self.layer.sorted is Some(sorted) {
    return sorted.removes
      .iter()
      .any(one => one.is_found(sorted.numbers.places, self.i))
  }
  self.layer.removes.keys().any(k => standing.finds(self.i, k))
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
  // Of whom nothing is said and who has nobody like it, nobody comes after it.
  if self.layer.sorted is Some({ numbers: { places, lots, }, .. }) &&
    places.place[maker] < 0 &&
    lots[maker] is [] {
    return []
  }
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
/// The rows that the turns of a layer may make, and the keys they may change, as far as it has been told what each may
/// do. Whoever does neither is nothing to the others here.
pub struct Making {
  /// In the order in which they are listed.
  priv who : Array[Int32]
  priv makes : Array[(Array[Coming], Array[Coming], Array[(Place, Taker)])?]
}

///|
/// `mays`: what each may do.
pub fn Making::of(mays : Array[May]) -> Making {
  let out : Making = { who: [], makes: Array::make(mays.length(), None), }
  for i, may in mays {
    out.tell(i, may)
  }
  out
}

///|
/// From now on this is what it may do.
pub fn Making::tell(self : Making, i : Int32, may : May) -> Unit {
  let keys : Array[(Place, Taker)] = []
  for at, all in may.does {
    guard at is Key(_, _, _) else { continue }
    for d in all {
      if d.act is Rekeys {
        keys.push((at, d.takes_it()))
      }
    }
  }
  let made = may.came is [_, ..] || keys is [_, ..]
  if made != (self.makes[i] is Some(_)) {
    let at = match self.who.binary_search(i) {
      Ok(at) | Err(at) => at
    }
    if made {
      self.who.insert(at, i)
    } else {
      ignore(self.who.remove(at))
    }
  }
  self.makes[i] = if made {
    Some((may.came, may.came.map(one => { ..one, said: true, }), keys))
  } else {
    None
  }
}

///|
/// The rows that the others may make, those of whoever is found marked as said, and the keys that rows may have come to
/// have or left by the turn of `i`. `place`: where each has its turn as they are gone through.
pub fn Making::found_by(
  self : Making,
  standing : &Standing,
  place : Array[Int32],
  i : Int32,
  handed : Array[Coming],
) -> (Array[Coming], Array[(Place, Taker)]) {
  let coming = handed.copy()
  let keyed : Array[(Place, Taker)] = []
  for j in self.who {
    guard j != i && self.makes[j] is Some((came, found, keys)) else { continue }
    if standing.finds(i, j) {
      keyed.append(keys)
      coming.append(found)
    } else if standing.twins(i, j) {
      keyed.append(keys)
      if place[j] < place[i] {
        coming.append(found)
      }
    } else if !standing.comes_after(i, j) {
      coming.append(came)
    }
  }
  if self.makes[i] is Some((_, _, keys)) && standing.twins(i, i) {
    keyed.append(keys)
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
