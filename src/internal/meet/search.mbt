// Two rules of one layer, wherever they stand in the tree of a dispatch: whether there is a world in
// which they meet and nothing says which of them is first.

///|
/// A rule with what has caused it, in one world.
priv struct Side {
  d : Int32
  rule : @order.Rule
  line : @plan.LinePlan?
  tags : Array[String]
  layer : Int32
  /// Those before it are not brought along: whatever they may make and do to keys, it may find.
  cut : Bool
}

///|
fn Judge::side(self : Judge, d : Int32, way : Way, second : Bool) -> Side {
  let doing = self.tree.doings[d]
  let layer = doing.path.length()
  let step = doing.step()
  {
    d,
    layer,
    cut: false,
    tags: tags_of(layer, way, second),
    rule: {
      step,
      payload: self.tree.root is Asked(_) &&
      self.tree.nodes[doing.node].plan.from is None,
    },
    line: step.line,
  }
}

///|
/// The number of this turn, the same in every world.
fn Judge::number_of(self : Judge, side : Side) -> Int32 {
  let name = piece_of(side.d, side.tags[:side.layer].to_owned())
  self.pieces.get_or_init(name, () => {
    let number = self.pieces.length()
    self.maker_of[number] = side.d
    number
  })
}

///|
fn Judge::look(
  self : Judge,
  world : World,
  side : Side,
  coming : Array[Coming],
  items : Int32,
  keyed~ : Array[(Place, @order.Taker)] = [],
  crowds~ : @order.Crowds = Map([]),
  only_about~ : Bool = false,
) -> May {
  let guess : @order.Guess = {
    ground: Names::{
      judge: self,
      world,
      layer: side.layer,
      piece: piece_of(side.d, side.tags[:side.layer].to_owned()),
      items,
    },
    others: if only_about {
      @order.alone()
    } else {
      Others::{ judge: self, d: side.d, layer: side.layer, }
    },
    piece: self.number_of(side),
    rule: side.rule,
    stand: self.stand(world, side.d, side.tags),
    only_about,
    turn: None,
    own: May::new(),
    near: @order.Near::listed(coming, keyed),
    crowds,
    ways: Map([]),
    lacks: Ref(false),
  }
  let look = (guess : @order.Guess) => {
    guess.look() catch {
      error => {
        world.strange.push("\{side.rule.step.name}: \{@debug.to_string(error)}")
        May::new()
      }
    }
  }
  // Where one of its effects may come about in too many ways, all of them are looked at as one from then on.
  let look = (guess : @order.Guess) => {
    for may = look(guess); may.crowded(crowds, most_ways); {
      continue look(guess)
    } nobreak {
      may
    }
  }
  let mut may = look(guess)
  // What it does for one row it may find done when it comes to the next.
  if side.rule.step.host is (Each({ order: By(_), .. }) | At(OrBorn(_, ..))) {
    let size = (may : May) => {
      (may.does.length(), may.asks.length(), may.births())
    }
    for _ in 0..<20 {
      let next = look({ ..guess, own: may, })
      let same = size(next) == size(may)
      may = next
      if same {
        break
      }
    }
  }
  may
}

///|
/// The world in which this one is done, before anything else is said of it. Whoever adds to it takes a copy. It
/// is the first of two, or by itself, so that its tags are always the same.
fn Judge::begun(self : Judge, a : Side) -> World {
  self.begun_.get_or_init(a.d, () => {
    let world = self.base()
    ignore(self.stand(world, a.d, a.tags))
    world
  })
}

///|
/// The world in which both are done, before anything else is said of it. None where that cannot be.
fn Judge::both(self : Judge, a : Side, b : Side, way : Way) -> World? {
  let world = self.begun(a).copy()
  let x = self.stand(world, a.d, a.tags)
  let y = self.stand(world, b.d, b.tags)
  // Two rows of one set, and two that a decision hands over, are two.
  if way.parts is Some(l) {
    let d = self.tree.doings[a.d].path[l]
    if d.0 >= 0 {
      let h = self.host(world, d.0, a.tags, d.1)
      let k = self.host(world, d.0, b.tags, self.tree.doings[b.d].path[l].1)
      world.set_apart(h.id, k.id)
    } else {
      world.set_apart(
        "?decided \{self.root_entity(a.d)} a",
        "?decided \{self.root_entity(b.d)} b",
      )
    }
  }
  let p = self.tree.nodes[self.tree.doings[a.d].node].plan
  let q = self.tree.nodes[self.tree.doings[b.d].node].plan
  if p.entity == q.entity && !(p.from is None) {
    let same_rule = self.tree.doings[a.d].listed.list ==
      self.tree.doings[b.d].listed.list &&
      self.tree.doings[a.d].listed.nth == self.tree.doings[b.d].listed.nth
    match (p.happens, q.happens) {
      // What has happened to a row once causes a rule once.
      (Born, Born) if same_rule => world.set_apart(x.event.id(), y.event.id())
      (Enters(column=c, state=s), Enters(column=d, state=t)) if c == d &&
        (s != t || same_rule) => world.set_apart(x.event.id(), y.event.id())
      _ => ()
    }
  }
  if world.settle() {
    Some(world)
  } else {
    None
  }
}

///|
/// Of those that stand before one that stands before the two: with thirty rules in a line, each finding what the
/// one before has made, all of them matter to the last, and to look at them all takes long.
priv enum Far {
  /// Whatever they may make and do to keys is found. That may tell of a meeting that is none, but it never
  /// passes one over: where it tells of none, there is none.
  Whatever
  /// They are left out. That may pass one over, but where it tells of one, there is one: they can only add to
  /// what may be found.
  Nobody
  /// They are brought along, and those before them.
  All
}

///|
/// The first way of these to look that tells it for certain. For most the first does, and then what a pair takes
/// does not grow with how many stand in a line before it.
fn Judge::settle_far(
  self : Judge,
  sides : Array[Int32],
  all : Bool,
  look : (Far) -> Found?,
) -> Found? {
  guard !all else { return look(All) }
  guard look(Whatever) is Some(found) else { return None }
  guard sides
    .iter()
    .any(d => self.earlier[d].iter().any(one => !(self.earlier[one.0] is []))) else {
    return Some(found)
  }
  match look(Nobody) {
    Some(found) if found.all => Some(found)
    _ => look(All)
  }
}

///|
/// Those before it that matter to it, and those before these, each for the same cause or for another one,
/// which goes by `letter`.
///
/// One other cause is enough. What a rule does for it may hang on what the same rule, or one before it,
/// has done for a third: that has made the row it finds, or has given it its key. But the row may as well
/// have been there with this key when the layer began, and then it is found just so, and it may stand in
/// any state in which one can be made. Whoever has made it is said to come before both that are judged,
/// so that nothing is asked of him. So there is no pair that meets only by a third cause, and each rule
/// of the layer is taken no more than once for each way in which the two causes may part.
///
/// How much is told of those that stand before these again is told by `far`.
fn Judge::led_by(
  self : Judge,
  side : Side,
  letter : String,
  out : Array[Side],
  far : Far,
) -> Unit {
  for one in self.earlier[side.d] {
    let (k, way) = one
    let tags = side.tags.mapi((l, tag) => {
      match way.parts {
        Some(at) if l >= at => letter
        _ => tag
      }
    })
    guard !out.iter().any(o => o.d == k && o.tags == tags) &&
      !(k == side.d && tags == side.tags) else {
      continue
    }
    let it = {
      ..self.side(k, way, false),
      tags,
      cut: far is Whatever && !(self.earlier[k] is []),
    }
    out.push(it)
    if far is All {
      self.led_by(it, letter, out, far)
    }
  }
}

///|
/// In so many ways one effect of a rule may come about, out of what others have made, before they are taken for one:
/// see `May::crowded`. Of four in turn that each find what those before have made, the last has eight.
let most_ways : Int32 = 8

///|
/// Looks at all of these as the engine looks at a layer before it is begun: each finds the keys those
/// before it may have given away and the rows they may have made.
fn Judge::look_in_turn(
  self : Judge,
  world : World,
  sides : Array[Side],
  handed : Array[Coming],
  items : Int32,
  pair~ : Bool,
) -> Array[May] {
  let n = sides.length()
  // The last two are those that are judged; or only the last one is.
  let from = if pair { n - 2 } else { n - 1 }
  // Two rules of one place that one row has caused, or that go by what cannot be compared: neither is before the
  // other, and so neither finds what the other has made. Which of them is first has to be said of these two.
  let neither = (x : Side, y : Side) => {
    x.d != y.d &&
    x.line is Some(p) &&
    y.line is Some(q) &&
    p.place == q.place &&
    (
      @order.level(p, q) is Some(_) ||
      world.find(self.stand(world, x.d, x.tags).event.id()) ==
      world.find(self.stand(world, y.d, y.tags).event.id())
    )
  }
  let before = (j : Int32, i : Int32) => {
    j < i &&
    !neither(sides[j], sides[i]) &&
    may_be_before(sides[j].line, sides[i].line) &&
    !(i > from && j >= from)
  }
  let many = (i : Int32) => if i >= from { items } else { 1 }
  let place = Array::makei(n, i => i)
  let mut mays = Array::makei(n, _ => May::new())
  let crowds : Array[@order.Crowds] = Array::makei(n, _ => Map([]))
  // What each was told of the others when it was looked at last.
  let mut told : Array[(Array[Coming], Array[(Place, @order.Taker)])] = []
  for pass in 0..<20 {
    // It is given up then, whatever comes of it.
    if world.steps.val > self.most {
      break
    }
    let next = mays.copy()
    let making = @order.Making::of(next)
    let now = []
    let mut news = false
    for i, side in sides {
      let twins = pass > 0 &&
        pair &&
        i >= from &&
        self.alike(world, sides[n - 2], sides[n - 1], mays[n - 2], mays[n - 1])
      let standing : InTurn = {
        before,
        alike: if twins {
          Some(from)
        } else {
          None
        },
      }
      let (coming, keyed) = if side.cut {
        // What those make who are here is among it. To list that as well would take the more the more there are.
        let (coming, keyed) = self.whatever(side.rule.step.entity)
        ([..handed, ..coming], keyed)
      } else {
        making.found_by(standing, place, i, handed)
      }
      // It is told the same as before, so that it does the same.
      if !(told.get(i) is Some((c, k)) && c == coming && k == keyed) {
        next[i] = self.look(
          world,
          side,
          coming,
          many(i),
          keyed~,
          crowds=crowds[i],
        )
        making.tell(i, next[i])
        news = true
      }
      now.push((coming, keyed))
    }
    if !news {
      return mays
    }
    told = now
    mays = next
  }
  mays
}

///|
/// The same rule, or two that would make a row with one key, for the same row, key or set.
fn Judge::alike(
  self : Judge,
  world : World,
  a : Side,
  b : Side,
  x : May,
  y : May,
) -> Bool {
  self.are_alike(a.rule.step, b.rule.step) &&
  (a.rule.step.name == b.rule.step.name || (x.makes_sure() && y.makes_sure())) &&
  @order.about_one(self.names(world), x, y)
}

///|
/// The same rule, or two that may make sure of a row of one entity.
fn Judge::are_alike(
  self : Judge,
  a : @plan.StepPlan,
  b : @plan.StepPlan,
) -> Bool {
  let facts = self.program.plain
  a.name == b.name ||
  (
    a.entity == b.entity &&
    facts.sure_of(a) is Some(_) &&
    facts.sure_of(b) is Some(_)
  )
}

///|
/// The names of this world, for whoever holds what has been told against each other.
fn Judge::names(self : Judge, world : World) -> Names {
  { judge: self, world, layer: 0, piece: "", items: 1, }
}

///|
/// The rows a decision hands over, before any rule has begun: one of each entity, of which nothing is
/// known but what it can be.
fn Judge::handed(self : Judge, world : World, side : Side) -> May {
  guard self.tree.root is Asked(name) && self.program.ask(name) is Some(ask) else {
    return May::new()
  }
  let rows = ask.appends.map(entity => {
    let it = world.row(entity, "?handed \{entity}")
    world.is_one(it.id)
    (
      @plan.RowKey::{ entity, id: "?born handed \{entity}", },
      world.cells(it, 0),
    )
  })
  @order.handed(self.names(world), side.rule.step, rows)
}

///|
/// Whether one of the two goes through a set, and there is something that both may do to one row.
fn share(a : @plan.StepPlan, b : @plan.StepPlan) -> Bool {
  (a.host is Each(_) || b.host is Each(_)) &&
  a.arms
  .iter()
  .any(x => {
    x.then is Apply(p) &&
    b.arms.iter().any(y => y.then is Apply(q) && @order.same_arm(p, q))
  })
}

///|
/// How many cases are looked at of one pair of rules before it is given up.
///
/// **Why the search comes to an end without that.** A world is what is said of names: which are one,
/// which are not, which is less, which row stands. Every name is made for a place in a declaration that
/// was looked at: a column of a row, a step of a way to another row, what an expression comes to. It is
/// looked up by what it is made of before it is made (`World::term`, `World::cell`), so that the place
/// finds the name it had, whatever has been said to be one since.
///
/// 1. The places are finite. Two rules are looked at, each with what has caused it, which is one rule for
///    each layer above, and those before them that may give away a key or make a row (`Judge::led_by`:
///    each of a layer for the same cause and for one other). An expression speaks of the row it is
///    about and of the rows along the ways that are written down in it. Nothing goes on from there but by
///    these:
///    - a column that is looked up, by another that is looked up. Start-up has refused it by then where
///      that comes back to itself (`C8.looks_itself_up`).
///    - a total that is told of a row. No total goes by another, for it may only go by columns that its
///      rows are given (`C8.not_of_the_row`), so this is one step.
///    - a row that goes, and takes others along that point at it. Those of one entity are told apart as
///      long as there are no more than two; every further one is *any* row, and is looked at once
///      (`Guess::gone`). So of each entity there are no more than three.
/// 2. Each step of the search says something of the names that has not been said: two are one, and there
///    is one name less, or it is written down that they are not, or which is less, or whether a row
///    stands. Of n names that can be said no more often than there are two of them, for each layer. Where
///    it contradicts what was said, the world is none, and is not gone on with.
///
/// So each way through is finite, and there are finitely many. How many that are is not told by this: it
/// may double with each thing that is asked. Nor does the number of cases tell how long it takes: one in which
/// ten rules have their turns before the two is a hundred times as much to look at as one with none. So what is
/// counted is every step: each name that is looked up, and each thing that is copied for the next case. This is
/// how many there may be for one pair. A pair that needs more is not let through: an order is asked for, and it
/// is told why (`TooMany`).
///
/// It is counted and not timed, so that the same declarations are told the same on every machine. And it is
/// counted for each pair by itself, so that no pair is refused because of rules that have nothing to do with it.
///
/// **How it was set.** In the largest application there was, a pair takes 1,400 steps on the average. Of all the
/// pairs of the examples and applications the one that takes the most takes 660,000. This is some six times that,
/// and it is gone through in about half a second. Whoever comes to it has no wrong rule, but one that cannot be
/// looked through: to say the order is always enough. It is to be set again if ever a pair comes to it that people
/// can well see through.
let most_steps : Int32 = 4_000_000

///|
/// A case in which they meet. `all`: nothing in it was left open.
priv struct Found {
  world : World
  at : Array[Place]
  all : Bool
}

///|
/// Looks for a world in which they meet and in which nothing is open any more.
fn Judge::solve(
  self : Judge,
  world : World,
  hits_in : (World) -> Array[Place],
) -> Found? {
  let steps = Ref(0)
  let found = self.go_on({ ..world, steps, }, hits_in)
  self.looked += steps.val.to_int64()
  found
}

///|
fn Judge::go_on(
  self : Judge,
  world : World,
  hits_in : (World) -> Array[Place],
) -> Found? {
  let world = world.copy()
  let at = hits_in(world)
  if world.steps.val > self.most {
    return Some({ world, at, all: false, })
  }
  if world.strange is [_, ..] && !world.dead {
    return Some({ world, at, all: true, })
  }
  guard at is [_, ..] && !world.dead else { return None }
  // What it was told last is what it met by.
  guard world.wants.last() is Some(choice) else {
    return Some({ world, at, all: true, })
  }
  for yes in [true, false] {
    if world.with_(choice, yes) is Some(next) &&
      self.go_on(next, hits_in) is Some(found) {
      return Some(found)
    }
  }
  None
}

///|
/// The wants of `between` go last: they are asked first.
fn Judge::pair(
  self : Judge,
  world : World,
  a : Side,
  b : Side,
  items : Int32,
  far : Far,
) -> Array[Place] {
  let sides : Array[Side] = []
  self.led_by(a, "c", sides, far)
  self.led_by(b, "d", sides, far)
  sides.sort_by((x, y) => place_of(x.line).compare(place_of(y.line)))
  let handed = if a.layer == 0 { self.handed(world, a).came } else { [] }
  let mays = self.look_in_turn(world, [..sides, a, b], handed, items, pair=true)
  let x = mays[mays.length() - 2]
  let y = mays[mays.length() - 1]
  let before = world.wants.copy()
  world.wants.clear()
  let (hits, _) = @order.between(self.names(world), a.rule, b.rule, x, y)
  let near = world.wants.copy()
  world.wants.clear()
  for w in before {
    world.want(w)
  }
  // Those by which they met are asked first.
  for i in 0..<near.length() {
    let w = near[near.length() - 1 - i]
    world.wants.retain(o => o.text() != w.text())
    world.wants.push(w)
  }
  hits
}
