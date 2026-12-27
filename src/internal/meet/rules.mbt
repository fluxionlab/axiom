// All that is asked of the check: the rules of an application, each two of them that nothing says the order of.

///|
/// The rules that come of one root, laid out so that each can be judged by itself, and each two.
/// Nothing is dispatched for it and no store is needed.
pub struct Rules {
  priv judge : Judge
}

///|
/// Those of each interaction, of each source and of each clock.
pub fn Rules::of(
  program : @plan.Program,
  most~ : Int32 = most_steps,
) -> Array[Rules] {
  let out : Array[Rules] = []
  let facts = Facts::of(program)
  for tree in @locks.trees(program) {
    let n = tree.doings.length()
    let layers : Array[Array[Int32]] = []
    for i, d in tree.doings {
      while layers.length() <= d.path.length() {
        layers.push([])
      }
      layers[d.path.length()].push(i)
    }
    let layer_of = Array::makei(layers.length(), _ => {
      @order.Layer::new(facts.plain)
    })
    let judge : Judge = {
      program: facts,
      tree,
      takes: facts.takes(tree),
      twice: facts.twice(tree),
      ones: if tree.root is Asked(name) {
        program.ask(name).map_or([], a => a.ones)
      } else {
        []
      },
      layers,
      said: Array::make(layers.length(), None),
      layer_of,
      around: tree.doings.mapi((d, doing) => {
        layer_of[doing.path.length()].around(d)
      }),
      twins: Map([]),
      pieces: Map([]),
      maker_of: Map([]),
      alone: Array::makei(n, _ => May::new()),
      begun_: Map([]),
      ways_of: Map([]),
      earlier: Array::makei(n, _ => []),
      most,
      looked: 0L,
      births: Map([]),
      as_left: false,
    }
    for l in 0..<layers.length() {
      judge.foresee(l)
    }
    out.push({ judge, })
  }
  out
}

///|
/// By entity the first layer in which one of the rules may remove a row of it, or one that it goes along with.
fn Facts::takes(self : Facts, tree : @locks.Tree) -> Map[String, Int32] {
  let out = Map([])
  for d in tree.doings {
    let layer = d.path.length()
    guard d
      .step()
      .branches()
      .iter()
      .any(b => b.1 is Apply(all) && all.iter().any(e => e is Remove)) else {
      continue
    }
    let left = [d.step().entity]
    while left.pop() is Some(entity) {
      guard !(out.get(entity) is Some(first) && first <= layer) else {
        continue
      }
      out[entity] = layer
      for one in self.plain.removed_too(entity) {
        left.push(one.0)
      }
    }
  }
  out
}

///|
/// What causes them all, in words.
pub fn Rules::root(self : Rules) -> String {
  said(self.judge.tree.root)
}

///|
/// The rules by their numbers, layer by layer: only two of one layer can meet.
pub fn Rules::layers(self : Rules) -> Array[Array[Int32]] {
  self.judge.layers.map(l => l.copy())
}

///|
/// How much has been looked at so far. It is counted and not timed, so that it can be told whether it stays little.
pub fn Rules::looked(self : Rules) -> Int64 {
  self.judge.looked
}

///|
pub fn Rules::name(self : Rules, i : Int32) -> String {
  self.judge.tree.doings[i].step().name
}

///|
fn Rules::told(
  self : Rules,
  a : Int32,
  b : String,
  why : Why,
  found : Found,
  pens~ : Array[String] = [],
) -> Meeting {
  let facts = self.judge.program.plain
  let kinds = found.at.map(at => at.kind())
  let whose = []
  for kind in kinds {
    let all = facts.whose(kind)
    if !whose.contains(all) {
      whose.push(all)
    }
  }
  {
    whose,
    idle: pens.filter(pen => {
      !kinds.iter().any(kind => facts.has_a_say(pen, kind))
    }),
    roots: [self.root()],
    a: self.name(a),
    b,
    // With a row that comes or goes all its columns do.
    at: found.at
    .filter(p => !(p is Cell(row, _) && found.at.contains(There(row))))
    .map(p => found.world.say_place(p)),
    when_: found.world.say_all(),
    why: if found.world.strange is [what, ..] {
      Strange(what)
    } else if found.all {
      why
    } else {
      TooMany
    },
  }
}

///|
/// One rule by itself: whether it meets what a decision hands over, and whether two rows of its own set
/// meet each other.
pub fn Rules::alone(
  self : Rules,
  i : Int32,
  all~ : Bool = false,
) -> Array[Meeting] {
  let judge = self.judge
  let out = []
  let step = judge.tree.doings[i].step()
  let first_layer = judge.tree.doings[i].path is []
  let side = judge.side(i, { parts: None, }, false)
  if first_layer {
    let found = judge.solve(judge.begun(side), w => {
      let handed = judge.handed(w, side)
      guard handed.does.length() > 0 else { return [] }
      @order.meets_handed(
        judge.names(w),
        handed,
        judge.look(w, side, handed.came, 1),
      )
    })
    if found is Some(found) {
      out.push(self.told(i, self.name(i), Handed, found))
    }
  }
  if step.host is Each(each) && self.rows_left(i, each) is Some((left, no_say)) {
    let found = judge.settle_far([i], all, far => {
      judge.solve(judge.begun(side), w => {
        let sides = []
        judge.led_by(side, "c", sides, far)
        sides.sort_by((x, y) => judge.place_of(x.d).compare(judge.place_of(y.d)))
        let handed = if first_layer { judge.handed(w, side).came } else { [] }
        let mays = judge.look_in_turn(w, [..sides, side], handed, 2, pair=false)
        let may = mays[mays.length() - 1]
        let hits = @order.rows_clash(judge.names(w), may)
        if no_say {
          hits.append(@order.rows_find(judge.names(w), may))
        }
        hits.filter(at => left is None || left.unwrap().contains(at.kind()))
      })
    })
    if found is Some(found) {
      let pens = each.order_from.unwrap_or([])
      out.push(self.told(i, step.name, Rows, found, pens~))
    }
  }
  out
}

///|
/// In what the rows of a set may meet so that nothing says which is first; None where there is no such thing. The pens that
/// have given them an order may have no say there. Where they have none in anything that they have to do with each other, one
/// must not find what another has written either: `true`. An order by which the first few are told is the rule's own.
fn Rules::rows_left(
  self : Rules,
  i : Int32,
  each : @plan.EachPlan,
) -> (Array[@order.Kind]?, Bool)? {
  guard each.order is By(_) else { return Some((None, false)) }
  guard each.order_from is Some(pens) else { return None }
  let kinds = self.judge.shared_by_rows(i)
  let left = kinds.filter(kind => {
    !pens.iter().any(pen => self.judge.program.plain.has_a_say(pen, kind))
  })
  if left is [] {
    None
  } else {
    Some((Some(left), left.length() == kinds.length()))
  }
}

///|
/// All that two rows of its set may have to do with each other.
fn Judge::shared_by_rows(self : Judge, d : Int32) -> Array[@order.Kind] {
  let touches = @order.Touches::none()
  touches.add(self.alone[d])
  touches.shared(touches)
}

///|
/// Why what is said in this layer is no order at all.
pub fn Rules::against(self : Rules, layer : Int32) -> Array[Meeting] {
  guard self.judge.said[layer] is Some(said) else { return [] }
  said.wrong.map(one => {
    let (a, b) = match one {
      Pens(a, b, _, _) => (a, b)
      By(a, _, _) => (a, a)
      Round([a, b, ..]) => (a, b)
      Round(all) => (all.join(", "), all.join(", "))
    }
    {
      roots: [self.root()],
      a,
      b,
      at: [],
      when_: [],
      whose: [],
      idle: [],
      why: Against(one),
    }
  })
}

///|
/// Two rules of one layer, or one done for two causes (`i` and `j` the same): a case in which they meet
/// and nothing says which is first. None where there is none. Most have nothing to do with each other, and
/// that is told by what each may do by itself; with `all` this is not gone by, so that it can be tried.
pub fn Rules::pair(
  self : Rules,
  i : Int32,
  j : Int32,
  all~ : Bool = false,
) -> Meeting? {
  guard all || self.judge.may_meet(i, j) else { return None }
  let judge = self.judge
  judge.births.clear()
  let mut found = self.pair_(i, j, all)
  if found is Some({ why: Meet, .. } as meeting) && !judge.births.is_empty() {
    let columns = judge.births.keys().collect()
    judge.as_left = true
    if self.pair_(i, j, all) is None {
      found = Some({ ..meeting, why: Birth(columns.join(", ")), })
    }
    judge.as_left = false
  }
  found
}

///|
fn Rules::pair_(self : Rules, i : Int32, j : Int32, all : Bool) -> Meeting? {
  let pens = self.judge.between(i, j).map_or([], between => between.pens)
  for one in self.beside(i, j) {
    let (a, b, world, why, left) = one
    let meet = (w : World, items : Int32, far : Far) => {
      let hits = self.judge.pair(w, a, b, items, far)
      match left {
        Some(left) => hits.filter(at => left.contains(at.kind()))
        None => hits
      }
    }
    let found = self.judge.settle_far([i, j], all, far => {
      match self.judge.solve(world, w => meet(w, 1, far)) {
        // They may find what each other has done because of one row, and that may matter to another.
        None if share(a.rule.step, b.rule.step) =>
          self.judge.solve(world, w => meet(w, 2, far))
        found => found
      }
    })
    if found is Some(found) {
      return Some(self.told(i, self.name(j), why, found, pens~))
    }
  }
  None
}

///|
/// In which ways the two come to stand beside each other, those left out in which it is said which of
/// them is first. Where it is said by those that have a say in something they have to do with, and not in all of it, the rest is
/// told with it: of that it is not said.
fn Rules::beside(
  self : Rules,
  i : Int32,
  j : Int32,
) -> Array[(Side, Side, World, Why, Array[@order.Kind]?)] {
  let judge = self.judge
  let out = []
  // What is only listed comes last, so that it does not hide what is asked for.
  let ties = []
  let left = match judge.between(i, j) {
    Some(between) => between.left_out(judge.program.plain)
    None => []
  }
  for way in judge.ways(i, j) {
    let a = judge.side(i, way, false)
    let b = judge.side(j, way, true)
    guard judge.both(a, b, way) is Some(world) else { continue }
    guard judge.turns(i, j) is Some((p, q)) else {
      out.push((a, b, world, Why::Meet, None))
      continue
    }
    if left is [_, ..] {
      out.push((a, b, world, Meet, Some(left)))
    }
    guard p.place == q.place else { continue }
    if @order.level(p, q) is Some(level) {
      out.push((a, b, world, Level(level), None))
      continue
    }
    let u = judge.stand(world, a.d, a.tags)
    let v = judge.stand(world, b.d, b.tags)
    // One row has caused both: nothing is left to tell them apart. One rule is not caused twice by one row.
    let one = world.copy()
    one.merge(u.event.id(), v.event.id())
    if one.settle() {
      out.push((a, b, one, Level(OneCause), None))
    }
    // Two rows have, and they are alike in all that is gone by: the ids tell it.
    let two = world.copy()
    two.set_apart(u.event.id(), v.event.id())
    for k, by in p.by {
      two.merge(
        two.name(two.eval(by.0, a.layer, u, None)),
        two.name(two.eval(q.by[k].0, b.layer, v, None)),
      )
    }
    if two.settle() {
      ties.push((a, b, two, Why::Tie, None))
    }
  }
  [..out, ..ties]
}
