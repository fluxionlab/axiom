///|
/// Whether these rows were let into their states rightly: what a state asks of whoever comes into it has
/// to hold when all is done, or when the row goes. Where several do not hold, the first that is declared is
/// told, whichever row it is about: the order of the rows goes by their ids.
///
/// What another row is, and this very dispatch has just made it so, is no answer for the caller:
/// one of the two rules has not looked at what the other does.
async fn Work::gates_hold(self : Work, entered : Array[Entered]) -> Unit {
  guard entered is [_, ..] else { return }
  for limits in self.program().limits {
    for gate in limits.gates {
      for one in entered {
        if one.row.entity == limits.entity &&
          one.column == gate.column &&
          one.state == gate.state {
          self.gate_holds(gate, one)
        }
      }
    }
  }
}

///|
async fn Work::gate_holds(
  self : Work,
  gate : @plan.GatePlan,
  one : Entered,
) -> Unit {
  let eyes = self.eyes(host=Row(one.row))
  let (yes, places) = self.weigh(() => {
    self.ask(() => @eval.holds(gate.cond, eyes))
  })
  self.ledger.looked(
    places,
    true,
    "what \{one.row.entity}.\{one.column} asks of \{one.state}",
  )
  guard yes else {
    if !self.run.engine.layered &&
      self.own_doing(
        places.filter(at => !(at is Cell(row, _) && row == one.row)),
      )
      is Some((at, by)) {
      let who = self.ledger.entered_by
        .get((one.row, one.column, one.state))
        .unwrap_or(one.rule)
      raise @run.Stop::Broken(
        "\{who} brings \{one.row.entity} \{one.row.id} into \{one.state}, and \{by} has just changed \{at.text()}, which that state asks for, in this very dispatch: one of the two must look at what the other does",
      )
    }
    raise @run.Stop::Refused(
      gate.or_refuse,
      at="\{one.row.entity}.\{one.state}",
      about=None,
    )
  }
}

///|
/// Of these the state this very dispatch has changed, and by which rule. A total is not among them:
/// there it may truly be full.
fn Work::own_doing(self : Work, places : Array[Place]) -> (Place, String)? {
  for at in places {
    if at is Cell(row, column) &&
      self.ledger.moved_by.get(at) is Some(by) &&
      self.program().entity(row.entity) is Some(entity) &&
      entity.column(column) is Some({ how: State(_), .. }) {
      return Some((at, by))
    }
  }
  None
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
      let (columns, needed) = group
      for one in mine {
        let (key, eyes) = one
        let mut n = 0
        for column in columns {
          if !(self.ask(() => eyes.read(Row(key), column)) is Null) {
            n += 1
          }
        }
        if n > 1 || (needed && n == 0) {
          raise @run.Stop::Broken(
            "\{key.entity}: of \{columns.join(", ")} \{if needed { "one" } else { "at most one" }} has to be there, and there are \{n}",
          )
        }
      }
    }
  }
}

///|
/// The rows with a limit that asks for a column of a row above, where that one has changed.
async fn Work::looked_up_anew(self : Work) -> Array[@plan.RowKey] {
  let out = []
  for derived in self.program().derived {
    guard derived.formula is Lookup(path) &&
      self.program().limits_of(derived.entity) is Some(limits) &&
      limits.checks.iter().any(c => mentions(c.cond, derived.column)) else {
      continue
    }
    for i, hop in path.hops {
      // The rows along the way, and what is read of each: the next reference, or the column.
      let column = if i + 1 < path.hops.length() {
        path.hops[i + 1].via
      } else {
        path.column
      }
      for key, row in self.store.now.copy() {
        guard key.entity == hop.to &&
          row is Some(row) &&
          self.store.base.get(key) is Some(Some(was)) &&
          was.cells.get(column) != row.cells.get(column) else {
          continue
        }
        let mut ids = [key.id]
        for j in 0..<=i {
          let hop = path.hops[i - j]
          let entity = if j == i {
            derived.entity
          } else {
            path.hops[i - j - 1].to
          }
          let next = []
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
fn mentions(cond : @plan.Ast, column : String) -> Bool {
  let mut out = false
  cond.walk(x => {
    if x is Cell(Host, path) && path.hops is [] && path.column == column {
      out = true
    }
  })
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
      inside: parts(each.where_).filter(p => !speaks_of_more(p)),
      closed,
      or_refuse,
    })
  }
  out
}

///|
/// What has to hold all together, taken apart.
fn parts(cond : @plan.Ast) -> Array[@plan.Ast] {
  match cond {
    Apply(And, xs) => xs.iter().flat_map(x => parts(x).iter()).collect()
    _ => [cond]
  }
}

///|
/// Whether it hangs on anything but the row itself.
fn speaks_of_more(cond : @plan.Ast) -> Bool {
  let mut out = false
  cond.walk(x => {
    match x {
      Cell(Event | Was | After, _)
      | IdOf(Event | Was | After)
      | Held({ on: Event | Was | After, .. })
      | Mine(_)
      | MineId
      | Claim(_, _)
      | Answer(_, _)
      | HowMany(_) => out = true
      _ => ()
    }
  })
  out
}

///|
/// The row has just come to be as it is. Where that brings it in among those of a sweep behind
/// which the door is shut, it is refused. One that was in already is let be.
async fn Work::come_in(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  doing : Doing,
) -> Unit {
  for door in self.run.engine.index.shut {
    guard door.entity == key.entity &&
      self.ask(() => self.store.get(key)) is Some(row) &&
      row.cells.get(door.each.within) is Some(Text(of)) else {
      continue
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
    guard inside(Row(key)) else { continue }
    if was is Some(was) &&
      was.get(door.each.within) == Some(Text(of)) &&
      inside(Kept(key, was)) {
      continue
    }
    let anchor = At::Row({ entity: door.each.anchor, id: of, })
    let eyes = self.eyes(host=Row(key), event=anchor)
    let (closed, places) = self.weigh(() => {
      self.ask(() => @eval.holds(door.closed, eyes))
    })
    self.ledger.looked(places, true, "the door \{door.rule} closes")
    if closed {
      if self.own_doing(places) is Some((at, by)) {
        raise @run.Stop::Broken(
          "\{doing.rule} brings \{key.entity} \{key.id} in behind the door \{door.rule} closes, and \{by} has just changed \{at.text()} in this very dispatch: let \{doing.rule} ask first whether it is open",
        )
      }
      raise @run.Stop::Refused(door.or_refuse, at=door.rule, about=None)
    }
  }
}

///|
/// Whoever has gone through a set and said that nothing comes in after it has to have shut the door:
/// what the condition asks of the anchor alone holds by the end.
async fn Work::doors_are_shut(self : Work) -> Unit {
  for one in self.swept {
    let (rule, of) = one
    guard self.run.engine.index.shut.iter().find_first(d => d.rule == rule)
      is Some(door) else {
      continue
    }
    let key : @plan.RowKey = { entity: door.each.anchor, id: of, }
    guard self.ask(() => self.store.get(key)) is Some(_) else { continue }
    let eyes = self.eyes(event=Row(key))
    for part in parts(door.closed) {
      if speaks_of_host(part) {
        continue
      }
      guard self.ask(() => self.quietly(() => @eval.holds(part, eyes))) else {
        raise @run.Stop::Broken(
          "\{rule} goes through the \{door.entity} of a \{key.entity} and says that none comes in from then on, and the door is still open when it is done",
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
