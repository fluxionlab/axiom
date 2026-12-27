// One dispatch that has not been, with what causes what in it, and the names that go with that: which row has caused a
// rule, which row a rule is about, which one it makes.

///|
/// Up to which rule on their way the two are done for the same rows. From `parts` on each goes its own
/// way: it is a rule that goes through a set, done for two of its rows. None: they part only because
/// they are two rules, or come of two effects.
priv struct Way {
  parts : Int32?
}

///|
priv struct Judge {
  program : Facts
  tree : @locks.Tree
  /// See `World::takes`.
  takes : Map[String, Int32]
  /// See `World::twice`.
  twice : Map[(String, Int32), Twice]
  /// Of which entities a decision hands over one row at most.
  ones : Array[String]
  layers : Array[Array[Int32]]
  /// By layer, who is said to come first by those that have a say. None as long as that is not known.
  said : Array[Said?]
  /// What each may do, whatever those before it do, and what follows from it for the others.
  layer_of : Array[@order.Layer]
  /// By its number, the others of its layer as each rule finds them.
  around : Array[@order.Around]
  /// Whether two may be about the very same row, key or set, and be the same or make the same.
  twins : Map[(Int32, Int32), Bool]
  /// The turns there are names for, and by the number of each which rule it is.
  pieces : Map[String, Int32]
  maker_of : Map[Int32, Int32]
  /// What each may do by itself, looked at roughly.
  alone : Array[May]
  /// The world in which one is done, of which nothing else is said yet.
  begun_ : Map[Int32, World]
  /// In which ways two can both come of one dispatch, once that has been asked.
  ways_of : Map[(Int32, Int32), Array[Way]]
  /// Those that may come before it and give a key to a row, or take it from one, or make a row, where
  /// it goes by that; and for which cause.
  earlier : Array[Array[(Int32, Way)]]
  /// How much it looks at of one pair: see `most_steps`.
  most : Int32
  /// How much it has looked at so far, of all.
  mut looked : Int64
  /// The columns of new rows that whoever makes them changes at once, where somebody has looked at such a row.
  births : Map[String, Unit]
  /// A new row is only what whoever makes it leaves, and not what it is born with. That is how it is; it is asked to
  /// say why two meet.
  mut as_left : Bool
}

///|
fn Judge::base(self : Judge) -> World {
  let world = World::new(self.program, self.takes, self.twice)
  for v in [@plan.Value::Null, Bool(true), Bool(false)] {
    ignore(world.name(v))
  }
  if self.tree.root is Asked(name) && self.program.ask(name) is Some(ask) {
    // A payload that is not so is refused before any rule has its turn.
    for check in ask.checks {
      world.musts.push({ cond: check.cond, host: None, event: None, })
    }
    let mut before : (@plan.RowKey, @plan.WhoPlan)? = None
    for i, who in ask.who.layers() {
      guard who.of is Some(entity) else { break }
      let id = match before {
        Some((row, above)) =>
          match above.layer {
            Some(l) =>
              match world.along(row, l.through.hops, l.through.column, 0) {
                Text(id) => id
                _ => "?me\{i}"
              }
            None => "?me\{i}"
          }
        None => "?me\{i}"
      }
      let row = world.row(entity.name, id)
      world.latest[world.find(id)] = -1
      world.is_there(row, 0)
      world.me.push((entity.name, who.name, id))
      before = Some((row, who))
    }
  }
  world
}

///|
fn Judge::payload(self : Judge, world : World) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  if self.tree.root is Asked(name) && self.program.ask(name) is Some(ask) {
    for item in ask.items {
      let name = "?in \{item.name}"
      out[item.name] = Text(name)
      if !(item.ty is (Opt(_) | Edit(_))) {
        world.some[name] = ()
      }
      match item.ty.bare() {
        OneOf(all) => world.domain[name] = all.map(x => "=\{x}")
        Bool => world.domain[name] = ["=true", "=false"]
        Id(_) => world.latest[world.find(name)] = -1
        _ => ()
      }
    }
  }
  out
}

///|
/// By which name this turn of the rule goes. `tags`: for each rule on the way, for which of its rows.
fn piece_of(d : Int32, tags : Array[String]) -> String {
  "\{d}[\{tags.join("")}]"
}

///|
/// What has caused it, in this world.
fn Judge::stand(
  self : Judge,
  world : World,
  d : Int32,
  tags : Array[String],
) -> Stand {
  let piece = piece_of(d, tags)
  if world.stands.get(piece) is Some((stand, at)) && at == world.turned {
    return stand
  }
  let doing = self.tree.doings[d]
  let event = self.event(world, doing.node, tags)
  let was = match event {
    Caused(row, cells) => Some(At::Kept(row, cells))
    x => Some(x)
  }
  let stand : Stand = { event, was, }
  world.stands[piece] = (stand, world.turned)
  stand
}

///|
fn Judge::event(
  self : Judge,
  world : World,
  node : Int32,
  tags : Array[String],
) -> At {
  let it = self.tree.nodes[node]
  let entity = it.plan.entity
  guard it.plan.from is Some(from) else {
    if self.tree.root is Asked(_) {
      return Given(entity, "?event", self.payload(world))
    }
    let row = world.row(entity, "?start")
    world.latest[world.find("?start")] = -1
    world.is_there(row, 0)
    return Kept(row, world.cells(row, 0))
  }
  let layer = if it.by < 0 {
    1
  } else {
    self.tree.doings[it.by].path.length() + 1
  }
  let row = if it.by < 0 {
    let id = "?decided \{entity} \{tags.get(0).unwrap_or("a")}"
    world.born[world.find(id)] = 0
    world.row(entity, id)
  } else if it.newborn {
    self.newborn(world, it.by, from, entity, tags, layer)
  } else {
    self.host(world, it.by, tags, from.branch)
  }
  if it.plan.happens is Enters(column~, state~) {
    world.let_(row, column, layer, Text(state))
  }
  // What it was like when that happened, as far as nobody has changed it before the layer was over.
  let was = self.tree.doings
    .iter()
    .find_first(d => d.node == node)
    .map_or([], d => d.was)
  if was is [one] {
    for column, lit in one {
      if value_of(lit) is Some(v) {
        world.let_(row, column, layer, v)
      }
    }
  }
  // What has happened to it has happened, also where it is taken away before the layer is over.
  if world.may_have_gone(entity, layer) {
    world.is_one(row.id)
  } else {
    world.is_there(row, layer)
  }
  let row = world.row(row.entity, row.id)
  Caused(row, world.cells(row, layer))
}

///|
/// The row a rule on the way was about.
fn Judge::host(
  self : Judge,
  world : World,
  d : Int32,
  tags : Array[String],
  branch : @plan.BranchPlan,
) -> @plan.RowKey {
  let step = self.tree.doings[d].step()
  let layer = self.tree.doings[d].path.length()
  let entity = step.entity
  let stand = self.stand(world, d, tags)
  let piece = piece_of(d, tags[:layer].to_owned())
  let by_key = (key : Int32, cells : Array[@plan.CellPlan]) => {
    guard self.program.limits_of(entity) is Some(limits) &&
      limits.keys.get(key) is Some(plan) else {
      return world.row(entity, world.short("?host \{piece}"))
    }
    let of : @plan.Cells = Map([])
    for cell in cells {
      of[cell.column] = world.eval(cell.value, layer, stand, None)
    }
    match world.key_name(plan, of) {
      Some(name) if !is_any(name) => {
        // Where one may be taken away in this very layer, the key may be another's by the time it is looked for; and
        // where one may be given it, that one need not have had it when the layer began.
        let given = world.twice.get((entity, key)) is Some(all) &&
          all.changes.contains(layer)
        let row = if world.may_have_gone(entity, layer + 1) || given {
          let row = world.row(entity, world.short("?host \{piece}"))
          for c in plan.columns {
            if !plan.pair &&
              (!given || world.steady(entity, c)) &&
              of.get(c) is Some(value) {
              world.let_(row, c, layer, value)
            }
          }
          row
        } else {
          world.row_with(entity, key, plan, name, layer)
        }
        row
      }
      _ => world.row(entity, world.short("?host \{piece}"))
    }
  }
  let row = match step.host {
    At(OwnRow) => world.row(entity, stand.event.id())
    At(ById(ast, missing=_)) | At(ByMaybe(ast, none=_, missing=_)) =>
      match world.eval(ast, layer, stand, None) {
        Text(id) => world.row(entity, id)
        _ => world.row(entity, world.short("?host \{piece}"))
      }
    At(ByKey(key~, cells, missing=_)) => by_key(key, cells)
    At(OrBorn(key~, cells, rest=_)) => by_key(key, cells)
    Each(each) => {
      let of = match world.eval(each.of, layer, stand, None) {
        Text(of) => of
        _ => world.short("?of \{piece}")
      }
      let anchor = world.row(each.anchor, of)
      let row = world.item(
        "\{piece} \{tags.get(layer).unwrap_or("a")}",
        each,
        entity,
        anchor.id,
        layer,
      )
      world.must("set \{piece} \{tags.get(layer).unwrap_or("a")}", {
        cond: each.where_,
        host: Some((row, -1)),
        event: event_row(stand),
      })
      row
    }
  }
  if branch is Arm(n) {
    // What it has gone by is so, as far as it never changes.
    for i, arm in step.arms {
      guard i <= n else { break }
      if arm.if_ is When(cond) {
        world.must("arm \{piece} \{tags.get(layer).unwrap_or("a")} \{n} \{i}", {
          cond: if i == n {
            cond
          } else {
            Apply(Not, [cond])
          },
          host: Some((row, -1)),
          event: event_row(stand),
        })
      }
    }
  }
  row
}

///|
fn event_row(stand : Stand) -> (@plan.RowKey, Int32)? {
  match stand.event {
    Row(row) | Caused(row, _) | Kept(row, _) => Some((row, -1))
    Given(_, _, _) => None
  }
}

///|
/// The row a rule on the way has made.
fn Judge::newborn(
  self : Judge,
  world : World,
  d : Int32,
  from : @plan.FromPlan,
  entity : String,
  tags : Array[String],
  layer : Int32,
) -> @plan.RowKey {
  let step = self.tree.doings[d].step()
  let stand = self.stand(world, d, tags)
  let of_set = step.host is Each(_)
  let depth = layer - 1 + (if of_set { 1 } else { 0 })
  let name = world.short(
    "?new \{piece_of(d, tags[:depth].to_owned())}.\{@debug.to_string(from.branch)}.\{from.effect}",
  )
  let host = match from.branch {
    Arm(_) => {
      // Something has been done with it.
      let host = self.host(world, d, tags, from.branch)
      world.is_one(host.id)
      Some(host)
    }
    _ => None
  }
  let mut cells : Array[@plan.CellPlan] = []
  for one in step.branches() {
    if one.0 == from.branch &&
      one.1 is Apply(effects) &&
      effects.get(from.effect) is Some(Born(entity=_, all)) {
      cells = all
    }
  }
  let known : @plan.Cells = Map([])
  for cell in cells {
    let stays = @order.is_plain(cell.value, path => {
      path.hops is [] && world.steady(step.entity, path.column)
    })
    known[cell.column] = if !stays {
      Text("\{name}.\{cell.column}")
    } else {
      world.eval(cell.value, layer - 1, stand, host)
    }
  }
  if self.program.entity(entity) is Some(plan) {
    for column in plan.columns {
      guard !known.contains(column.name) else { continue }
      match column.how {
        Kept(Ok(value)) => known[column.name] = value
        Kept(Err(_)) => known[column.name] = Null
        Caller(kind) =>
          if world.me.iter().find_first(l => l.0 == kind || l.1 == kind)
            is Some(layer) {
            known[column.name] = Text(world.find(layer.2))
          }
        _ => ()
      }
    }
  }
  let mut row = world.row(entity, name)
  world.is_one(name)
  // Where one may have gone, the one that had the key before is another.
  if !world.may_have_gone(entity, layer) &&
    self.program.limits_of(entity) is Some(limits) {
    let sought = match self.program.plain.sure_of(step) {
      Some({ key, same_key: true, .. }) if from.branch is (Newborn | Missing) &&
        entity == step.entity => Some(key)
      _ => None
    }
    for i, plan in limits.keys {
      // Only of the key that was looked for is it known that no other had it.
      if sought == Some(i) &&
        plan.columns.iter().all(c => known.contains(c)) &&
        plan.while_ is None &&
        world.key_name(plan, known) is Some(key) {
        let other = world.row_with(entity, i, plan, key, layer - 1)
        world.merge(other.id, row.id)
        break
      }
    }
  }
  row = world.row(entity, name)
  let at = world.find(name)
  match world.born.get(at) {
    Some(x) if x != layer - 1 => world.dead = true
    _ => world.born[at] = layer - 1
  }
  if world.latest.get(at) is Some(x) && x < layer - 1 {
    world.dead = true
  }
  // That is what it says now as well, unless somebody has written into it since it was born.
  let before = self.layer_of[layer - 1]
  for column, value in known {
    if world.steady(entity, column) || !before.is_written(entity, column) {
      world.let_(row, column, layer, value)
    }
  }
  world.row(entity, name)
}

///|
/// The ways in which both can come of one dispatch.
fn Judge::ways(self : Judge, i : Int32, j : Int32) -> Array[Way] {
  let out : Array[Way] = []
  let p = self.tree.doings[i].path
  let q = self.tree.doings[j].path
  // Whether a rule brings the same about for more than one row, being done once. No rule is caused by a
  // row being removed, so the rows that go along with one do not count.
  let several = (d : Int32) => {
    d < 0 ||
    (self.tree.doings[d].step().host is Each(each) && each.take != Some(1))
  }
  let mut one = i != j
  for l in 0..<p.length() {
    if p[l].0 != q[l].0 {
      if p[l].0 < 0 && q[l].0 < 0 {
        ()
      }
      break
    }
    let only_one = p[l].0 < 0 && self.ones.contains(self.root_entity(i))
    if several(p[l].0) && !only_one {
      out.push({ parts: Some(l), })
    }
    if p[l].1 != q[l].1 {
      if !(p[l].1 is Newborn || q[l].1 is Newborn) {
        one = false
      }
      break
    }
  }
  if one {
    out.push({ parts: None, })
  }
  out
}

///|
fn tags_of(n : Int32, way : Way, second : Bool) -> Array[String] {
  Array::makei(n + 1, l => {
    match way.parts {
      Some(at) if second && l >= at => "b"
      _ => "a"
    }
  })
}

///|
/// Of which entity the row is that the decision has handed over, on the way to this rule.
fn Judge::root_entity(self : Judge, d : Int32) -> String {
  let mut at = self.tree.doings[d].node
  while self.tree.nodes[at].by >= 0 {
    at = self.tree.doings[self.tree.nodes[at].by].node
  }
  self.tree.nodes[at].plan.entity
}
