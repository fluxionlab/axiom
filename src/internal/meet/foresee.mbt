// What the rules of a layer may have done by the time another of them has its turn, whichever cause each is
// done for. It is looked at roughly, one rule by itself, and tells two things: what a rule that has its turn
// cannot be sure of any more, and which two have nothing to do with each other. What follows from one round for the
// next is told by `@order.Layer`; here it is only said which rules have to be looked at once more.

///|
fn Judge::line(self : Judge, d : Int32) -> @plan.LinePlan? {
  self.tree.doings[d].step().line
}

///|
/// In which ways both can come of one dispatch, those left out in which that cannot be.
fn Judge::near(self : Judge, i : Int32, k : Int32) -> Array[Way] {
  self.ways_of.get_or_init((i, k), () => {
    self
    .ways(i, k)
    .filter(w => {
      self.both(self.side(i, w, false), self.side(k, w, true), w) is Some(_)
    })
  })
}

///|
/// Whether it is said that the second is done after the first, whatever it does.
fn Judge::is_after(self : Judge, i : Int32, k : Int32) -> Bool {
  placed(self.line(i), self.line(k)) is Some(c) && c < 0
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
  guard self.line(k) is Some(p) && self.line(i) is Some(q) else { return false }
  let c = p.place.compare(q.place)
  c < 0 || (c == 0 && way.parts is Some(_) && @order.level(p, q) is None)
}

///|
/// Whatever the others may make and do to keys, as far as it can matter to a rule about rows of this entity:
/// a new one of these, or of those that go along with one, by somebody who comes before it and by somebody of
/// whom nothing is said; and each of the keys with any of them. Nothing is known of these rows.
fn Judge::whatever(
  self : Judge,
  entity : String,
) -> (Array[Coming], Array[(Place, @order.Taker)]) {
  let coming = []
  let keyed = []
  let all = [entity]
  for i = 0; i < all.length(); i = i + 1 {
    let entity = all[i]
    for one in self.program.plain.removed_too(entity) {
      if !all.contains(one.0) {
        all.push(one.0)
      }
    }
    let keys = []
    if self.program.limits_of(entity) is Some(limits) {
      for key in 0..<limits.keys.length() {
        let at = Place::Key(entity, key, @order.ANY)
        keys.push(at)
        keyed.push((at, @order.Taker::This({ entity, id: @order.ANY, })))
      }
    }
    for n, id in @order.any_two {
      coming.push(Coming::{
        piece: NOBODYS,
        said: n == 0,
        row: { entity, id, },
        cells: Map([]),
        left: [Map([])],
        keys,
        ways: [[]],
        by: "",
      })
    }
  }
  (coming, keyed)
}

///|
/// Of a row of which it is not known who makes it.
const NOBODYS : Int32 = -2

///|
/// Looks at the rules of a layer roughly, each by itself, until nothing more is found: what one may do hangs on
/// what the others may have written before it.
fn Judge::foresee(self : Judge, l : Int32) -> Unit {
  let all = self.layers[l]
  let layer = self.layer_of[l]
  for todo = all; !(todo is []); {
    for i in todo {
      let side = self.side(i, { parts: None, }, false)
      let (coming, keyed) = self.whatever(self.tree.doings[i].step().entity)
      self.alone[i] = self.look(
        self.begun(side).copy(),
        side,
        coming,
        2,
        keyed~,
      )
    }
    for i in todo {
      layer.add(i, self.alone[i])
    }
    continue all.filter(i => self.around[i].told_otherwise(self))
  }
  for i in all {
    for k in all {
      guard may_be_before(self.line(k), self.line(i)) else { continue }
      let ways = self.near(i, k).filter(way => self.may_come_before(k, i, way))
      if !(ways is []) && self.matters_to(k, i) {
        for way in ways {
          self.earlier[i].push((k, way))
        }
      }
    }
  }
}

///|
/// Whether a row of this kind may have been made by the decision, or in one of the layers before this one.
fn Judge::makes_before(self : Judge, layer : Int32, entity : String) -> Bool {
  guard layer > 0 else { return false }
  // A row that stands for others comes with the first of them, or when one becomes such.
  if self.program.plain.projects.get(entity) is Some(d) {
    return self.makes_before(layer, d.source) ||
      self.layers[:layer]
      .iter()
      .any(all => {
        all
        .iter()
        .any(i => {
          let step = self.tree.doings[i].step()
          step.entity == d.source &&
          step.branches().iter().any(b => b.1 is Apply([_, ..]))
        })
      })
  }
  if self.tree.root is Asked(name) &&
    (
      self.program.ask(name) is None ||
      (self.program.ask(name) is Some(ask) && ask.appends.contains(entity))
    ) {
    return true
  }
  self.layers[:layer]
  .iter()
  .any(all => {
    all
    .iter()
    .any(d => {
      self.tree.doings[d]
      .step()
      .branches()
      .iter()
      .any(b => {
        b.1 is Apply(effects) &&
        effects.iter().any(e => e is Born(entity=of, _) && of == entity)
      })
    })
  })
}

///|
/// Whether what the first does to keys, or a row it makes, may be found by the second, which comes after it.
fn Judge::matters_to(self : Judge, k : Int32, i : Int32) -> Bool {
  let may = self.alone[k]
  let step = self.tree.doings[i].step()
  // Those that go along with a row that it removes.
  let gone : Array[String] = []
  if step
    .branches()
    .iter()
    .any(b => b.1 is Apply(all) && all.iter().any(e => e is Remove)) {
    let left = [step.entity]
    while left.pop() is Some(entity) {
      for one in self.program.plain.removed_too(entity) {
        if !gone.contains(one.0) {
          gone.push(one.0)
          left.push(one.0)
        }
      }
    }
  }
  may.came
  .iter()
  .any(new => {
    gone.contains(new.row.entity) ||
    (new.row.entity == step.entity && self.may_find(i, new))
  }) ||
  (
    step.host is At(ByKey(_, ..) | OrBorn(_, ..)) &&
    may.does
    .iter()
    .any(o => {
      o.0 is Key(entity, _, _) &&
      entity == step.entity &&
      o.1.iter().any(d => d.act is Rekeys)
    })
  )
}

///|
/// Whether a row that is made in the layer may be one the rule looks for, by what is written of both: where the
/// one is made for the fourth and the other looks for the third, it is not. What is told by names has no say
/// here, for they are names of another world.
fn Judge::may_find(self : Judge, i : Int32, new : Coming) -> Bool {
  let step = self.tree.doings[i].step()
  let world = World::new(self.program, self.takes, self.twice)
  let cells : Map[String, Holding] = Map([])
  for column, value in new.cells {
    if world.name(value.value).has_prefix("=") &&
      (
        self.program.steady(step.entity, column) ||
        self.around[i].loose(self, step.entity, column) == Kept
      ) {
      cells[column] = value
    }
  }
  match step.host {
    // It is told the row itself, and that before the layer begins: a row that is made in it is another.
    At(ById(_, ..) | ByMaybe(_, ..) | OwnRow) => false
    At(ByKey(of, ..) | OrBorn(of, ..)) =>
      !of
      .iter()
      .any(cell => {
        cell.value is Lit(lit) &&
        value_of(lit) is Some(sought) &&
        cells.get(cell.column) is Some(value) &&
        world.name(sought).has_prefix("=") &&
        world.name(sought) != world.name(value.value)
      })
    Each(each) =>
      each.with_new != Some(false) &&
      @order.may_hold(self.names(world), step, each.where_, cells)
  }
}

///|
/// The same rule, or two that may make sure of a row with one key, for what may be the same row. Where that is
/// so nothing has to be said of the order, and the one finds what the other has done.
fn Judge::may_be_twins(self : Judge, i : Int32, k : Int32) -> Bool {
  self.are_alike(self.tree.doings[i].step(), self.tree.doings[k].step()) &&
  self
  .near(i, k)
  .iter()
  .any(w => {
    let x = self.side(i, w, false)
    let y = self.side(k, w, true)
    guard self.both(x, y, w) is Some(world) else { return false }
    // As if nobody had done anything before them: then most is known of what they are about.
    let p = self.look(world, x, [], 1, only_about=true)
    let q = self.look(world, y, [], 1, only_about=true)
    p.about is Some(a) &&
    q.about is Some(b) &&
    @order.may_be_one(self.names(world), a, b)
  })
}

///|
/// Whether two that nothing says the order of may have to do with each other at all, told by what each may do
/// by itself: one writes a column, makes or removes a row, or touches a key, of a kind that the other has to do
/// with. Which row that is, is not asked. Whatever a rule may do beside any others is of a kind that it may do
/// here: those can only give it another row of the same entity to find, and such a one is looked at here too.
fn Judge::may_meet(self : Judge, i : Int32, j : Int32) -> Bool {
  let x = self.alone[i]
  let y = self.alone[j]
  x.does
  .iter()
  .any(one => {
    y.does
    .iter()
    .any(z => {
      one.0.is_like(z.0) &&
      one.1
      .iter()
      .any(p => z.1.iter().any(q => !@order.either_way(p.act, q.act, true)))
    })
  }) ||
  // Two that both take the row that is there, or make it, go by what the other does with it.
  (
    self.are_alike(self.tree.doings[i].step(), self.tree.doings[j].step()) &&
    (touches(x, y) || touches(y, x))
  )
}

///|
/// Whether the first may write something of a kind that the second asks for.
fn touches(writer : May, reader : May) -> Bool {
  writer.does
  .iter()
  .any(one => {
    one.1.iter().any(d => d.act.changes()) &&
    reader.asks.iter().any(z => one.0.is_like(z.0))
  })
}
