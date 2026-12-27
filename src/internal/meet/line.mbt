// Who is first of two rules, as far as that is seen from how they are written. A dispatch tells it of the values. By whose
// word it is told is for `@order` to say (`Between`); here that is asked for each two rules of a layer.

///|
/// What is said of two rules of one layer, by their names, and where that puts them all.
priv struct Said {
  between : Map[(String, String), @order.Between]
  seats : @order.Seats
  /// Why what is said is no order.
  wrong : Array[@order.Against]
}

///|
fn Said::nothing() -> Said {
  { between: Map([]), seats: @order.Seats::none(), wrong: [], }
}

///|
fn Judge::said_in(self : Judge, d : Int32) -> Said? {
  self.said[self.tree.doings[d].path.length()]
}

///|
/// What is said of the two, and what they have to do with each other. None where neither has anything to do with the
/// other, or no pen has given both a turn.
fn Judge::between(self : Judge, i : Int32, k : Int32) -> @order.Between? {
  guard self.said_in(i) is Some(said) else { return None }
  let name = (d : Int32) => self.tree.doings[d].step().name
  said.between.get((name(i), name(k)))
}

///|
/// The turns by which it is told which of the two is first.
fn Judge::turns(
  self : Judge,
  i : Int32,
  k : Int32,
) -> (@plan.LinePlan, @plan.LinePlan)? {
  guard self.between(i, k) is Some(between) else { return None }
  between.turns(self.tree.doings[i].step(), self.tree.doings[k].step())
}

///|
/// All pairs of turns that one pen has given to both, whether it has a say or not.
fn Judge::whatever_turns(
  self : Judge,
  i : Int32,
  k : Int32,
) -> Array[(@plan.LinePlan, @plan.LinePlan)] {
  let other = self.tree.doings[k].step()
  self.tree.doings[i].step().turns.filter_map(turn => {
    match other.turn_of(turn.pen) {
      Some(line) => Some((turn.line, line))
      None => None
    }
  })
}

///|
/// Whether the first may have its turn before the second, and the second goes by that: it stands before it, or
/// they are in one place and it hangs on what has caused them. As long as it is not known who has a say, whoever has said
/// so counts.
fn Judge::may_be_before(self : Judge, k : Int32, i : Int32) -> Bool {
  let before = (turns : (@plan.LinePlan, @plan.LinePlan)) => {
    turns.0.place <= turns.1.place
  }
  match self.said_in(i) {
    None => self.whatever_turns(k, i).iter().any(before)
    Some(_) => self.turns(k, i) is Some(turns) && before(turns)
  }
}

///|
/// Whether it is said that the second is done after the first, whatever it does.
fn Judge::is_after(self : Judge, i : Int32, k : Int32) -> Bool {
  self.turns(i, k) is Some((p, q)) && p.place < q.place
}

///|
/// Whether the first may have its turn before the second, where both come of one dispatch in this way, and the
/// second goes by that. In one place it hangs on what has caused them: if one row has caused both, or what they go
/// by cannot be compared, neither is before the other, and so neither finds what the other has done.
fn Judge::may_come_before(
  self : Judge,
  k : Int32,
  i : Int32,
  way : Way,
) -> Bool {
  let before = (turns : (@plan.LinePlan, @plan.LinePlan)) => {
    let (p, q) = turns
    p.place < q.place ||
    (p.place == q.place && way.parts is Some(_) && @order.level(p, q) is None)
  }
  match self.said_in(i) {
    None => self.whatever_turns(k, i).iter().any(before)
    Some(_) => self.turns(k, i) is Some(turns) && before(turns)
  }
}

///|
/// In which order they are gone through: those of which nothing is said come before all others.
fn Judge::place_of(self : Judge, d : Int32) -> Int32 {
  guard self.said_in(d) is Some(said) &&
    said.seats.get(self.tree.doings[d].step().name) is Some(seat) else {
    return -1
  }
  seat.place
}

///|
/// Finds out who has a say in which two of this layer, once it has been looked at roughly what each may do. It is by the
/// names of the rules, as a dispatch asks for it: one rule may stand at several places of the layer, for several causes.
fn Judge::hear(self : Judge, l : Int32) -> Unit {
  let facts = self.program.plain
  let rules : Array[@plan.StepPlan] = []
  let of : Map[String, (Int32, Array[Int32], @order.Touches)] = Map([])
  for d in self.layers[l] {
    let step = self.tree.doings[d].step()
    guard step.turns is [_, ..] else { continue }
    let (_, all, touches) = of.get_or_init(step.name, () => {
      rules.push(step)
      (rules.length() - 1, [], @order.Touches::none())
    })
    all.push(d)
    touches.add(self.alone[d])
  }
  let between : Map[(String, String), @order.Between] = Map([])
  let (seats, wrong) = @order.Seats::of(rules, (i, j) => {
    let (a, b) = (rules[i], rules[j])
    guard of.get(a.name) is Some((_, all, x)) &&
      of.get(b.name) is Some((_, others, y)) else {
      return None
    }
    let kinds = x.shared(y)
    // Which of two refusals is told is all that hangs on who is first.
    let refuse = kinds is [] && @order.may_refuse(a) && @order.may_refuse(b)
    let kinds = if refuse { x.both_ask(y) } else { kinds }
    guard kinds is [_, ..] &&
      all.iter().any(d => others.iter().any(e => !(self.near(d, e) is []))) else {
      return None
    }
    let said = facts.says_of(a, b, kinds)
    guard !(refuse && said.count is []) else { return None }
    between[(a.name, b.name)] = said
    between[(b.name, a.name)] = said
    Some(said)
  })
  self.said[l] = Some({ between, seats, wrong, })
}

///|
fn text_of(level : @order.Level) -> String {
  match level {
    OneGoesByMore => "one of them goes by more than the other"
    OneIsTurned => "one of them goes up where the other goes down"
    OtherKinds =>
      "what the one goes by is of another kind than what the other goes by"
    OneCause => "one row has caused both"
  }
}
