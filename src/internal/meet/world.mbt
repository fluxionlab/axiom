// The rows of a dispatch that has not been: each is a name for what it is reached by. A world says
// which of them are one row and what else is taken to hold; where it does not say, it is asked, and
// both answers are gone through.

///|
/// Something that has to be the one or the other.
priv enum Choice {
  /// These two are the same: two rows, or two values.
  Same(String, String)
  /// The first is less than the second.
  Less(String, String)
  /// There is such a row when this layer begins.
  Stands(String, Int32)
}

///|
/// Whether it is about something of which not even is known what it is.
fn Choice::unknown(self : Choice) -> Bool {
  match self {
    Same(a, b) | Less(a, b) => is_any(a) || is_any(b)
    Stands(a, _) => is_any(a)
  }
}

///|
fn Choice::text(self : Choice) -> String {
  match self {
    Same(a, b) => "\{a} = \{b}"
    Less(a, b) => "\{a} < \{b}"
    Stands(a, layer) => "\{a} is there@\{layer}"
  }
}

///|
/// Something that is so, in whatever world: a condition, and the rows it speaks of. With neither it speaks of the
/// payload.
priv struct Must {
  cond : @plan.Ast
  host : (@plan.RowKey, Int32)?
  event : (@plan.RowKey, Int32)?
}

///|
priv struct World {
  program : Facts
  me : Array[(String, String, String)]
  parent : Map[String, String]
  /// These two only ever grow, and what stands in them is so in every world: all copies have the same.
  consts : Map[String, @plan.Value]
  /// The short names of what is told by long ones, and back; all copies have the same.
  short_of : Map[String, String]
  long_of : Map[String, String]
  /// What a name is reached by: the row, and the column with the layer it is asked in.
  kids : Map[String, (String, String)]
  kid_of : Map[(String, String), String]
  /// The same by the row. Worlds have the lists in common.
  under : Map[String, @list.List[String]]
  /// Of two names whether they are one, where that is certain: it stays so whatever else is said.
  sure : Map[(String, String), Bool]
  /// Those of which it could not be told when it was asked last.
  unsure : Map[(String, String), Unit]
  /// The rows there are names for, and of which entity each is.
  rows : Map[String, String]
  /// It is certain that there is something.
  some : Map[String, Unit]
  /// What a state or a choice can be.
  domain : Map[String, Array[String]]
  /// By entity the first layer in which a row of it may be removed, or go along with one that is. Never written to.
  takes : Map[String, Int32]
  /// The keys that two rows may have for a while. Never written to.
  twice : Map[(String, Int32), Twice]
  /// In which layer it was born, and the last one in which it can have been.
  born : Map[String, Int32]
  latest : Map[String, Int32]
  /// Two names that are said not to be one, both ways round, each by the name it has by now.
  apart : Map[(String, String), Unit]
  atoms : Array[(Choice, Bool)]
  /// What has a name because of what it is made of: what is done, with which parts, and the name. What
  /// is made of the same has the same name, also where the parts have come to be one only later. No
  /// array in it is ever written to.
  terms : Map[String, Array[(Array[String], String)]]
  /// The names of keys and of groups, told by what they are made of.
  names : Map[String, Array[String]]
  musts : Array[Must]
  /// Which of them have been written down, by what they come of.
  must_of : Map[String, Unit]
  /// How often a name that had been spoken of before has been said to be another. As long as that has not
  /// happened again, what is laid out below is as it was.
  mut turned : Int32
  /// What has caused a rule, by its piece, and whole rows as a layer has found them; each with what `turned` was
  /// then. Nobody ever writes into one.
  stands : Map[String, (Stand, Int32)]
  whole : Map[(String, Int32), (@plan.Cells, Int32)]
  /// What has been taken to hold, one after the other.
  said : Array[(Choice, Bool)]
  wants : Array[Choice]
  /// What a rule goes by of which it is not known what that is. Then nothing can be said of the pair.
  strange : Array[String]
  mut dead : Bool
  /// How much has been looked at so far, in this world and in all that come of it: see `most_steps`.
  steps : Ref[Int32]
}

///|
fn World::new(
  program : Facts,
  takes : Map[String, Int32],
  twice : Map[(String, Int32), Twice],
) -> World {
  {
    program,
    takes,
    twice,
    me: [],
    parent: Map([]),
    consts: Map([]),
    short_of: Map([]),
    long_of: Map([]),
    kids: Map([]),
    kid_of: Map([]),
    under: Map([]),
    sure: Map([]),
    unsure: Map([]),
    rows: Map([]),
    some: Map([]),
    domain: Map([]),
    born: Map([]),
    latest: Map([]),
    apart: Map([]),
    steps: Ref(0),
    atoms: [],
    terms: Map([]),
    names: Map([]),
    musts: [],
    must_of: Map([]),
    turned: 0,
    stands: Map([]),
    whole: Map([]),
    said: [],
    wants: [],
    strange: [],
    dead: false,
  }
}

///|
/// The references that may be part of a way from an entity back to itself.
fn round(program : @plan.Program) -> Map[(String, String), Unit] {
  let all : Array[(String, String, String)] = []
  for entity in program.entities {
    for column in entity.columns {
      if column.how is Link && column.ty.points_to() is Some(to) {
        all.push((entity.name, column.name, to))
      }
    }
  }
  let out = Map([])
  for one in all {
    let been = [one.2]
    for i = 0; i < been.length(); i = i + 1 {
      for next in all {
        if next.0 == been[i] && !been.contains(next.2) {
          been.push(next.2)
        }
      }
    }
    if been.contains(one.0) {
      out[(one.0, one.1)] = ()
    }
  }
  out
}

///|
/// Whether some row would come back to itself by the references. There is no such row: what a row points at
/// is told when it is made, and never changes; and it has its id only then. So whoever is pointed at was
/// made before whoever points at it. That is so for the rows of a decision as well, where one is given
/// the id of another: the id is had for what the other holds (`Ctx::numbered`).
fn World::goes_round(self : World) -> Bool {
  guard !self.program.round.is_empty() else { return false }
  let to : Map[String, Array[String]] = Map([])
  for name, kid in self.kids {
    let row = self.find(kid.0)
    guard self.rows.get(row) is Some(entity) &&
      self.program.round.contains((entity, kid.1)) else {
      continue
    }
    let at = self.find(name)
    if !at.has_prefix("=") {
      to.get_or_init(row, () => []).push(at)
    }
  }
  // Those that point at nobody who is left are taken out, until there are none.
  for more = true; more; {
    let done = []
    for row, all in to {
      if !all.iter().any(at => to.contains(at)) {
        done.push(row)
      }
    }
    for row in done {
      to.remove(row)
    }
    continue !(done is [])
  }
  !to.is_empty()
}

///|
fn World::copy(self : World) -> World {
  self.steps.val += self.parent.length() +
    self.kids.length() +
    self.rows.length() +
    self.apart.length() +
    self.sure.length() +
    self.unsure.length() +
    self.atoms.length()
  {
    ..self,
    me: self.me.copy(),
    parent: self.parent.copy(),
    kids: self.kids.copy(),
    kid_of: self.kid_of.copy(),
    under: self.under.copy(),
    sure: self.sure.copy(),
    unsure: self.unsure.copy(),
    rows: self.rows.copy(),
    some: self.some.copy(),
    domain: self.domain.copy(),
    born: self.born.copy(),
    latest: self.latest.copy(),
    apart: self.apart.copy(),
    atoms: self.atoms.copy(),
    terms: self.terms.copy(),
    musts: self.musts.copy(),
    must_of: self.must_of.copy(),
    stands: self.stands.copy(),
    whole: self.whole.copy(),
    said: self.said.copy(),
    wants: [],
    strange: [],
  }
}

///|
/// A copy that is only for trying whether two can be one. Of what is taken over as it is, `merge` and `settle` write
/// nothing: they say which names are one, and what follows from it for the rows.
fn World::trial(self : World) -> World {
  self.steps.val += self.parent.length() +
    self.kid_of.length() +
    self.rows.length() +
    self.apart.length()
  {
    ..self,
    parent: self.parent.copy(),
    kid_of: self.kid_of.copy(),
    under: self.under.copy(),
    rows: self.rows.copy(),
    born: self.born.copy(),
    latest: self.latest.copy(),
    apart: self.apart.copy(),
  }
}

///|
fn World::find(self : World, name : String) -> String {
  let mut at = name
  self.steps.val += 1
  while self.parent.get(at) is Some(up) {
    self.steps.val += 1
    at = up
  }
  at
}

///|
fn spelled(value : @plan.Value) -> String {
  match value {
    Null => "=null"
    Gone => "=gone"
    Text(s) => if s.has_prefix("?") || is_any(s) { s } else { "=\{s}" }
    Int(n) => "=\{n}"
    Bool(b) => "=\{b}"
    Real(x) => "=\{x}"
    // Whether two of these are the same is not told by how they are written, unless they are written alike.
    Many(_) | One(_) | Floats(_) => "?value \{@debug.to_string(value)}"
  }
}

///|
/// A short name for it, always the same: names are made of names, and would grow without end. `kind`:
/// what it has to begin with.
fn World::short(self : World, long : String, kind~ : String = "?") -> String {
  if long.length() < 16 {
    return long
  }
  if self.short_of.get(long) is Some(name) {
    return name
  }
  let name = "\{kind}~\{self.short_of.length()}~"
  self.short_of[long] = name
  self.long_of[name] = long
  name
}

///|
/// The name of a value: its own where it is one that is known.
fn World::name(self : World, value : @plan.Value) -> String {
  let s = spelled(value)
  if s.has_prefix("=") && !self.consts.contains(s) {
    self.consts[s] = value
  }
  s
}

///|
fn World::value(self : World, name : String) -> @plan.Value {
  let at = self.find(name)
  match self.consts.get(at) {
    Some(v) => v
    None => Text(at)
  }
}

///|
/// Says that the two are one, with all that follows from it.
fn World::merge(self : World, a : String, b : String) -> Unit {
  let left = [(a, b)]
  while left.pop() is Some((a, b)) {
    let a = self.find(a)
    let b = self.find(b)
    // Of what is not known nothing is said.
    guard a != b && !is_any(a) && !is_any(b) else { continue }
    // The one that stays: a value that is known, else the one that was there first.
    let (stays, goes) = if b.has_prefix("=") { (b, a) } else { (a, b) }
    if goes.has_prefix("=") {
      self.dead = true
      return
    }
    if self.apart.contains((goes, stays)) {
      self.dead = true
      return
    }
    self.parent[goes] = stays
    self.turned += 1
    let other = []
    for pair, _ in self.apart {
      self.steps.val += 1
      if pair.0 == goes {
        other.push(pair.1)
      }
    }
    for name in other {
      self.apart.remove((goes, name))
      self.apart.remove((name, goes))
      self.apart[(stays, name)] = ()
      self.apart[(name, stays)] = ()
    }
    // Nobody is no row, and two references that lead to nobody have nothing in common but that.
    if stays == "=null" {
      continue
    }
    if self.rows.get(goes) is Some(entity) && !self.rows.contains(stays) {
      self.rows[stays] = entity
    }
    match (self.born.get(goes), self.born.get(stays)) {
      (Some(x), Some(y)) if x != y => self.dead = true
      (Some(x), None) => self.born[stays] = x
      _ => ()
    }
    match (self.latest.get(goes), self.latest.get(stays)) {
      (Some(x), Some(y)) => if x < y { self.latest[stays] = x }
      (Some(x), None) => self.latest[stays] = x
      _ => ()
    }
    if self.born.get(stays) is Some(x) &&
      self.latest.get(stays) is Some(y) &&
      y < x {
      self.dead = true
    }
    // The same column of the same row is the same.
    if self.under.get(goes) is Some(theirs) {
      let mut mine = self.under.get(stays).unwrap_or(@list.List([]))
      for name in theirs {
        guard self.kids.get(name) is Some((_, tag)) else { continue }
        match self.kid_of.get((stays, tag)) {
          Some(other) =>
            if self.find(other) != self.find(name) {
              left.push((other, name))
            }
          None => {
            self.kid_of[(stays, tag)] = name
            mine = mine.prepend(name)
          }
        }
      }
      self.under[stays] = mine
      self.under.remove(goes)
    }
  }
}

///|
/// The parts as they are found now. Of a pair it does not matter which is first.
fn World::found(
  self : World,
  head : String,
  parts : Array[String],
) -> Array[String] {
  let out = parts.map(p => self.find(p))
  if head.has_prefix("pair ") {
    out.sort()
  }
  out
}

///|
/// The name of what is made of these; `true`: it had none before.
///
/// This is why nothing goes on without end. A place in a declaration that has been looked at once finds
/// the name it had, whatever has been said to be one since: its parts are found to be the same. So the
/// names there are in a world are no more than there are places to look at.
fn World::term(
  self : World,
  head : String,
  parts : Array[String],
) -> (String, Bool) {
  let parts = self.found(head, parts)
  let all = self.terms.get(head).unwrap_or([])
  for one in all {
    if self.found(head, one.0) == parts {
      return (self.find(one.1), false)
    }
  }
  let name = self.short("?\{head}(\{parts.join(", ")})")
  self.terms[head] = [..all, (parts, name)]
  (self.find(name), true)
}

///|
/// What has been said of it, if anything.
fn World::told_of(self : World, it : Choice) -> Bool? {
  if it.unknown() {
    return None
  }
  for one in self.atoms {
    match (one.0, it) {
      (Less(a, b), Less(x, y)) => {
        let a = self.find(a)
        let b = self.find(b)
        let x = self.find(x)
        let y = self.find(y)
        if a == x && b == y {
          return Some(one.1)
        }
        if one.1 && a == y && b == x {
          return Some(false)
        }
      }
      (Stands(a, l), Stands(x, m)) =>
        if l == m && self.find(a) == self.find(x) {
          return Some(one.1)
        }
      _ => ()
    }
  }
  if it is Less(a, b) {
    let a = self.find(a)
    let b = self.find(b)
    if a == b {
      return Some(false)
    }
    if (self.consts.get(a), self.consts.get(b)) is (Some(Int(p)), Some(Int(q))) {
      return Some(p < q)
    }
  }
  None
}

///|
/// Whether none of what has been said contradicts another.
fn World::atoms_agree(self : World) -> Bool {
  for i, one in self.atoms {
    if one.0 is Less(a, b) {
      let a = self.find(a)
      let b = self.find(b)
      if a == b && one.1 {
        return false
      }
      if (self.consts.get(a), self.consts.get(b))
        is (Some(Int(p)), Some(Int(q))) &&
        (p < q) != one.1 {
        return false
      }
    }
    for other in self.atoms[i + 1:] {
      let against = match (one.0, other.0) {
        (Less(a, b), Less(x, y)) => {
          let a = self.find(a)
          let b = self.find(b)
          let x = self.find(x)
          let y = self.find(y)
          (a == x && b == y && one.1 != other.1) ||
          (a == y && b == x && one.1 && other.1)
        }
        (Stands(a, l), Stands(x, m)) =>
          l == m &&
          one.1 != other.1 &&
          self.find(a) == self.find(x) &&
          self.find(a) != "=null"
        _ => false
      }
      if against {
        return false
      }
    }
  }
  true
}

///|
/// What follows from sums with a number that is known: `x + 1` is never `x`, and where `x + 1` is `y + 1`, `x`
/// is `y`. The names that hang together by such sums are lined up, each with how much more it is than the
/// first: two that are as much more are the same, one that is twice another number cannot be, and where one is
/// known all are. Whether anything has come of it.
fn World::differences(self : World) -> Bool {
  let beside : Map[String, Array[(String, Int64)]] = Map([])
  for op in ["Add", "Sub"] {
    for one in self.terms.get(op).unwrap_or([]) {
      guard one.0 is [x, y] else { continue }
      let x = self.find(x)
      let y = self.find(y)
      let (base, more) = match (self.consts.get(x), self.consts.get(y)) {
        (_, Some(Int(n))) => (x, if op == "Add" { n } else { -n })
        (Some(Int(n)), None) if op == "Add" => (y, n)
        _ => continue
      }
      let sum = self.find(one.1)
      beside.get_or_init(base, () => []).push((sum, more))
      beside.get_or_init(sum, () => []).push((base, -more))
    }
  }
  let mut grew = false
  let at : Map[String, Int64] = Map([])
  for start, _ in beside {
    guard !at.contains(start) else { continue }
    at[start] = 0L
    let line = [start]
    for i = 0; i < line.length(); i = i + 1 {
      for one in beside.get(line[i]).unwrap_or([]) {
        let here = at[line[i]] + one.1
        match at.get(one.0) {
          Some(there) =>
            if there != here {
              self.dead = true
              return true
            }
          None => {
            at[one.0] = here
            line.push(one.0)
          }
        }
      }
    }
    let known = line
      .iter()
      .filter_map(x => {
        match self.consts.get(x) {
          Some(Int(n)) => Some(n - at[x])
          _ => None
        }
      })
      .next()
    let by : Map[Int64, String] = Map([])
    for x in line {
      let other = match known {
        Some(n) => self.name(Int(n + at[x]))
        None => by.get_or_init(at[x], () => x)
      }
      if self.find(other) != self.find(x) {
        self.merge(other, x)
        grew = true
      }
    }
  }
  grew
}

///|
/// Whether it can be so. What follows from it is said too.
fn World::settle(self : World) -> Bool {
  for more = true; more; {
    guard !self.dead else { return false }
    let mut grew = false
    for name, _ in self.some {
      if self.find(name) == "=null" {
        self.dead = true
        return false
      }
    }
    // Of a state that can be only one more, it is that one.
    let not_all : Map[String, Unit] = Map([])
    for pair, _ in self.apart {
      not_all[pair.0] = ()
    }
    for name, all in self.domain.copy() {
      let at = self.find(name)
      if at.has_prefix("=") {
        if at != "=null" && !all.contains(at) {
          self.dead = true
          return false
        }
        continue
      }
      guard not_all.contains(at) || all.length() < 2 else { continue }
      let may = all.filter(s => !self.apart.contains((at, s)))
      match may {
        [] => {
          self.dead = true
          return false
        }
        [one] if self.some.contains(name) => {
          ignore(self.name(Text(one[1:].to_owned())))
          self.merge(at, one)
          grew = true
        }
        _ => ()
      }
    }
    // What is made of the same is the same.
    for head, all in self.terms {
      guard all.length() > 1 else { continue }
      let seen : Map[String, String] = Map([])
      for one in all {
        let parts = self.found(head, one.0).join("|")
        match seen.get(parts) {
          Some(other) =>
            if self.find(other) != self.find(one.1) {
              self.merge(other, one.1)
              grew = true
            }
          None => seen[parts] = one.1
        }
      }
    }
    if self.differences() {
      grew = true
    }
    // Two rows with one key are one row, unless one was gone before the other came, or both have it for a while.
    let of : Map[String, Array[String]] = Map([])
    for row, entity in self.rows {
      if self.find(row) == row {
        of.get_or_init(entity, () => []).push(row)
      }
    }
    for entity, all in of {
      guard all.length() > 1 && self.program.limits_of(entity) is Some(limits) else {
        continue
      }
      // One that stands for others is called by its key, and is the same though it has been gone.
      let goes = self.takes.contains(entity) &&
        !self.program.plain.projects.contains(entity)
      for i, plan in limits.keys {
        guard plan.while_ is None && !plan.pair else { continue }
        let goes = goes || self.twice.contains((entity, i))
        let seen : Map[String, String] = Map([])
        let more : Array[(String, String)] = []
        for row in all {
          let parts = []
          for c in plan.columns {
            if self.steady(entity, c) {
              match self.kid_of.get((self.find(row), c)) {
                Some(k) => parts.push(self.find(k))
                None => break
              }
            }
          }
          guard parts.length() == plan.columns.length() &&
            !parts.contains("=null") else {
            continue
          }
          let name = parts.join("|")
          if goes {
            for one in more {
              if one.0 == name &&
                self.find(one.1) != self.find(row) &&
                self.one_by_key(entity, i, self.find(one.1), self.find(row)) {
                self.merge(one.1, row)
                grew = true
              }
            }
            more.push((name, row))
            continue
          }
          match seen.get(name) {
            Some(other) =>
              if self.find(other) != self.find(row) {
                self.merge(other, row)
                grew = true
              }
            None => seen[name] = row
          }
        }
      }
    }
    guard !self.dead else { return false }
    if !grew {
      if !self.atoms_agree() || self.goes_round() {
        self.dead = true
        return false
      }
      for must in self.musts {
        if self.truth(must.cond, must) == Some(false) {
          self.dead = true
          return false
        }
      }
    }
    continue grew
  }
  !self.dead
}

///|
fn World::is_apart(self : World, a : String, b : String) -> Bool {
  self.apart.contains((self.find(a), self.find(b)))
}

///|
/// Says that they are not one.
fn World::set_apart(self : World, a : String, b : String) -> Unit {
  guard !is_any(a) && !is_any(b) else { return }
  let a = self.find(a)
  let b = self.find(b)
  if a == b {
    self.dead = true
  } else {
    self.apart[(a, b)] = ()
    self.apart[(b, a)] = ()
  }
}

///|
/// Whether the two are one; None where they may be and need not.
fn World::same(self : World, a : String, b : String) -> Bool? {
  let a = self.find(a)
  let b = self.find(b)
  // What is not known need not be the same as itself: it stands for one thing here, and there for another.
  if is_any(a) || is_any(b) {
    return None
  }
  if a == b {
    return Some(true)
  }
  // One that is only made in this layer is none of those that are there, and one of the others that
  // are made only where they would have one key.
  if is_made_now(a) || is_made_now(b) {
    return match (key_of_born(a), key_of_born(b)) {
      (Some((x, p)), Some((y, q))) if x == y => self.same_name(p, q)
      _ => Some(false)
    }
  }
  if (a.has_prefix("=") && b.has_prefix("=")) || self.is_apart(a, b) {
    return Some(false)
  }
  let pair = if a < b { (a, b) } else { (b, a) }
  if self.sure.get(pair) is Some(yes) {
    return Some(yes)
  }
  if self.unsure.contains(pair) {
    return None
  }
  if self.is_neither(a, b, 0) ||
    self.is_neither(b, a, 0) ||
    self.are_moments_apart(a, b) {
    self.sure[pair] = false
    return Some(false)
  }
  let one = self.trial()
  one.merge(a, b)
  if one.settle() {
    self.unsure[pair] = ()
    None
  } else {
    self.sure[pair] = false
    Some(false)
  }
}

///|
/// Whether both are the moment at which the request came in, or the present one, moved on by lengths that are written
/// out and not alike.
///
/// Not so of any other moment: one that is later than all stays what it is, however much is added to it, and a column
/// may have that one. No clock shows it.
fn World::are_moments_apart(self : World, a : String, b : String) -> Bool {
  let from = (x : String) => {
    let is_shown = (x : String) => {
      ["received", "now"]
      .iter()
      .any(head => {
        self.terms
        .get(head)
        .unwrap_or([])
        .iter()
        .any(one => self.find(one.1) == x)
      })
    }
    if is_shown(x) {
      return Some((x, "=0"))
    }
    for one in self.terms.get("Later").unwrap_or([]) {
      if self.find(one.1) == x &&
        one.0 is [at, by] &&
        is_shown(self.find(at)) &&
        self.find(by) is by &&
        by.has_prefix("=") {
        return Some((self.find(at), by))
      }
    }
    None
  }
  from(a) is Some((x, m)) && from(b) is Some((y, n)) && x == y && m != n
}

///|
/// Whether the first is one of two by a condition, and the other is certainly neither of them. `deep`: one of the two
/// may be one of two itself.
fn World::is_neither(
  self : World,
  a : String,
  b : String,
  deep : Int32,
) -> Bool {
  guard deep < 4 else { return false }
  let other = (x : String) => {
    x != a &&
    !is_any(x) &&
    x != b &&
    (
      (x.has_prefix("=") && b.has_prefix("=")) ||
      self.is_apart(x, b) ||
      self.is_neither(x, b, deep + 1) ||
      self.is_neither(b, x, deep + 1)
    )
  }
  self.terms
  .get("If")
  .unwrap_or([])
  .iter()
  .any(one => {
    one.0 is [_, yes, no] &&
    self.find(one.1) == a &&
    other(self.find(yes)) &&
    other(self.find(no))
  })
}

///|
/// Whether this is a row that is only made in the layer that is looked at.
fn is_made_now(id : String) -> Bool {
  id.has_prefix("?born") || @order.is_crowd(id)
}

///|
/// Which key, and its name.
fn key_of_born(id : String) -> (String, String)? {
  guard id.strip_prefix("?born key ") is Some(rest) &&
    rest.find(" ") is Some(at) else {
    return None
  }
  Some((rest[:at].to_owned(), rest[at + 1:].to_owned()))
}

///|
fn World::want(self : World, choice : Choice) -> Unit {
  // To say it of what is not known would say it of two different things.
  if choice.unknown() {
    return
  }
  let text = choice.text()
  if !self.wants.iter().any(w => w.text() == text) {
    self.wants.push(choice)
  }
}

///|
/// The same, and where it cannot be told it is noted that it was asked.
fn World::asks_same(self : World, a : String, b : String) -> Bool? {
  let out = self.same(a, b)
  if out is None && !is_made_now(a) {
    self.want(Same(self.find(a), self.find(b)))
  }
  out
}

///|
/// The world in which it is so, or in which it is not. None where that cannot be.
fn World::with_(self : World, choice : Choice, yes : Bool) -> World? {
  let out = self.copy()
  out.unsure.clear()
  out.said.push((choice, yes))
  match choice {
    Same(a, b) => if yes { out.merge(a, b) } else { out.set_apart(a, b) }
    _ => out.atoms.push((choice, yes))
  }
  if out.settle() {
    Some(out)
  } else {
    None
  }
}

///|
/// It is certain that this is a row and not nobody. That it has been spoken of as one does not tell: a
/// reference that may be empty is looked at as the row it leads to, if there is one, before it is known
/// whether there is.
fn World::is_one(self : World, id : String) -> Unit {
  guard !is_any(id) else { return }
  self.some[id] = ()
}

///|
/// A name for a row.
fn World::row(self : World, entity : String, id : String) -> @plan.RowKey {
  if !is_any(id) &&
    !self.rows.contains(id) &&
    !self.rows.contains(self.find(id)) {
    self.rows[id] = entity
    self.rows[self.find(id)] = entity
    // What is always so of a row, as far as it never changes.
    if self.program.limits_of(entity) is Some(limits) {
      for check in limits.checks {
        self.musts.push({
          cond: check.cond,
          host: Some(({ entity, id, }, -1)),
          event: None,
        })
      }
    }
  }
  { entity, id: if is_any(id) { id } else { self.find(id) }, }
}

///|
/// Whether it cannot become anything else while the row is there.
fn World::steady(self : World, entity : String, column : String) -> Bool {
  self.program.steady(entity, column)
}

///|
/// What stands in this column of the row when the layer begins.
fn World::cell(
  self : World,
  row : @plan.RowKey,
  column : String,
  layer : Int32,
) -> @plan.Value {
  let id = self.find(row.id)
  match self.program.laid.get((row.entity, column)) {
    Some(laid) => self.lay(id, laid, layer)
    None => {
      let name = self.short("\{id}.\{column}@\{layer}")
      self.value(name)
    }
  }
}

///|
/// The name of what stands there; it gets one if it has none yet. `id`: the row as it is found now.
fn World::lay(
  self : World,
  id : String,
  laid : Laid,
  layer : Int32,
) -> @plan.Value {
  let at = if laid.steady { laid.column } else { "\{laid.column}@\{layer}" }
  if self.kid_of.get((id, at)) is Some(name) {
    return self.value(name)
  }
  let name = self.short("\{id}.\{at}")
  self.kids[name] = (id, at)
  self.kid_of[(id, at)] = name
  self.under[id] = self.under.get(id).unwrap_or(@list.List([])).prepend(name)
  if laid.some {
    self.some[name] = ()
  }
  if laid.domain is Some(all) {
    self.domain[name] = all
  }
  // Who is pointed at was there before whoever points at it.
  if laid.points && laid.steady {
    let last = match (self.born.get(id), self.latest.get(id)) {
      (Some(x), _) => Some(x)
      (None, Some(y)) => Some(y)
      _ => None
    }
    if last is Some(x) {
      self.latest[name] = x
    }
  }
  self.value(name)
}

///|
/// The whole row as the layer has found it.
fn World::cells(self : World, row : @plan.RowKey, layer : Int32) -> @plan.Cells {
  let at = (self.find(row.id), layer)
  if self.whole.get(at) is Some((cells, turned)) && turned == self.turned {
    return cells
  }
  let out : @plan.Cells = Map([])
  for laid in self.program.laid_of.get(row.entity).unwrap_or([]) {
    if laid.kept {
      out[laid.column] = self.lay(at.0, laid, layer)
    }
  }
  self.whole[at] = (out, self.turned)
  out
}

///|
/// Says what stands there.
fn World::let_(
  self : World,
  row : @plan.RowKey,
  column : String,
  layer : Int32,
  value : @plan.Value,
) -> Unit {
  let names = self.kids.length()
  let there = self.cell(row, column, layer)
  let before = self.turned
  self.merge(self.name(value), self.name(there))
  // Nobody has spoken of it yet if it has only got its name now.
  if self.kids.length() > names && self.turned == before + 1 {
    self.turned = before
  }
}

///|
/// Whether a row of this entity may have been taken away in one of the layers before this one. Then one that something
/// has happened to need not be there any more, and its key may be that of another.
fn World::may_have_gone(self : World, entity : String, layer : Int32) -> Bool {
  self.takes.get(entity) is Some(first) && first < layer
}

///|
/// Whether both are known to be there when one and the same layer begins, this one or one before it where one is told.
fn World::both_there(
  self : World,
  a : String,
  b : String,
  last : Int32?,
) -> Bool {
  let stands = (id : String, layer : Int32) => {
    self.atoms
    .iter()
    .any(x => x is (Stands(y, l), true) && l == layer && self.find(y) == id)
  }
  self.atoms
  .iter()
  .any(x => {
    x is (Stands(y, l), true) &&
    !(last is Some(last) && l > last) &&
    self.find(y) == a &&
    stands(b, l)
  })
}

///|
/// Whether there is such a row when the layer begins.
fn World::there(self : World, row : @plan.RowKey, layer : Int32) -> Bool? {
  let id = self.find(row.id)
  // Whoever has been born in the layer before is there now, unless somebody has taken it away since.
  if !self.may_have_gone(row.entity, layer) {
    for name, _ in self.born {
      if self.find(name) == id {
        return Some(true)
      }
    }
  }
  let it = Stands(id, layer)
  let out = self.told_of(it)
  if out is None {
    self.want(it)
  }
  out
}

///|
/// It is certain that there is.
fn World::is_there(self : World, row : @plan.RowKey, layer : Int32) -> Unit {
  self.is_one(row.id)
  if !is_any(row.id) {
    let it = Stands(self.find(row.id), layer)
    match self.told_of(it) {
      Some(true) => ()
      Some(false) => self.dead = true
      None => self.atoms.push((it, true))
    }
  }
}

///|
/// The name of a key, which is told by its parts. None where the row does not have it. Whether it is in a state in which
/// it has it is asked by whoever knows that.
fn World::key_name(
  self : World,
  plan : @plan.KeyPlan,
  cells : @plan.Cells,
) -> String? {
  let parts = []
  for c in plan.columns {
    match cells.get(c) {
      Some(Null | Gone) => return None
      Some(Text(s)) if is_any(s) => return Some(@order.ANY)
      Some(v) => parts.push(self.name(v))
      None => return Some(@order.ANY)
    }
  }
  if plan.pair {
    parts.sort()
  }
  Some(self.named(parts))
}

///|
/// Something that is so because of this. It is written down once.
fn World::must(self : World, of : String, it : Must) -> Unit {
  if !self.must_of.contains(of) {
    self.must_of[of] = ()
    self.musts.push(it)
  }
}

///|
fn World::named(self : World, parts : Array[String]) -> String {
  let name = self.short("(" + parts.join("|") + ")", kind="(")
  self.names[name] = parts
  name
}

///|
/// Whether two of these names are one.
fn World::same_name(self : World, a : String, b : String) -> Bool? {
  if a == b {
    return Some(true)
  }
  guard self.names.get(a) is Some(x) &&
    self.names.get(b) is Some(y) &&
    x.length() == y.length() else {
    return None
  }
  let mut out = Some(true)
  for i, p in x {
    match self.same(p, y[i]) {
      Some(false) => return Some(false)
      Some(true) => ()
      None => {
        if out is Some(true) {
          self.want(Same(self.find(p), self.find(y[i])))
        }
        out = None
      }
    }
  }
  out
}

///|
fn value_of(lit : @plan.Lit) -> @plan.Value? {
  match lit {
    NoValue => Some(Null)
    // What is written begins as no name of ours does.
    Text(s) =>
      Some(Text(if s.has_prefix("?") || is_any(s) { "\u{0}\{s}" } else { s }))
    Int(n) | Span(n) => Some(Int(n))
    Bool(b) => Some(Bool(b))
    Choice(s) => Some(Text(s))
    Of(_, v) => Some(v)
    _ => None
  }
}

///|
/// What a part of a condition comes to where only names are known, `leaf` telling those the dispatch
/// itself would go by. It would know the values: so both ways are gone through.
fn World::atom(
  self : World,
  x : @plan.Ast,
  leaf : (@plan.Ast) -> @plan.Value?,
) -> Bool? {
  let of = (x : @plan.Ast) => {
    match x {
      Lit(v) => value_of(v)
      _ => leaf(x)
    }
  }
  match x {
    Cell(_, path) if path.ty.bare() is Bool =>
      match leaf(x) {
        Some(v) => self.asks_same(self.name(v), self.name(Bool(true)))
        None => None
      }
    Apply(Equal, [a, b]) =>
      match (of(a), of(b)) {
        (Some(p), Some(q)) => self.asks_same(self.name(p), self.name(q))
        _ => None
      }
    Apply(IsNone, [a]) =>
      match of(a) {
        Some(p) => self.asks_same(self.name(p), self.name(Null))
        None => None
      }
    Apply(In, [a, .. all]) => {
      guard of(a) is Some(p) else { return None }
      let mut out = Some(false)
      for b in all {
        guard of(b) is Some(q) else { return None }
        match self.same(self.name(p), self.name(q)) {
          Some(true) => return Some(true)
          Some(false) => ()
          None => {
            if out is Some(_) {
              self.want(Same(self.find(self.name(p)), self.find(self.name(q))))
            }
            out = None
          }
        }
      }
      out
    }
    Apply(Less | AtMost as op, [a, b]) =>
      match (of(a), of(b)) {
        (Some(Int(p)), Some(Int(q))) =>
          Some(if op is Less { p < q } else { p <= q })
        (Some(p), Some(q)) => {
          let p = self.find(self.name(p))
          let q = self.find(self.name(q))
          let (it, turned) = if op is Less {
            (Choice::Less(p, q), false)
          } else {
            (Choice::Less(q, p), true)
          }
          match self.told_of(it) {
            Some(yes) => Some(yes != turned)
            None => {
              self.want(it)
              None
            }
          }
        }
        _ => None
      }
    _ => None
  }
}

///|
/// What is so of a condition, by all that is known of these rows. It is only for telling what cannot
/// be; what the rules may do is not told by it.
fn World::truth(self : World, cond : @plan.Ast, of : Must) -> Bool? {
  fn leaf(x : @plan.Ast) -> @plan.Value? {
    match x {
      IdOf(row) =>
        match (row, of.host, of.event) {
          (Host | Line, Some((r, _)), _) | (Event | Was, _, Some((r, _))) =>
            Some(Text(self.find(r.id)))
          _ => None
        }
      Cell(Host | Line, { hops: [], column, .. }) if of.host is None &&
        of.event is None => Some(Text(self.find("?in \{column}")))
      Cell(row, path) => {
        let start = match row {
          Host | Line => of.host
          Event | Was => of.event
          _ => None
        }
        guard start is Some((r, layer)) else { return None }
        let mut at = r
        for hop in path.hops {
          guard self.steady(at.entity, hop.via) else { return None }
          guard self.kid_of.get((self.find(at.id), hop.via)) is Some(k) else {
            return None
          }
          at = { entity: hop.to, id: self.find(k), }
        }
        let steady = self.steady(at.entity, path.column)
        guard steady || (path.hops is [] && layer >= 0) else { return None }
        let tag = if steady { path.column } else { "\{path.column}@\{layer}" }
        self.kid_of.get((self.find(at.id), tag)).map(k => self.value(k))
      }
      Lit(v) => value_of(v)
      _ => None
    }
  }
  let quick = (a : @plan.Value, b : @plan.Value) => {
    let a = self.find(spelled(a))
    let b = self.find(spelled(b))
    if a == b {
      Some(true)
    } else if (a.has_prefix("=") && b.has_prefix("=")) || self.is_apart(a, b) {
      Some(false)
    } else {
      None
    }
  }
  let held = cond.settled(x => {
    let out : Bool? = match x {
      Cell(_, _) =>
        match leaf(x) {
          Some(Bool(b)) => Some(b)
          _ => None
        }
      Apply(Equal, [a, b]) =>
        match (leaf(a), leaf(b)) {
          (Some(p), Some(q)) => quick(p, q)
          _ => None
        }
      Apply(IsNone, [a]) => leaf(a).bind(p => quick(p, Null))
      Apply(In, [a, .. all]) => {
        guard leaf(a) is Some(p) else { return None }
        let found = all.map(b => leaf(b).bind(q => quick(p, q)))
        if found.contains(Some(true)) {
          Some(true)
        } else if found.contains(None) {
          None
        } else {
          Some(false)
        }
      }
      _ => None
    }
    out.map(b => @plan.Lit::Bool(b))
  })
  match held {
    Some(Bool(b)) => Some(b)
    _ => None
  }
}
