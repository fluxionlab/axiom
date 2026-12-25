// Where any of many secrets stands in a text. Who uses an application chooses its secrets and much of
// what an error says. To look for one secret after another, from every place on, takes the product of
// the two lengths, and on js nothing else runs in the meantime. And the secrets may be all the rows
// that a handler has read, so that nothing is kept for each of them.
//
// So it is the text of which every part is made ready to be found (its suffix automaton), and each
// secret is followed in it for as far as it goes. Where there are many texts, as in JSON, they are
// looked through as one: each secret is followed once, and not once for each text.

///|
/// The unit between two texts, which is in no secret.
const BETWEEN : Int32 = -1

///|
/// The units of all `texts`.
fn units_of(texts : ArrayView[String]) -> Array[Int32] {
  let units = []
  for i, text in texts {
    if i > 0 {
      units.push(BETWEEN)
    }
    for unit in text.code_units() {
      units.push(unit.to_int())
    }
  }
  units
}

///|
/// What has been done to find secrets, for the tests.
/// An `Int64` is made anew on js for each step.
priv struct Steps {
  /// Grows with the length of the texts, whatever is in them.
  mut taken : Double
  /// How many nodes were made. Grows with the length of what is looked through alone.
  mut nodes : Double
}

///|
/// Which node a unit leads to from another one. A table of numbers alone: a `Map` with pairs for keys
/// makes something new for each time it is asked, and takes most of the time of a search.
priv struct Ways {
  mut from : FixedArray[Int32]
  mut units : FixedArray[Int32]
  /// -1 where nothing is.
  mut to : FixedArray[Int32]
  mut count : Int32
}

///|
fn Ways::new(size : Int32) -> Ways {
  {
    from: FixedArray::make(size, 0),
    units: FixedArray::make(size, 0),
    to: FixedArray::make(size, -1),
    count: 0,
  }
}

///|
/// Where the way is in the table, or where there is room for it. The size is a power of two, of which
/// no more than half is used.
fn Ways::place(self : Ways, from : Int32, unit : Int32) -> Int32 {
  let last = self.to.length() - 1
  let mixed = (from * 0x2545F491 + unit) * 0x61C88647
  let mut at = (mixed ^ (mixed >> 15)) & last
  while self.to[at] != -1 && !(self.from[at] == from && self.units[at] == unit) {
    at = (at + 1) & last
  }
  at
}

///|
/// Whether it was not there before.
fn Ways::set(self : Ways, from : Int32, unit : Int32, to : Int32) -> Bool {
  let at = self.place(from, unit)
  if self.to[at] != -1 {
    self.to[at] = to
    return false
  }
  self.from[at] = from
  self.units[at] = unit
  self.to[at] = to
  self.count += 1
  if self.count * 2 > self.to.length() {
    let more = Ways::new(self.to.length() * 2)
    for at, to in self.to {
      if to != -1 {
        ignore(more.set(self.from[at], self.units[at], to))
      }
    }
    self.from = more.from
    self.units = more.units
    self.to = more.to
  }
  true
}

///|
/// The parts of a text. A node has all those that end at the same places of it, of which each is the
/// end of the longest one. There are fewer than two nodes, and three ways between them, for each unit
/// of the text.
priv struct Search {
  text : Array[Int32]
  /// The length of the longest part of the node.
  lengths : Array[Int32]
  /// The node of the longest end of these parts that ends at more places, or -1.
  links : Array[Int32]
  /// One of the places where they end.
  ends : Array[Int32]
  /// A way to another node, which most have one of, or -1.
  units : Array[Int32]
  ways : Array[Int32]
  /// The other ways, and which units they have: the last one of each node, and the one before each.
  more : Ways
  last_more : Array[Int32]
  more_units : Array[Int32]
  more_before : Array[Int32]
  /// The node of all that is before each place.
  before : Array[Int32]
  /// The length of the longest secret that is one of the parts and may stand anywhere, or 0.
  anywhere : Array[Int32]
  /// The same of those that must not stand next to a digit, or to a letter, as far as what comes
  /// before them goes.
  numbers : Array[Int32]
  words : Array[Int32]
  /// How the longest part has to stand if it is a secret. What comes before it is not the same at all
  /// of its places, as it is for the shorter ones.
  longest : Map[Int32, Stands]
  steps : Steps
}

///|
fn Search::new(text : Array[Int32], steps : Steps) -> Search {
  let search : Search = {
    text,
    lengths: [],
    links: [],
    ends: [],
    units: [],
    ways: [],
    more: Ways::new(16),
    last_more: [],
    more_units: [],
    more_before: [],
    before: [],
    anywhere: [],
    numbers: [],
    words: [],
    longest: Map([]),
    steps,
  }
  let mut last = search.add_node(length=0, link=-1, end=0)
  for at in 0..<text.length() {
    last = search.add_unit(last, text[at], at + 1)
    search.before.push(last)
  }
  search
}

///|
fn Search::add_node(
  self : Search,
  length~ : Int32,
  link~ : Int32,
  end~ : Int32,
) -> Int32 {
  self.steps.nodes += 1.0
  self.lengths.push(length)
  self.links.push(link)
  self.ends.push(end)
  self.units.push(0)
  self.ways.push(-1)
  self.last_more.push(-1)
  self.anywhere.push(0)
  self.numbers.push(0)
  self.words.push(0)
  self.lengths.length() - 1
}

///|
fn Search::next(self : Search, node : Int32, unit : Int32) -> Int32? {
  self.steps.taken += 1.0
  if self.ways[node] == -1 {
    None
  } else if self.units[node] == unit {
    Some(self.ways[node])
  } else if self.last_more[node] == -1 {
    None
  } else {
    let to = self.more.to[self.more.place(node, unit)]
    if to == -1 {
      None
    } else {
      Some(to)
    }
  }
}

///|
fn Search::set_next(
  self : Search,
  node : Int32,
  unit : Int32,
  next : Int32,
) -> Unit {
  if self.ways[node] == -1 || self.units[node] == unit {
    self.units[node] = unit
    self.ways[node] = next
    return
  }
  if self.more.set(node, unit, next) {
    self.more_units.push(unit)
    self.more_before.push(self.last_more[node])
    self.last_more[node] = self.more_units.length() - 1
  }
}

///|
/// Adds all parts that end with the next unit of the text. `last` is the node of what is before it,
/// and the node of what is before `end` is given back.
fn Search::add_unit(
  self : Search,
  last : Int32,
  unit : Int32,
  end : Int32,
) -> Int32 {
  let added = self.add_node(length=self.lengths[last] + 1, link=0, end~)
  let mut node = last
  while node != -1 {
    if self.next(node, unit) is Some(next) {
      self.links[added] = self.part_after(node, unit, next)
      break
    }
    self.set_next(node, unit, added)
    node = self.links[node]
  }
  added
}

///|
/// The node of what `node` and `unit` are together, which is taken out of `next` where that also has
/// longer parts, as those do not end at the place that is being added.
fn Search::part_after(
  self : Search,
  node : Int32,
  unit : Int32,
  next : Int32,
) -> Int32 {
  let length = self.lengths[node] + 1
  if self.lengths[next] == length {
    return next
  }
  let part = self.add_node(length~, link=self.links[next], end=self.ends[next])
  if self.ways[next] != -1 {
    self.set_next(part, self.units[next], self.ways[next])
  }
  let mut way = self.last_more[next]
  while way != -1 {
    self.steps.taken += 1.0
    let unit = self.more_units[way]
    self.set_next(part, unit, self.more.to[self.more.place(next, unit)])
    way = self.more_before[way]
  }
  let mut node = node
  while node != -1 && self.next(node, unit) == Some(next) {
    self.set_next(node, unit, part)
    node = self.links[node]
  }
  self.links[next] = part
  part
}

///|
/// Whether the first units of `secret`, so many of them, are in the text.
fn Search::begins(self : Search, secret : String, length : Int32) -> Bool {
  let mut node = 0
  for at in 0..<length {
    guard self.next(node, secret.code_unit_at(at).to_int()) is Some(next) else {
      return false
    }
    node = next
  }
  true
}

///|
/// Notes `secret` if it is in the text.
fn Search::note(self : Search, secret : String, stands : Stands) -> Unit {
  let length = secret.length()
  if length > self.text.length() {
    return
  }
  let mut node = 0
  for unit in secret.code_units() {
    guard self.next(node, unit.to_int()) is Some(next) else { return }
    node = next
  }
  if stands is Anywhere {
    self.anywhere[node] = larger(self.anywhere[node], length)
  } else if length == self.lengths[node] {
    self.longest[node] = stands
  } else {
    self.note_after(node, length, stands, self.ends[node])
  }
}

///|
/// Notes for `node` a secret that ends at `end`, if it may stand after what is before it there.
fn Search::note_after(
  self : Search,
  node : Int32,
  length : Int32,
  stands : Stands,
  end : Int32,
) -> Unit {
  if stands.joins(self.text[end - length - 1]) {
    return
  }
  if stands is AsNumber {
    self.numbers[node] = larger(self.numbers[node], length)
  } else {
    self.words[node] = larger(self.words[node], length)
  }
}

///|
/// Gives every node what is noted for the ends of its parts. To be called once, when all is noted.
fn Search::spread(self : Search) -> Unit {
  // By their length, as a link leads to a node of shorter parts.
  let from = Array::make(self.text.length() + 2, 0)
  for length in self.lengths {
    from[length + 1] += 1
  }
  for length in 0..<=self.text.length() {
    from[length + 1] += from[length]
  }
  let nodes = Array::make(self.lengths.length(), 0)
  for node, length in self.lengths {
    nodes[from[length]] = node
    from[length] += 1
  }
  for node in nodes {
    self.steps.taken += 1.0
    let link = self.links[node]
    if link == -1 {
      continue
    }
    self.anywhere[node] = larger(self.anywhere[node], self.anywhere[link])
    self.numbers[node] = larger(self.numbers[node], self.numbers[link])
    self.words[node] = larger(self.words[node], self.words[link])
    if self.longest.get(link) is Some(stands) {
      self.note_after(node, self.lengths[link], stands, self.ends[node])
    }
  }
}

///|
/// Calls `found` with where the secrets stand: of those that end at one place with the longest, which
/// covers the others.
fn Search::each(self : Search, found : (Int32, Int32) -> Unit) -> Unit {
  self.spread()
  for at, node in self.before {
    self.steps.taken += 1.0
    let end = at + 1
    let mut length = self.anywhere[node]
    // The longest part is all that is before `end`, and nothing comes before that.
    let whole = self.longest.get(node)
    let next = if end < self.text.length() { self.text[end] } else { BETWEEN }
    if !AsNumber.joins(next) {
      length = larger(length, self.numbers[node])
      if whole is Some(AsNumber) {
        length = end
      }
    }
    if !AsWord.joins(next) {
      length = larger(length, self.words[node])
      if whole is Some(AsWord | AsList) {
        length = end
      }
    }
    if length > 0 {
      found(end - length, end)
    }
  }
}

///|
fn larger(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// Calls `found` with each place where `secret` stands in `text` (Knuth, Morris and Pratt).
fn find_long(
  text : Array[Int32],
  secret : String,
  stands : Stands,
  steps : Steps,
  found : (Int32, Int32) -> Unit,
) -> Unit {
  // For each number of first units, how many of them are also the last of these, and not all.
  let backs = FixedArray::make(secret.length() + 1, 0)
  let after = (same : Int32, unit : Int32) => {
    let mut same = same
    while same > 0 &&
          (
            same == secret.length() ||
            secret.code_unit_at(same).to_int() != unit
          ) {
      steps.taken += 1.0
      same = backs[same]
    }
    steps.taken += 1.0
    if secret.code_unit_at(same).to_int() == unit {
      same + 1
    } else {
      same
    }
  }
  for at in 1..<secret.length() {
    backs[at + 1] = after(backs[at], secret.code_unit_at(at).to_int())
  }
  let mut same = 0
  for at, unit in text {
    same = after(same, unit)
    if same == secret.length() {
      let start = at + 1 - same
      if !(start > 0 && stands.joins(text[start - 1])) &&
        !(at + 1 < text.length() && stands.joins(text[at + 1])) {
        found(start, at + 1)
      }
    }
  }
}

///|
/// `text` without the white space between the items of a list, and where in `text` each unit of it is.
/// What is between two words stays, as it is what tells them apart.
fn without_spaces(text : Array[Int32]) -> (Array[Int32], Array[Int32]) {
  let out = []
  let places = []
  let mut word = false
  let mut space = -1
  for at, unit in text {
    if unit is (' ' | '\n') {
      space = at
      continue
    }
    if space != -1 && word && is_of_word(unit) {
      out.push(text[space])
      places.push(space)
    }
    out.push(unit)
    places.push(at)
    word = is_of_word(unit)
    space = -1
  }
  (out, places)
}
