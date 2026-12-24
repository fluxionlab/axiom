// Where any of many texts stands in another one, in one pass over it (Aho and Corasick). Who uses an
// application chooses its secrets and much of what an error says: looking for one secret after
// another, from every place on, takes the product of the two lengths, and on js nothing else runs
// in the meantime.

///|
/// The texts that are looked for, as a tree of their code units. Node 0 is the start of all of them.
/// The node after another one is mostly the one it leads to, as a text is added at once; `more` has
/// the others, of which there is at most one for each text.
priv struct Search {
  /// A longer text is not in the tree.
  longest : Int32
  /// The unit that leads to the node.
  units : Array[UInt16]
  /// How many units lead to it.
  depths : Array[Int32]
  /// Whether the node leads to the one after it.
  goes_on : Array[Bool]
  more : Map[(Int32, UInt16), Int32]
  /// The node of the longest end of what leads to this one that also begins a text.
  back : Array[Int32]
  /// How the text that ends here has to stand, unless anywhere.
  ends : Map[Int32, Stands]
  /// The length of the longest text that ends here and may stand anywhere, or 0.
  anywhere : Array[Int32]
  /// The nearest node by `back`, this one included, that is in `ends`, or 0.
  bounded : Array[Int32]
  steps : Steps
}

///|
/// What has been done to find secrets. It grows with the length of the texts, whatever is in them.
priv struct Steps {
  mut taken : Int64
}

///|
fn Search::new(
  texts : Map[String, Stands],
  longest~ : Int32,
  steps~ : Steps,
) -> Search {
  let search : Search = {
    longest,
    units: [0],
    depths: [0],
    goes_on: [false],
    more: Map([]),
    back: [0],
    ends: Map([]),
    anywhere: [0],
    bounded: [0],
    steps,
  }
  let branches = []
  for text, stands in texts {
    if text.length() <= longest {
      search.add(text, stands, branches)
    }
  }
  search.link(branches)
  search
}

///|
fn Search::next(self : Search, node : Int32, unit : UInt16) -> Int32? {
  self.steps.taken += 1L
  if self.goes_on[node] && self.units[node + 1] == unit {
    Some(node + 1)
  } else {
    self.more.get((node, unit))
  }
}

///|
/// Notes in `branches` where the text leaves those that were added before, and to which node.
fn Search::add(
  self : Search,
  text : String,
  stands : Stands,
  branches : Array[(Int32, Int32)],
) -> Unit {
  let mut node = 0
  let mut added = false
  for unit in text.code_units() {
    if !added && self.next(node, unit) is Some(next) {
      node = next
      continue
    }
    let next = self.units.length()
    if node + 1 == next {
      self.goes_on[node] = true
    } else {
      self.more[(node, unit)] = next
      branches.push((node, next))
    }
    added = true
    self.units.push(unit)
    self.depths.push(self.depths[node] + 1)
    self.goes_on.push(false)
    self.back.push(0)
    self.anywhere.push(0)
    self.bounded.push(0)
    node = next
  }
  if stands is Anywhere {
    self.anywhere[node] = text.length()
  } else {
    self.ends[node] = stands
  }
}

///|
/// Goes over the nodes by their depth, as `back` leads to one that is less deep.
fn Search::link(self : Search, branches : Array[(Int32, Int32)]) -> Unit {
  branches.sort_by((a, b) => self.depths[a.0].compare(self.depths[b.0]))
  let mut branch = 0
  let mut level = [0]
  let mut depth = 0
  while !level.is_empty() {
    let deeper = []
    for node in level {
      if self.goes_on[node] {
        self.link_one(node, node + 1)
        deeper.push(node + 1)
      }
    }
    while branch < branches.length() && self.depths[branches[branch].0] == depth {
      let (node, next) = branches[branch]
      self.link_one(node, next)
      deeper.push(next)
      branch += 1
    }
    level = deeper
    depth += 1
  }
}

///|
fn Search::link_one(self : Search, node : Int32, next : Int32) -> Unit {
  let back = if node == 0 {
    0
  } else {
    self.after(self.back[node], self.units[next])
  }
  self.back[next] = back
  if self.anywhere[next] == 0 {
    self.anywhere[next] = self.anywhere[back]
  }
  self.bounded[next] = if self.ends.contains(next) {
    next
  } else {
    self.bounded[back]
  }
}

///|
/// The node that is reached from `node` by `unit`, or from the nearest one by `back`.
fn Search::after(self : Search, node : Int32, unit : UInt16) -> Int32 {
  let mut node = node
  while true {
    if self.next(node, unit) is Some(next) {
      return next
    }
    if node == 0 {
      return 0
    }
    node = self.back[node]
  }
  0
}

///|
/// Adds to `found` where the texts stand in `text`: of those that end at one place the longest,
/// which covers the others. With `places` it is only the units there that are read.
fn Search::find(
  self : Search,
  text : String,
  places : Array[Int32]?,
  found : Array[(Int32, Int32)],
) -> Unit {
  let place = (at : Int32) => {
    match places {
      Some(places) => places[at]
      None => at
    }
  }
  let count = match places {
    Some(places) => places.length()
    None => text.length()
  }
  let mut node = 0
  for at in 0..<count {
    let last = place(at)
    node = self.after(node, text.code_unit_at(last))
    let mut length = self.anywhere[node]
    let mut bounded = self.bounded[node]
    // Many of these may end here and none stand as it has to, but not at many places. Before a digit
    // none is looked at. A number has no more than one point and one exponent, so that those that end
    // where digits do begin in the last few runs of them. The items of a list begin after a comma,
    // so that all of them fail only by what comes after the last one, and that ends the list. What
    // stands as a word is short.
    if last + 1 < text.length() && is_digit(text.code_unit_at(last + 1)) {
      bounded = 0
    }
    while bounded != 0 && self.depths[bounded] > length {
      self.steps.taken += 1L
      let start = place(at + 1 - self.depths[bounded])
      if self.ends[bounded].holds(text, start, last + 1) {
        length = self.depths[bounded]
      } else {
        bounded = self.bounded[self.back[bounded]]
      }
    }
    if length > 0 {
      found.push((place(at + 1 - length), last + 1))
    }
  }
}
