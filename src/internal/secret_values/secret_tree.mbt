// The other way to look for many secrets in one pass over a text: it is they that are made ready to
// be found (Aho and Corasick). For secrets that are not longer than the text, all together.

///|
/// Secrets as a tree of their units. Node 0 is the start of all of them. The node after another one
/// is mostly the one it leads to, as a secret is added at once; `more` has the others, of which there
/// is at most one for each secret.
priv struct Tree {
  /// How long the secrets are together.
  mut length : Int32
  /// The unit that leads to the node, and how many lead to it.
  units : Array[Int32]
  depths : Array[Int32]
  /// Whether the node leads to the one after it.
  goes_on : Array[Bool]
  more : Ways
  /// The ways in `more`, from which node and to which.
  branches : Array[(Int32, Int32)]
  /// The node of the longest end of what leads to this one that also begins a secret.
  back : Array[Int32]
  /// How the secret that ends here has to stand, unless anywhere.
  ends : Map[Int32, Stands]
  /// The length of the longest secret that ends here and may stand anywhere, or 0.
  anywhere : Array[Int32]
  /// The nearest node by `back`, this one included, that is in `ends`, or 0.
  bounded : Array[Int32]
  steps : Steps
}

///|
fn Tree::new(steps : Steps) -> Tree {
  {
    length: 0,
    units: [BETWEEN],
    depths: [0],
    goes_on: [false],
    more: Ways::new(16),
    branches: [],
    back: [0],
    ends: Map([]),
    anywhere: [0],
    bounded: [0],
    steps,
  }
}

///|
fn Tree::next(self : Tree, node : Int32, unit : Int32) -> Int32? {
  self.steps.taken += 1.0
  if self.goes_on[node] && self.units[node + 1] == unit {
    return Some(node + 1)
  }
  let to = self.more.to[self.more.place(node, unit)]
  if to == -1 {
    None
  } else {
    Some(to)
  }
}

///|
fn Tree::add(self : Tree, secret : String, stands : Stands) -> Unit {
  self.length += secret.length()
  let mut node = 0
  let mut added = false
  for unit in secret.code_units() {
    let unit = unit.to_int()
    if !added && self.next(node, unit) is Some(next) {
      node = next
      continue
    }
    let next = self.units.length()
    if node + 1 == next {
      self.goes_on[node] = true
    } else {
      ignore(self.more.set(node, unit, next))
      self.branches.push((node, next))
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
    self.anywhere[node] = secret.length()
  } else {
    self.ends[node] = stands
  }
}

///|
/// Goes over the nodes by their depth, as `back` leads to one that is less deep.
fn Tree::link(self : Tree) -> Unit {
  self.branches.sort_by((a, b) => self.depths[a.0].compare(self.depths[b.0]))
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
    while branch < self.branches.length() &&
          self.depths[self.branches[branch].0] == depth {
      let (node, next) = self.branches[branch]
      self.link_one(node, next)
      deeper.push(next)
      branch += 1
    }
    level = deeper
    depth += 1
  }
}

///|
fn Tree::link_one(self : Tree, node : Int32, next : Int32) -> Unit {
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
fn Tree::after(self : Tree, node : Int32, unit : Int32) -> Int32 {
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
/// Calls `found` with where the secrets stand in `text`: of those that end at one place with the
/// longest, which covers the others. To be called once, when all are added.
fn Tree::each(
  self : Tree,
  text : Array[Int32],
  found : (Int32, Int32) -> Unit,
) -> Unit {
  self.link()
  self.steps.keep(self.units.length())
  let mut node = 0
  for at, unit in text {
    node = self.after(node, unit)
    let end = at + 1
    let next = if end < text.length() { text[end] } else { BETWEEN }
    let mut length = self.anywhere[node]
    let mut bounded = self.bounded[node]
    // Many of these may end here and none stand as it has to, but not at many places. Before a digit
    // none is looked at. A number has no more than one point and one exponent, so that those that end
    // where digits do begin in the last few runs of them. The items of a list begin after a comma,
    // so that all of them fail only by what comes after the last one, and that ends the list. What
    // stands as a word is short.
    if is_digit(next) {
      bounded = 0
    }
    while bounded != 0 && self.depths[bounded] > length {
      self.steps.taken += 1.0
      let start = end - self.depths[bounded]
      let stands = self.ends[bounded]
      if !stands.joins(next) && !(start > 0 && stands.joins(text[start - 1])) {
        length = self.depths[bounded]
      } else {
        bounded = self.bounded[self.back[bounded]]
      }
    }
    if length > 0 {
      found(end - length, end)
    }
  }
}
