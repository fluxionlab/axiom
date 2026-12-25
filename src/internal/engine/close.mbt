///|
/// Whether the row was let into this state rightly: what the state asks of whoever comes into it has
/// to hold when all is done, or when the row goes.
///
/// What another row is, and this very dispatch has just made it so, is no answer for the caller:
/// one of the two rules has not looked at what the other does.
async fn Work::gates_hold(self : Work, one : Entered) -> Unit {
  guard self.program().limits_of(one.row.entity) is Some(limits) else { return }
  for gate in limits.gates {
    guard gate.column == one.column && gate.state == one.state else { continue }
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
      if self.own_doing(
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
  for one in self.entered.copy() {
    // Of a row that has gone it was asked before it went.
    if self.ask(() => self.store.get(one.row) is Some(_)) {
      self.gates_hold(one)
    }
  }
  let done : Map[@plan.RowKey, Unit] = Map([])
  for key, row in self.store.now.copy() {
    if row is Some(row) && self.is_new(key, row) {
      done[key] = ()
      self.limits_hold(key)
    }
  }
  // A column that is read from a row above has changed without the row itself being touched.
  for key in self.looked_up_anew() {
    if !done.contains(key) {
      done[key] = ()
      self.limits_hold(key)
    }
  }
  if !self.once_more() {
    self.still_true()
  }
  self.doors_are_shut()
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
async fn Work::limits_hold(self : Work, key : @plan.RowKey) -> Unit {
  guard self.program().limits_of(key.entity) is Some(limits) else { return }
  let eyes = self.eyes(host=Row(key))
  for check in limits.checks {
    for part in parts(check.cond) {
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
  for group in limits.one_of {
    let (columns, needed) = group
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
      | Claim(_, _) => out = true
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

///|
/// A key says that the same thing told again gives back the row there is. That is so where what was
/// given is the same; the same key with something else is refused.
async fn Work::replayed(
  self : Work,
  entity : @plan.EntityPlan,
  cells : @plan.Cells,
) -> @plan.RowKey? {
  guard self.program().limits_of(entity.name) is Some(limits) else {
    return None
  }
  for i, key in limits.keys {
    guard key.replays && key.holds_in(cells) else { continue }
    match self.ask(() => self.store.with_key(entity.name, i, cells)) {
      [] => ()
      [id, ..] => {
        let old : @plan.RowKey = { entity: entity.name, id, }
        guard self.ask(() => self.store.get(old)) is Some(row) else { continue }
        for column in entity.columns {
          // What the kernel gives by itself is another each time.
          if column.how is (Caller(_) | Derived | Tail(_, _)) ||
            limits.sequences.iter().any(s => s.0 == column.name) {
            continue
          }
          guard row.cells.get(column.name) == cells.get(column.name) else {
            raise @run.Stop::Refused(
              key.or_refuse,
              at="\{entity.name}.key(\{key.columns.join(", ")})",
              about=None,
            )
          }
        }
        return Some(old)
      }
    }
  }
  None
}
