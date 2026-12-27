///|
/// Whether these rows were let into their states rightly: what a state asks of whoever comes into it has
/// to hold when the layer that has brought it there is done. Where several do not hold, the first that is declared is
/// told, whichever row it is about: the order of the rows goes by their ids.
async fn Work::gates_hold(self : Work, entered : Array[Entered]) -> Unit {
  guard entered is [_, ..] else { return }
  let kept = AsKept::new(self, Touched::new())
  for limits in self.program().limits {
    for gate in limits.gates {
      let mine = entered.filter(one => {
        one.row.entity == limits.entity &&
        one.column == gate.column &&
        one.state == gate.state
      })
      self.read_ahead(mine, one => {
        ignore(@eval.holds(gate.cond, self.eyes(host=Row(one.row))))
      })
      let not_so = []
      for one in mine {
        let (yes, places) = self.gate_holds(gate, one)
        self.ledger.looked(
          places,
          true,
          "what \{one.row.entity}.\{one.column} asks of \{one.state}",
        )
        if !yes {
          not_so.push(one)
        }
      }
      guard not_so is [first, ..] else { continue }
      if kept.get() is Some((kept, _)) {
        kept.read_ahead(not_so, one => {
          ignore(@eval.holds(gate.cond, kept.eyes(host=Row(one.row))))
        })
        let mut yes = true
        for one in not_so {
          yes = yes && kept.gate_holds(gate, one).0
        }
        if yes {
          continue
        }
      }
      raise @run.Stop::Refused(
        gate.or_refuse,
        at="\{first.row.entity}.\{first.state}",
        about=None,
      )
    }
  }
}

///|
async fn Work::gate_holds(
  self : Work,
  gate : @plan.GatePlan,
  one : Entered,
) -> (Bool, Array[Place]) {
  let eyes = self.eyes(host=Row(one.row))
  self.weigh(() => self.ask(() => @eval.holds(gate.cond, eyes)))
}

///|
/// All that has to hold when a dispatch is over, before anything of it is written.
async fn Work::close(self : Work) -> Unit {
  self.gates_hold(self.still_there(self.entered[self.gated:].to_owned()))
  let new : Map[@plan.RowKey, Unit] = Map([])
  for key, row in self.store.now.copy() {
    if row is Some(row) && self.is_new(key, row) {
      new[key] = ()
    }
  }
  // A column that is read from a row above has changed without the row itself being touched.
  for key in self.looked_up_anew() {
    new[key] = ()
  }
  // One more and one less, and a total is what it was. Of a set the decision went by it is asked all the same, for
  // it counts others now.
  for one in self.ledger.sets {
    for total in self.totals_of(one.set, None) {
      if total.0 is Cell(key, _) && self.store.now.get(key) is Some(Some(_)) {
        new[key] = ()
      }
    }
  }
  self.limits_hold(new.keys().collect())
  if !self.once_more() {
    self.still_true()
  }
  self.doors_are_shut()
}

///|
/// Of a row that has gone it was asked before it went.
async fn Work::still_there(
  self : Work,
  entered : Array[Entered],
) -> Array[Entered] {
  let out = []
  self.read_ahead(entered, one => ignore(self.store.get(one.row)))
  for one in entered {
    if self.ask(() => self.store.get(one.row) is Some(_)) {
      out.push(one)
    }
  }
  out
}

///|
/// Whether anything of the row is other than the database has it.
fn Work::is_new(self : Work, key : @plan.RowKey, row : @plan.Stored) -> Bool {
  match self.store.base.get(key) {
    Some(Some(was)) => was.cells != row.cells
    _ => true
  }
}

///|
/// What each of these rows has to hold by itself. Where several do not hold, the first that is declared
/// is told, whichever row it is about.
async fn Work::limits_hold(self : Work, keys : Array[@plan.RowKey]) -> Unit {
  for limits in self.program().limits {
    let mine = keys
      .filter(key => key.entity == limits.entity)
      .map(key => (key, self.eyes(host=Row(key))))
    for check in limits.checks {
      let all = parts(check.cond)
      self.read_ahead(mine, one => {
        for part in all {
          ignore(@eval.holds(part, one.1))
        }
      })
      for one in mine {
        let (key, eyes) = one
        for part in all {
          let (yes, places) = self.weigh(() => {
            self.ask(() => @eval.holds(part, eyes))
          })
          if self.bounds(key.entity, part) {
            self.ledger.looked(places, true, "a check of \{key.entity}")
          }
          guard yes else {
            raise @run.Stop::Refused(check.or_refuse, at=key.entity, about=None)
          }
        }
      }
    }
    for group in limits.one_of {
      let { columns, may_be_none, } = group
      self.read_ahead(mine, one => {
        for column in columns {
          ignore(one.1.read(Row(one.0), column))
        }
      })
      for one in mine {
        let (key, eyes) = one
        let mut n = 0
        for column in columns {
          if !(self.ask(() => eyes.read(Row(key), column)) is Null) {
            n += 1
          }
        }
        if n > 1 || (n == 0 && !may_be_none) {
          raise @run.Stop::Broken(
            "\{key.entity}: of \{columns.join(", ")} \{if may_be_none { "at most one" } else { "one" }} has to be there, and there are \{n}",
          )
        }
      }
    }
  }
}

///|
/// The rows with a limit that asks for a column of a row above, where that one has changed: the one it is stored in,
/// however often it is looked up on the way there.
async fn Work::looked_up_anew(self : Work) -> Array[@plan.RowKey] {
  let out = []
  for derived in self.program().derived {
    guard derived.formula is Lookup(path) &&
      self.program().limits_of(derived.entity) is Some(limits) &&
      limits.checks.iter().any(c => c.cond.goes_by_own(Host, derived.column)) else {
      continue
    }
    guard @locks.stored(
        self.program(),
        derived.entity,
        path.hops,
        Some(path.column),
      )
      is (hops, Some(last)) else {
      continue
    }
    for i, hop in hops {
      // The rows along the way, and what is read of each: the next reference, or the column.
      let column = if i + 1 < hops.length() { hops[i + 1].via } else { last }
      for key, row in self.store.now.copy() {
        guard key.entity == hop.to &&
          row is Some(row) &&
          self.store.base.get(key) is Some(Some(was)) &&
          was.cells.get(column) != row.cells.get(column) else {
          continue
        }
        let mut ids = [key.id]
        for j in 0..<=i {
          let hop = hops[i - j]
          let entity = if j == i { derived.entity } else { hops[i - j - 1].to }
          let next = []
          self.read_ahead(ids, of => {
            ignore(self.store.children({ entity, column: hop.via, of, }))
          })
          for of in ids {
            next.append(
              self.ask(() => {
                self.store.children({ entity, column: hop.via, of, })
              }),
            )
          }
          ids = next
        }
        for id in ids {
          out.push(@plan.RowKey::{ entity: derived.entity, id, })
        }
      }
    }
  }
  out
}

///|
/// A sweep that says that nothing more comes in after it, and under what condition.
priv struct Shut {
  rule : String
  entity : String
  each : @plan.EachPlan
  /// What of the filter hangs on the row alone.
  inside : Array[@plan.Ast]
  closed : @plan.Ast
  or_refuse : @plan.RefusalPlan
}

///|
fn shut_doors(steps : Map[String, @plan.StepPlan]) -> Array[Shut] {
  let out = []
  for _, step in steps {
    guard step.host is Each(each) && each.shut is Closed(closed, or_refuse) else {
      continue
    }
    out.push({
      rule: step.name,
      entity: step.entity,
      each,
      inside: each.of_the_row(),
      closed,
      or_refuse,
    })
  }
  out
}

///|
/// What has to hold all together, taken apart.
fn parts(cond : @plan.Ast) -> Array[@plan.Ast] {
  cond.all_of()
}

///|
/// Whether it goes by more of a row of a set, `Line` or `Host`, than what stands in that row itself.
fn Work::goes_by_another(
  self : Work,
  entity : String,
  part : @plan.Ast,
) -> Bool {
  let mut out = false
  part.walk(x => {
    match x {
      IsLive(_, _) | Beside(_) | HowMany(_) | Held({ at: [_, ..], .. }) =>
        out = true
      Cell(Line | Host, path) =>
        if path.hops is [_, ..] ||
          self.run.engine.index.facts.derived.get((entity, path.column))
          is Some({ formula: Lookup(_), .. }) {
          out = true
        }
      _ => ()
    }
  })
  out
}

///|
/// Reads what it takes to say of all these new rows whether they come in behind a door that is shut, for all of
/// them at once. One that has no id yet has an empty one; one may stand behind another.
async fn Work::come_in_ahead(
  self : Work,
  rows : Array[(@plan.RowKey, @plan.Cells)],
) -> Unit {
  let doors = self.run.engine.index.shut.filter(door => {
    rows.iter().any(row => row.0.entity == door.entity)
  })
  guard doors is [_, ..] && rows.length() > 1 else { return }
  // One that is told once more is there, and does not come in again.
  self.read_ahead(rows, row => ignore(self.is_told_again(row.0.entity, row.1)))
  let rows = self.ask(() => {
    self.quietly(() => {
      rows.filter(row => !self.is_told_again(row.0.entity, row.1))
    })
  })
  let mine = []
  for door in doors {
    for row in rows {
      if row.0.entity == door.entity {
        mine.push((door, row.0, row.1))
      }
    }
  }
  guard mine.length() > 1 else { return }
  let then = self.store.now.copy()
  for row in rows {
    let (key, cells) = row
    if key.id != "" {
      then.puts(key, Some({ key, cells, version: 1, event: self.event, }))
    }
  }
  let then = self.fork(then)
  let mut shut_out = false
  then.read_ahead(mine, one => {
    let (door, key, cells) = one
    let row = At::Kept(key, cells)
    let eyes = { ..then.eyes(host=row), line: Some(row), }
    for part in door.inside {
      guard @eval.holds(part, eyes) else { return }
    }
    guard cells.get(door.each.within) is Some(Text(of)) else { return }
    let anchor : @plan.RowKey = { entity: door.each.anchor, id: of, }
    guard then.store.get(anchor) is Some(_) else { return }
    if then.quietly(() => {
        @eval.holds(door.closed, then.eyes(host=row, event=Row(anchor)))
      }) {
      shut_out = true
    }
  })
  // Each that is shut out is judged once more as it would be kept.
  if shut_out {
    let whose = @land.Whose::nobody()
    let born = rows.mapi((i, row) => {
      // Those without an id are not one row.
      let key = if row.0.id == "" {
        { ..row.0, id: "new \{i}", }
      } else {
        row.0
      }
      @land.Write::Born(key, now=row.1, by={ row: [], cells: Map([]), })
    })
    @land.tell_ahead(self.tx(), self.store.tables, [born], whose)
    self.told_of_new = Some(whose)
  }
}

///|
/// The row was as `was`, none where it was not there. Where what it is now brings it in among those of a sweep
/// behind which the door is shut, it is refused. One that was in already is let be.
async fn Work::come_in(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
) -> Unit {
  let doors = self.run.engine.index.shut.filter(d => d.entity == key.entity)
  guard doors is [_, ..] && self.store.now.get(key) is Some(Some(row)) else {
    return
  }
  let start = self.store.now.copy()
  start.puts(key, was.map(cells => { ..row, cells, }))
  for door in doors {
    if self.is_shut_out(door, key, was, () => self) {
      AsKept::new(self, start, told?=self.told_of_new).or_refuse(door, [key])
    }
  }
  if self.says_of_somebody(row) {
    let now = self.store.now.copy()
    self.passed.push({ start, now, came: [], touched: [key], })
  }
}

///|
fn[T] Shut::refuses(self : Shut) -> T raise {
  raise @run.Stop::Refused(self.or_refuse, at=self.rule, about=None)
}

///|
/// Whether it comes in, and the door is shut in `now`.
async fn Work::is_shut_out(
  self : Work,
  door : Shut,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : async () -> Work,
) -> Bool {
  guard door.entity == key.entity &&
    self.ask(() => self.store.get(key)) is Some(row) &&
    row.cells.get(door.each.within) is Some(Text(of)) else {
    return false
  }
  let inside = async fn(at : At) {
    let eyes = { ..self.eyes(host=at), line: Some(at), }
    self.ask(() => {
      self.quietly(() => {
        for part in door.inside {
          guard @eval.holds(part, eyes) else { return false }
        }
        true
      })
    })
  }
  guard inside(Row(key)) else { return false }
  if was is Some(was) &&
    was.get(door.each.within) == Some(Text(of)) &&
    inside(Kept(key, was)) {
    return false
  }
  let then = now()
  let anchor : @plan.RowKey = { entity: door.each.anchor, id: of, }
  guard then.ask(() => then.store.get(anchor)) is Some(_) else { return false }
  let eyes = then.eyes(host=Row(key), event=Row(anchor))
  let (closed, places) = then.weigh(() => {
    then.ask(() => @eval.holds(door.closed, eyes))
  })
  // Where it is asked as it was some time ago, nobody has asked for what it is now.
  if physical_equal(then, self) {
    self.ledger.looked(places, true, "the door \{door.rule} closes")
  }
  closed
}

///|
/// What it takes to say of each of these rows whether it came in behind this door, read for all at once.
/// They are asked in their turn; here nothing is refused.
async fn Work::doors_ahead(
  self : Work,
  door : Shut,
  rows : Array[@plan.RowKey],
  start : Touched,
) -> Unit {
  let mine = rows.filter(row => row.entity == door.entity)
  guard mine.length() > 1 else { return }
  let then = start.copy()
  for row in mine {
    if self.store.now.get(row) is Some(is_now) {
      then.puts(row, is_now)
    }
  }
  let before = self.fork(then)
  self.read_ahead(mine, key => {
    guard self.store.get(key) is Some(row) &&
      row.cells.get(door.each.within) is Some(Text(of)) else {
      return
    }
    let inside = (at : At) => {
      let eyes = { ..self.eyes(host=at), line: Some(at), }
      for part in door.inside {
        guard @eval.holds(part, eyes) else { return false }
      }
      true
    }
    guard inside(Row(key)) else { return }
    // Whoever was in already is not asked for the door.
    let was = match start.get(key) {
      Some(found) => found
      None if self.made.contains(key) => None
      None => self.store.before(key)
    }
    if was is Some(was) &&
      was.cells.get(door.each.within) == Some(Text(of)) &&
      inside(Kept(key, was.cells)) {
      return
    }
    let anchor : @plan.RowKey = { entity: door.each.anchor, id: of, }
    guard before.store.get(anchor) is Some(_) else { return }
    ignore(
      before.quietly(() => {
        @eval.holds(door.closed, before.eyes(host=Row(key), event=Row(anchor)))
      }),
    )
  })
}

///|
/// Whoever has gone through a set and said that nothing comes in after it has to have shut the door:
/// what the condition asks of the anchor alone holds by the end.
async fn Work::doors_are_shut(self : Work) -> Unit {
  let doors = []
  for one in self.swept {
    let (rule, of) = one
    guard self.run.engine.index.shut.iter().find_first(d => d.rule == rule)
      is Some(door) else {
      continue
    }
    let key : @plan.RowKey = { entity: door.each.anchor, id: of, }
    let asks = parts(door.closed).filter(part => !speaks_of_host(part))
    doors.push((door, key, asks, self.eyes(event=Row(key))))
  }
  // What it hangs on may be some rows away.
  self.read_ahead(doors, one => {
    guard self.store.get(one.1) is Some(_) else { return }
    for part in one.2 {
      ignore(@eval.holds(part, one.3))
    }
  })
  for one in doors {
    let (door, key, asks, eyes) = one
    guard self.ask(() => self.store.get(key)) is Some(_) else { continue }
    for part in asks {
      guard self.ask(() => self.quietly(() => @eval.holds(part, eyes))) else {
        raise @run.Stop::Broken(
          "\{door.rule} goes through the \{door.entity} of a \{key.entity} and says that none comes in from then on, and the door is still open when it is done",
        )
      }
    }
  }
}

///|
fn speaks_of_host(cond : @plan.Ast) -> Bool {
  let mut out = false
  cond.walk(x => {
    if x is (Cell(Host, _) | IdOf(Host) | Held({ on: Host, .. })) {
      out = true
    }
  })
  out
}
