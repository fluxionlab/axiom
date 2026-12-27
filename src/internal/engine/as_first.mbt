// What the turns of a layer read, read for all of them at once. What a turn may do is told before (`Guess` in `order`), and
// what is known of that is read; but which row is read may hang on something that one before it may change, or on a
// condition of which that is so. Then nothing is told, and each would read its own when its turn comes. Yet most of
// them have nothing to do with one another: what each would read, were it the first, it does read then too.

///|
/// Reads what each of these goes by where it is the first. Nothing is done and nothing counts as asked for: whoever
/// has his turn asks again, and finds it there or reads what else it takes.
async fn Work::as_if_first(self : Work, calls : Array[Call]) -> Unit {
  self.read_ahead(calls, call => ignore(self.hosts_as_first(call)))
  let all = []
  for call in calls {
    self.quietly(() => {
      for host in self.hosts_as_first(call) {
        all.push((call.step, host))
      }
    }) catch {
      // It is told in its turn.
      _ => ()
    }
  }
  self.read_ahead(all, one => self.goes_over(one.0, one.1))
}

///|
/// The rows the rule is about as things are, each with what is seen from it; the one it would make is among them.
fn Work::hosts_as_first(
  self : Work,
  call : Call,
) -> Array[Eyes] raise @eval.Short {
  let step = call.step
  let entity = step.entity
  let stand = call.event.stand(self)
  let eyes = self.eyes(event=stand.event, was?=stand.was)
  let row = (id : String) => {
    on(eyes, { row: At::Row({ entity, id, }), newborn: false, })
  }
  let of_id = (ast : @plan.Ast) => {
    match @eval.value(ast, eyes) {
      Text(id) if eyes.there({ entity, id, }) => [row(id)]
      _ => []
    }
  }
  match step.host {
    At(ById(ast, ..)) | At(ByMaybe(ast, ..)) => of_id(ast)
    At(OwnRow) => [row(stand.event.id())]
    At(ByKey(key~, cells, ..)) =>
      self.store.with_key(entity, key, self.cells(entity, cells, eyes)).map(row)
    At(OrBorn(key~, cells, rest~)) => {
      let of = self.cells(entity, cells, eyes)
      match self.store.with_key(entity, key, of) {
        [] => {
          let born = self.cells(entity, [..cells, ..rest], eyes)
          self.comes_as_first(entity, born)
          [on(eyes, { row: Given(entity, "", born), newborn: true, })]
        }
        ids => ids.map(row)
      }
    }
    Each(each) => {
      guard @eval.value(each.of, eyes) is Text(of) else { return [] }
      let out = []
      each_as_far(self.store.children({ entity, column: each.within, of, }), id => {
        let host = row(id)
        if @eval.holds(each.where_, host) {
          out.push(host)
        }
      })
      out
    }
  }
}

///|
/// What the rule asks for about this row and what follows from it.
fn Work::goes_over(
  self : Work,
  step : @plan.StepPlan,
  eyes : Eyes,
) -> Unit raise @eval.Short {
  for arm in step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => Some(@eval.holds(cond, eyes))
      Judged(_, a, b, ..) => {
        ignore(@eval.value(a, eyes))
        ignore(@eval.value(b, eyes))
        None
      }
    }
    if holds != Some(false) {
      self.changes_as_first(step.entity, arm.then, eyes)
    }
    if holds == Some(true) {
      return
    }
  }
}

///|
fn Work::changes_as_first(
  self : Work,
  entity : String,
  then : @plan.ThenPlan,
  eyes : Eyes,
) -> Unit raise @eval.Short {
  guard then is Apply(effects) && eyes.host is Some(host) else { return }
  let now = match host {
    Row(key) =>
      match self.store.get(key) {
        Some(row) => row.cells.copy()
        None => return
      }
    Kept(_, cells) | Caused(_, cells) | Given(_, _, cells) => cells.copy()
  }
  each_as_far(effects, effect => {
    match effect {
      Set(cell) => now[cell.column] = self.cell(entity, cell, eyes)
      SetIfGiven(cell) =>
        if @eval.value(cell.value, eyes) is One(given) &&
          given.get("to") is Some(value) {
          now[cell.column] = value
        }
      Moves(column~, to~, ..) => now[column] = Text(to)
      Born(entity=_, _) | Remove | Rewrite(_) => ()
    }
  })
  let after = match host {
    Row(key) | Kept(key, _) | Caused(key, _) => At::Kept(key, now)
    Given(entity, id, _) => Given(entity, id, now)
  }
  let gone = effects.iter().any(e => e is Remove)
  self.lines_as_first(
    entity,
    if host is Given(_, _, _) {
      None
    } else {
      Some(host)
    },
    if gone {
      None
    } else {
      Some(after)
    },
  )
  let eyes = { ..eyes, after: Some(after), }
  each_as_far(effects, effect => {
    guard effect is Born(entity~, cells) else { return }
    self.comes_as_first(entity, self.cells(entity, cells, eyes))
  })
}

///|
/// A row comes: those it points at, and the lines it comes to stand in.
fn Work::comes_as_first(
  self : Work,
  entity : String,
  cells : @plan.Cells,
) -> Unit raise @eval.Short {
  guard self.program().entity(entity) is Some(plan) else { return }
  each_as_far(plan.columns, column => {
    if column.ty.points_to() is Some(to) &&
      cells.get(column.name) is Some(Text(id)) {
      ignore(self.store.get({ entity: to, id, }))
    }
  })
  self.lines_as_first(entity, None, Some(Given(entity, "", cells)))
}

///|
/// The lines that are other than before by this. What stands in one may be another by the time its host is held:
/// where it is not yet, nothing is read.
fn Work::lines_as_first(
  self : Work,
  entity : String,
  was : At?,
  now : At?,
) -> Unit raise @eval.Short {
  guard self.run.engine.index.facts.sources.get(entity) is Some(all) else {
    return
  }
  let view = (at : At?) => {
    match at {
      Some(line) => {
        let eyes : &@eval.View = self.eyes(line~)
        Some(eyes)
      }
      None => None
    }
  }
  each_as_far(all, derived => {
    guard derived.formula is (Latest(..) | Earliest(..)) &&
      self.program().entity(derived.entity) is Some(plan) &&
      plan.column(derived.column) is Some({ ty, .. }) else {
      return
    }
    let groups = @derive.lines_moved(
      derived,
      ty~,
      was=view(was),
      now=view(now),
      named=key => self.store.group_with(derived, key),
    )
    each_as_far(groups, of => {
      let held = self.store
        .hosts_in(derived, of)
        .iter()
        .any(id => {
          self.run.held.row({ entity: derived.entity, id, }) is Some(has) &&
          has.at_least(Change)
        })
      if held {
        ignore(self.first_in_line(derived, of))
      }
    })
  })
}
