// What the check at the start says of the rules of an application, asked for each two of a layer by itself.

///|
/// The rules that may come of one kind of dispatch.
priv struct Rules {
  tree : @locks.Tree
  judged : @meet.Judged
}

///|
fn Rules::of(program : @plan.Program) -> Array[Rules] {
  let judged = @meet.judged(program)
  @locks.trees(program).map(tree => { tree, judged, })
}

///|
/// What begins it, as the check tells it.
fn Rules::root(self : Rules) -> String {
  match self.tree.root {
    Asked(name) => "\{name} is asked"
    Completed(name) => "\{name} is completed"
    Due(name) => "\{name} is due"
    _ => ""
  }
}

///|
fn Rules::name(self : Rules, i : Int32) -> String {
  self.tree.doings[i].step().name
}

///|
/// The rules of each layer, by their numbers.
fn Rules::layers(self : Rules) -> Array[Array[Int32]] {
  let out : Array[Array[Int32]] = []
  for i, doing in self.tree.doings {
    while out.length() <= doing.path.length() {
      out.push([])
    }
    out[doing.path.length()].push(i)
  }
  out
}

///|
fn Rules::told(
  self : Rules,
  which : (@meet.Meeting) -> Bool,
) -> Array[@meet.Meeting] {
  let { asked, ties, .. } = self.judged
  [..asked, ..ties].filter(one => one.roots.contains(self.root()) && which(one))
}

///|
/// Whether it has to do with what the decision hands over, and the rows of its set with each other.
fn Rules::alone(self : Rules, i : Int32) -> Array[@meet.Meeting] {
  self.told(one => one.a == self.name(i) && one.why is (Handed | Rows))
}

///|
/// Of one and the same: whether it has to do with itself where several rows cause it.
fn Rules::pair(self : Rules, i : Int32, j : Int32) -> @meet.Meeting? {
  let (a, b) = (self.name(i), self.name(j))
  self
  .told(one => {
    ((one.a == a && one.b == b) || (one.a == b && one.b == a)) &&
    !(one.why is (Handed | Rows))
  })
  .get(0)
}

///|
fn tells(found : @meet.Meeting?) -> String {
  guard found is Some(found) else { return "nothing to say" }
  let at = found.at.map(kind => kind.text()).join(", ")
  match found.why {
    Meet | Handed | Rows => "say which is first: \{at}"
    Against(_) => "what is said is no order: \{found.text()}"
    Tie => "they may be alike: \{at}"
    Level(why) =>
      match why {
        OneGoesByMore => "other places: one goes by more"
        OneIsTurned => "other places: one goes up and the other down"
        OtherKinds => "other places: they go by things of other kinds"
        OneCause => "other places: one row has caused both"
      }
  }
}
