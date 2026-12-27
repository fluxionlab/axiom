// What the turns of a layer need for what they may make and write, read and drawn for all of them at once. It goes by what
// is foretold of them. Nothing hangs on that being right: what is left out is read when its turn comes.

///|
/// Holds and reads what these turns of one rule need, for all of them at once. What cannot be told of one is told
/// when it comes to it.
async fn Work::turns_ahead(self : Work, calls : Array[Call]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let from = calls.map(call => (call.event.node, call.event.stand(self)))
  let rule = calls[0].step.name
  // What is foretold of these alone is not to be taken for all that comes in this layer.
  let apart = {
    ..self,
    coming: [],
    coming_as: Map([]),
    coming_with: ByValue::new(),
    coming_by: Map([]),
    makers: Map([]),
    turning: Map([]),
    turning_as: ByValue::new(),
  }
  let starts : Map[Int32, Unit] = Map([])
  for one in from {
    starts[one.0] = ()
  }
  for _ in 0..<most_rounds {
    let wanted = apart.ask(() => {
      apart.quietly(() => {
        let stands = apart.foreseen(from, rule~)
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
/// Reads and draws what it takes to do what these may do in their layer: for the new rows, for what others are made to
/// point at, and for what is taken from the rows below. It has been foretold for them already.
async fn Work::layer_ahead(self : Work, calls : Array[Call]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let layer = self.root.layer_of(calls[0].event.node)
  let coming : Map[@plan.RowKey, Unit] = Map([])
  let ahead = []
  for one in self.coming {
    coming[{ entity: one.entity, id: one.name, }] = ()
    if one.layer == layer {
      for _ in one.makers {
        ahead.push((one.entity, one.cells))
      }
    }
  }
  self.births_ahead(ahead, coming~)
  self.pointed_at_ahead(calls)
  self.lines_ahead(self.lines_of(layer))
}

///|
/// A rule may make rows point at others, and those have to be there. Reads them for all rows of all rules at
/// once, as far as it can be told now which they are; the rest is read when its turn comes.
async fn Work::pointed_at_ahead(self : Work, calls : Array[Call]) -> Unit {
  let calls = calls.filter(call => {
    let leads = (column : String) => {
      self.leads_to(call.step.entity, column) is Some(_)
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
          Rewrite(columns) => columns.iter().any(leads)
          Moves(..) | Born(_, ..) | Remove => false
        }
      })
    })
  })
  let all : Array[(@plan.StepPlan, @plan.RowKey?, Eyes)] = []
  self.read_ahead(calls, call => {
    let step = call.step
    let stand = call.event.stand(self)
    let none = self.eyes(event=stand.event, was?=stand.was, rule=step.name)
    for host in self.hosts(call.event.node, step, stand).0 {
      match host.row {
        Row(key) => all.push((step, Some(key), on(none, host)))
        _ => all.push((step, None, none))
      }
    }
  })
  self.read_ahead(all, one => {
    let (step, host, eyes) = one
    let look = (column : String, value : @plan.Value) => {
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
            Rewrite(columns) =>
              for one in self.versions {
                if Some(one.row) == host {
                  for column in columns {
                    look(column, one.cells.get(column).unwrap_or(Null))
                  }
                }
              }
            _ => ()
          }
        }
      }
      if yes == Some(true) {
        break
      }
    }
  })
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
/// The lines the rules of this layer may bring something into or take something out of, as far as that is foretold: by
/// the place of the column and the host, how many of its rows may be touched.
fn Work::lines_of(self : Work, layer : Int32) -> Map[(Int32, String), Int32] {
  let out : Map[(Int32, String), Int32] = Map([])
  let lines = self.run.engine.index.lines
  guard !lines.is_empty() else { return out }
  let touch = (
    entity : String,
    was : @plan.Cells?,
    writes : Turnings,
    born : @plan.Cells?,
  ) => {
    guard lines.get(entity) is Some(all) else { return }
    let writes = writes.of
      .iter()
      .filter(one => one.1.iter().any(w => w.layer == layer))
      .to_array()
    for one in all {
      let (place, d) = one
      let own = d.own_columns()
      guard born is Some(_) ||
        writes.iter().any(w => w.0 == GONE || own.contains(w.0)) else {
        continue
      }
      let hosts = []
      let add = (value : @plan.Value?) => {
        if value is Some(Text(id)) && !is_foretold(id) && !hosts.contains(id) {
          hosts.push(id)
        }
      }
      if was is Some(was) {
        add(was.get(d.by))
      }
      if born is Some(born) {
        add(born.get(d.by))
      }
      for w in writes {
        if w.0 == d.by {
          for all in w.1 {
            all.all.each(t => add(t.value))
          }
        }
      }
      for host in hosts {
        // One that is there may be among the first of them, and then the next after it is wanted.
        let more = if was is Some(_) { 1 } else { 0 }
        out[(place, host)] = out.get((place, host)).unwrap_or(0) + more
      }
    }
  }
  for key, writes in self.turning {
    if self.store.base.get(key) is Some(Some(row)) {
      touch(key.entity, Some(row.cells), writes, None)
    }
  }
  for one in self.coming {
    if one.layer == layer {
      touch(one.entity, None, one.turning, Some(one.cells))
    }
  }
  out
}
