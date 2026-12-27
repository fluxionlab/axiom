// How the turns of a layer stand to each other while it is told what they may do.

///|
/// The turns of a layer as they stand to each other. Each is one rule for one cause, so that there are no two ways about
/// who may come before whom.
priv struct Standing {
  places : @order.Places
  /// By its number, the lots it is in with others that do the same for the same row and of which nothing says who is
  /// first.
  lots : Array[Array[Int32]]
}

///|
impl @order.Standing for Standing with fn finds(self, i, k) {
  self.places.finds(i, k)
}

///|
impl @order.Standing for Standing with fn comes_after(self, i, k) {
  self.places.finds(k, i)
}

///|
impl @order.Standing for Standing with fn both(_, i, k) {
  i != k
}

///|
impl @order.Standing for Standing with fn twins(self, i, k) {
  if i == k {
    self.lots[i] is [_, ..]
  } else {
    self.lots[i].iter().any(lot => self.lots[k].contains(lot)) &&
    self.places.unsaid(i, k)
  }
}

///|
impl @order.Standing for Standing with fn numbers(self) {
  if self.places.even() {
    Some({ places: self.places, lots: self.lots, })
  } else {
    None
  }
}

///|
/// Which of them do the same for the same row, as it is told from round to round.
priv struct Twins {
  /// Whoever has once been told to be a twin of another stays one.
  ever : Standing
  /// Who was in this lot the last time, and its number. Where others are in it, it is another lot.
  last : Map[(String, Place), (Int32, Array[Int32])]
  mut next : Int32
}

///|
fn Twins::new(places : @order.Places, n : Int32) -> Twins {
  { ever: { places, lots: Array::makei(n, _ => []), }, last: Map([]), next: 0, }
}

///|
/// Those about the same row, by the same rule or by the same key, of which nothing says who is first: what one of them
/// writes the other may find written. As it is told now.
fn Twins::pair_up(
  self : Twins,
  steps : Array[@plan.StepPlan],
  mays : Array[May],
  facts : @order.Facts,
) -> Standing {
  let alike : Map[(String, Place), Array[Int32]] = Map([])
  for i, may in mays {
    if may.about is Some(about) {
      let sure = facts.sure_of(steps[i]) is Some(_) && may.makes_sure()
      let rule = if sure { "" } else { steps[i].name }
      alike.get_or_init((rule, about), () => []).push(i)
    }
  }
  let { places, lots, } = self.ever
  let now = lots.map(_ => [])
  for by, all in alike {
    let all = places.with_another(all)
    guard all is [_, ..] else { continue }
    let lot = match self.last.get(by) {
      Some((lot, before)) if before == all => lot
      _ => {
        self.next += 1
        self.last[by] = (self.next, all)
        self.next
      }
    }
    for i in all {
      now[i].push(lot)
      if !lots[i].contains(lot) {
        lots[i].push(lot)
      }
    }
  }
  { places, lots: now, }
}
