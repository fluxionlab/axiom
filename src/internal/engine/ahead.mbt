// What the turns of a layer need for what they may make and write, read and drawn for all of them at once. It goes by what
// is foretold of them. Nothing hangs on that being right: what is left out is read when its turn comes.

///|
/// Holds and reads what these turns of one rule need, for all of them at once. What cannot be told of one is told
/// when it comes to it.
async fn Work::turns_ahead(self : Work, calls : Array[Call]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let from = calls.map(call => (call.event.node, call.event.stand(self)))
  let rule = calls[0].step.name
  let apart = self.since_then(calls[0].event.node, rule)
  let starts : Map[Int32, Unit] = Map([])
  for one in from {
    starts[one.0] = ()
  }
  let mut asked = 0
  for _ in 0..<most_rounds {
    let wanted = apart.ask(() => {
      apart.quietly(() => {
        let stands = apart.foreseen(from, rule~)
        // Each may take another reading to know what the next one goes by. What is left then is read in its turn.
        asked += 1
        if asked <= most_rounds {
          for n, more in apart.one_by_one(calls) {
            stands[n].append(more)
          }
        }
        let wanted = @hold.Wanted::new()
        for n, node in self.root.nodes {
          guard stands[n] is [_, ..] else { continue }
          if starts.contains(n) {
            wanted.also(apart.collect(_ => stands[n], hint=true, only=n, rule~))
          } else if node.from is Some(by) && starts.contains(by.node) {
            // What it does to a row takes no more than this before the next layer begins.
            wanted.also(
              apart.collect(_ => stands[n], hint=true, only=n, now_only=true),
            )
          }
        }
        if !self.store.lacks.is_empty() {
          raise @eval.Short::NotRead(Host, [])
        }
        wanted
      })
    })
    guard wanted.weight() > 0 else { break }
    self.hold_late(wanted)
    guard self.dry is None else { break }
  }
  apart.layer_ahead(calls)
}

///|
/// The same dispatch with nothing foretold in it yet, for what one rule does that the node causes: all that comes before
/// the rule is done by now, so nothing foretold of that is to be waited for any more. And what is foretold of this rule
/// alone is not to be taken for all that comes in the layer.
fn Work::since_then(self : Work, node : Int32, rule : String) -> Work {
  {
    ..self,
    coming: [],
    coming_as: Map([]),
    coming_with: ByValue::new(),
    coming_by: Map([]),
    makers: Map([]),
    turning: Map([]),
    turning_as: ByValue::new(),
    since: Some((self.root.layer_of(node), rule)),
  }
}

///|
/// Reads and draws what it takes to do what these may do in their layer: for the new rows, for what others are made to
/// point at, and for what is taken from the rows below. It has been foretold for them already, and what cannot be told
/// beforehand is read as if each were the first. `calls`: in the order in which they have their turns.
async fn Work::layer_ahead(self : Work, calls : Array[Call]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let layer = self.root.layer_of(calls[0].event.node)
  let coming : Map[@plan.RowKey, Unit] = Map([])
  let foretold = []
  for one in self.coming {
    coming[{ entity: one.entity, id: one.name, }] = ()
    if one.layer == layer {
      for maker in one.makers {
        foretold.push((maker, one.entity, one.cells))
      }
    }
  }
  let ahead = all_to_come(calls, self.as_if_first(calls), foretold)
  self.births_ahead(ahead, coming~)
  let into = self.pointed_at_ahead(calls)
  for at, _ in self.lines_behind(ahead) {
    into[at] = ()
  }
  self.totals_ahead(layer)
  self.lines_ahead(self.lines_of(layer, into))
}

///|
/// A rule may make rows point at others, and those have to be there. Reads them for all rows of all rules at
/// once, as far as it can be told now which they are; the rest is read when its turn comes. Gives back the lines
/// that rows come into where a rule says of which group they are: the place of the column, and the group.
async fn Work::pointed_at_ahead(
  self : Work,
  calls : Array[Call],
) -> Map[(Int32, String), Unit] {
  let into : Map[(Int32, String), Unit] = Map([])
  let calls = calls.filter(call => {
    let leads = (column : String) => {
      self.leads_to(call.step.entity, column) is Some(_) ||
      self.facts().groups.contains((call.step.entity, column))
    }
    call.step.arms
    .iter()
    .any(arm => {
      arm.then is Apply(effects) &&
      effects
      .iter()
      .any(effect => {
        match effect {
          Set(cell) | SetIfGiven(cell) => leads(cell.column)
          Moves(..) | Born(_, ..) | Remove => false
        }
      })
    })
  })
  let all : Array[(@plan.StepPlan, Eyes)] = self.told_ahead(calls, call => {
    let step = call.step
    let stand = call.event.stand(self)
    let none = self.eyes(event=stand.event, was?=stand.was, rule=step.name)
    self.hosts(call.event.node, step, stand).0.map(host => {
      (step, if host.row is Row(_) { on(none, host) } else { none })
    })
  })
  self.read_ahead(all, even_one=true, one => {
    let (step, eyes) = one
    let then : @plan.Cells = Map([])
    let look = (column : String, value : @plan.Value) => {
      then[column] = value
      if self.leads_to(step.entity, column) is Some(entity) &&
        value is Text(id) &&
        !is_foretold(id) {
        ignore(self.store.get({ entity, id, }))
      }
    }
    for arm in step.arms {
      let yes = match arm.if_ {
        Always | Otherwise => Some(true)
        When(cond) => Some(@eval.holds(cond, eyes))
        Judged(_, _, _, called=_) => None
      }
      if yes == Some(false) {
        continue
      }
      if arm.then is Apply(effects) {
        for effect in effects {
          match effect {
            Set(cell) => look(cell.column, @eval.value(cell.value, eyes))
            SetIfGiven(cell) =>
              if @eval.value(cell.value, eyes) is One(m) &&
                m.get("to") is Some(value) {
                look(cell.column, value)
              }
            _ => ()
          }
        }
        if eyes.host is Some(Row(row)) && self.store.get(row) is Some(was) {
          self.comes_into(row.entity, was.cells, then, into)
        }
        then.clear()
      }
      if yes == Some(true) {
        break
      }
    }
  })
  into
}

///|
/// The lines a row comes into when these columns of it are written.
fn Work::comes_into(
  self : Work,
  entity : String,
  was : @plan.Cells,
  then : @plan.Cells,
  into : Map[(Int32, String), Unit],
) -> Unit raise @eval.Short {
  let now = was.copy()
  for column, value in then {
    now[column] = value
  }
  for place, d in self.program().derived {
    guard d.source == entity &&
      !(d.formula is Lookup(_)) &&
      d.by.columns().iter().any(c => then.contains(c)) &&
      self.store.group_in(d, now) is Some(of) &&
      self.store.group_in(d, was) != Some(of) &&
      !is_foretold(of) else {
      continue
    }
    let there = self.store
      .hosts_in(d, of)
      .iter()
      .any(id => self.store.get({ entity: d.entity, id, }) is Some(_))
    if !there {
      for at, _ in self.lines_begun(d, now) {
        into[at] = ()
      }
    } else if d.formula is (Latest(..) | Earliest(..)) {
      into[(place, of)] = ()
    }
  }
}

///|
/// The entity this column refers to.
fn Work::leads_to(self : Work, entity : String, column : String) -> String? {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(column) is Some(column) else {
    return None
  }
  column.ty.points_to()
}

///|
/// Reads the rows that have a total to which the rules of this layer may add something, or from which they may take it:
/// for all of them at once, as far as it is foretold.
async fn Work::totals_ahead(self : Work, layer : Int32) -> Unit {
  let of : Map[(Int32, String), @plan.DerivedPlan] = Map([])
  self.taken_from(self.run.engine.index.taken, layer, (
    place,
    d,
    group,
    _,
    moves,
  ) => if moves { of[(place, group)] = d })
  self.read_ahead(of.to_array(), one => {
    let ((_, group), d) = one
    each_as_far(self.store.hosts_in(d, group), id => {
      ignore(self.store.get({ entity: d.entity, id, }))
    })
  })
}

///|
/// The lines the rules of this layer may bring something into or take something out of, as far as that is foretold: by
/// the place of the column and the group, how many of its rows may be touched. `into`: some that are known to be.
fn Work::lines_of(
  self : Work,
  layer : Int32,
  into : Map[(Int32, String), Unit],
) -> Map[(Int32, String), Int32] {
  let out : Map[(Int32, String), Int32] = Map([])
  for at, _ in into {
    out[at] = 0
  }
  let written : Map[(Int32, String), Int32] = Map([])
  self.taken_from(self.run.engine.index.lines, layer, (
    place,
    d,
    of,
    there,
    moves,
  ) => {
    if there {
      // One that is there may be among the first of them, and then the next after it is wanted: of one that is written
      // the database cannot tell any more where it stands, though it may stand as before.
      written[(place, of)] = written.get((place, of)).unwrap_or(0) + 1
      if moves && !out.contains((place, of)) {
        out[(place, of)] = 0
      }
    } else if !out.contains((place, of)) && self.is_for_one_there(d, of) {
      out[(place, of)] = 0
    }
  })
  // Where all of a group may go, the row that stands for them goes too, and whoever puts one there after that is the
  // first again.
  let may_go : Map[(String, String), (@plan.DerivedPlan, Int64)] = Map([])
  self.taken_from(self.run.engine.index.taken, layer, (_, d, of, there, moves) => {
    if there && moves && self.projects(d) {
      let many = may_go.get((d.entity, of)).map_or(0L, x => x.1)
      may_go[(d.entity, of)] = (d, many + 1L)
    }
  })
  let again = []
  for at, one in may_go {
    let (d, many) = one
    let row = self.store.base.get({ entity: d.entity, id: id_of_group(at.1), })
    if row is Some(Some(was)) &&
      was.cells.get(d.column) is Some(Int(n)) &&
      n <= many {
      again.push((d.entity, was.cells))
    }
  }
  for at, _ in self.lines_behind(again) {
    if !out.contains(at) {
      out[at] = 0
    }
  }
  for at, _ in out {
    if written.get(at) is Some(many) {
      out[at] = many
    }
  }
  out
}

///|
/// Tells of all that is computed whether the rules of this layer may touch a row it is taken from, as far as that is
/// foretold: which one it is, its place, the group, whether the one touched is in that group already, and whether what is
/// computed may be another by that. Where it can be told that it stays as it is, it is not.
fn Work::taken_from(
  self : Work,
  computed : Map[String, Array[(Int32, @plan.DerivedPlan)]],
  layer : Int32,
  tell : (Int32, @plan.DerivedPlan, String, Bool, Bool) -> Unit,
) -> Unit {
  guard !computed.is_empty() else { return }
  // `there`: it is there already, and not only now born.
  let touch = (
    key : @plan.RowKey,
    cells : @plan.Cells,
    writes : Turnings,
    there : Bool,
  ) => {
    guard computed.get(key.entity) is Some(all) else { return }
    let every = writes.of
    let writes = every
      .iter()
      .filter(one => one.1.iter().any(w => w.layer == layer))
      .to_array()
    for one in all {
      let (place, d) = one
      let own = d.own_columns()
      guard !(there && writes is []) else { continue }
      let stays = there &&
        (
          !writes.iter().any(w => w.0 == GONE || own.contains(w.0)) ||
          (
            every
            .iter()
            .filter(w => w.0 == GONE || own.contains(w.0))
            .to_array()
            is [
              (column, [{ all: [{ value: Some(value), .. }], untold: None, .. }]
              ),
            ] &&
            column != GONE &&
            self.comes_to_the_same(key, d, cells, column, value)
          )
        )
      let was = if there {
        self.known_group(() => self.store.group_in(d, cells))
      } else {
        self.told_group(d, cells)
      }
      if was is Some(of) {
        tell(place, d, of, there, !stays)
      }
      if stays {
        continue
      }
      let come = []
      for cells in written_into(d.by.columns(), cells, writes) {
        if self.told_group(d, cells) is Some(of) &&
          Some(of) != was &&
          !come.contains(of) {
          come.push(of)
          tell(place, d, of, false, true)
        }
      }
    }
  }
  for key, writes in self.turning {
    if self.store.base.get(key) is Some(Some(row)) {
      touch(key, row.cells, writes, true)
    }
  }
  for one in self.coming {
    if one.layer == layer {
      touch(
        { entity: one.entity, id: one.name, },
        one.cells,
        one.turning,
        false,
      )
    }
  }
}

///|
/// The row as it may be once these columns of it are written, as far as it is told what into them. None where nothing is
/// written into any of them, or where there would be too many ways.
fn written_into(
  columns : Array[String],
  cells : @plan.Cells,
  writes : Array[(String, Array[Writes])],
) -> Array[@plan.Cells] {
  let mut ways = [cells]
  let mut any = false
  for one in writes {
    let (column, turned) = one
    guard columns.contains(column) else { continue }
    let values = []
    for of in turned {
      for told in of.all {
        if told.value is Some(value) && !values.contains(value) {
          values.push(value)
        }
      }
    }
    guard values is [_, ..] else { continue }
    guard values.length() * ways.length() <= NEAR else { return [] }
    any = true
    let more = []
    for way in ways {
      for value in values {
        let way = way.copy()
        way[column] = value
        more.push(way)
      }
    }
    ways = more
  }
  if any {
    ways
  } else {
    []
  }
}

///|
/// Whether what is computed is what it was once this one column of the row has this value. Where that cannot be told, it
/// is not.
fn Work::comes_to_the_same(
  self : Work,
  key : @plan.RowKey,
  d : @plan.DerivedPlan,
  was : @plan.Cells,
  column : String,
  value : @plan.Value,
) -> Bool {
  guard self.program().entity(d.entity) is Some(plan) &&
    plan.column(d.column) is Some({ ty, .. }) else {
    return false
  }
  let now = was.copy()
  now[column] = value
  let view = (cells : @plan.Cells) => {
    let eyes : &@eval.View = self.eyes(line=Kept(key, cells))
    Some(eyes)
  }
  let named = (key : @plan.Cells) => self.store.group_with(d, key)
  (stays(d, Some(was), Some(now)) ||
  self.quietly(() => {
    match d.formula {
      Count | Sum(_) =>
        @derive.touched(d, ty~, key, was=view(was), now=view(now), named~, _ => {
          None
        })
        is []
      Latest(..) | Earliest(..) =>
        @derive.lines_moved(d, ty~, was=view(was), now=view(now), named~) is []
      Lookup(_) => true
    }
  })) catch {
    _ => false
  }
}

///|
/// The group of a row that is still to be born, where that can be told and is not one of another that is.
fn Work::told_group(
  self : Work,
  d : @plan.DerivedPlan,
  cells : @plan.Cells,
) -> String? {
  guard d.by
    .columns()
    .iter()
    .all(c => {
      match cells.get(c) {
        None => false
        Some(Text(id)) => !is_foretold(id)
        Some(_) => true
      }
    }) else {
    return None
  }
  self.known_group(() => self.store.group_in(d, cells))
}
