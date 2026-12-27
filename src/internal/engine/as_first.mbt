// What the turns of a layer read, read for all of them at once. What a turn may do is told before (`Guess` in `order`), and
// what is known of that is read; but which row is read may hang on something that one before it may change, or on a
// condition of which that is so. Then nothing is told, and each would read its own when its turn comes. Yet most of
// them have nothing to do with one another: what each would read, were it the first, it does read then too.

///|
/// Reads what each of these goes by where it is the first, and gives back the rows each would make, with all that
/// is given to them. Nothing is done and nothing counts as asked for: whoever has his turn asks again, and finds it
/// there or reads what else it takes.
async fn Work::as_if_first(
  self : Work,
  calls : Array[Call],
) -> Array[Array[(String, @plan.Cells)]] {
  let nobody = []
  self.read_ahead(
    calls,
    call => ignore(self.hosts_as_first(call, nobody)),
    even_one=true,
  )
  let makes = calls.map(_ => [])
  let all = []
  for i, call in calls {
    // What cannot be told is told in its turn.
    self.quietly(() => {
      for host in self.hosts_as_first(call, makes[i]) {
        all.push((i, call.step, host))
      }
    }) catch {
      _ => ()
    }
  }
  self.read_ahead(
    all,
    one => self.goes_over(one.1, one.2, nobody),
    even_one=true,
  )
  for one in all {
    self.quietly(() => self.goes_over(one.1, one.2, makes[one.0])) catch {
      _ => ()
    }
  }
  makes
}

///|
/// All rows that may come, those of each in its turn: what is known beforehand of each, and in the place of that
/// what it would be given if its rule were the first, where nothing speaks against its being the same one.
fn all_to_come(
  known : Array[Array[(String, @plan.Cells)]],
  as_first : Array[Array[(String, @plan.Cells)]],
  line : Array[Int32],
) -> Array[(String, @plan.Cells)] {
  let out = []
  for i in line {
    let left = as_first[i].copy()
    for one in known[i] {
      match
        left.search_by(other => {
          other.0 == one.0 &&
          one.1
          .iter()
          .all(c => other.1.get(c.0) is None || other.1.get(c.0) == Some(c.1))
        }) {
        Some(at) => {
          let fuller = left.remove(at).1
          for column, value in one.1 {
            fuller[column] = value
          }
          out.push((one.0, fuller))
        }
        None => out.push(one)
      }
    }
    out.append(left)
  }
  out
}

///|
/// The rows the rule is about as things are, each with what is seen from it; the one it would make is among them.
fn Work::hosts_as_first(
  self : Work,
  call : Call,
  makes : Array[(String, @plan.Cells)],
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
          self.comes_as_first(entity, born, makes)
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
  makes : Array[(String, @plan.Cells)],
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
      self.changes_as_first(step.entity, arm.then, eyes, makes)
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
  makes : Array[(String, @plan.Cells)],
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
  match host {
    Row(key) =>
      if effects.iter().any(e => e is Remove) {
        self.goes_along(key, Map([]))
      } else if self.store.get(key) is Some(row) {
        self.goes_up(key, Some(row.cells), Some(now))
      }
    Given(entity, id, _) => self.goes_up({ entity, id, }, None, Some(now))
    _ => ()
  }
  let eyes = { ..eyes, after: Some(after), }
  each_as_far(effects, effect => {
    guard effect is Born(entity~, cells) else { return }
    self.comes_as_first(entity, self.cells(entity, cells, eyes), makes)
  })
}

///|
/// A row comes: those it points at, and the lines it comes to stand in. Of one it points at that is new itself
/// there is no id yet, and nothing of that is told.
fn Work::comes_as_first(
  self : Work,
  entity : String,
  given : @plan.Cells,
  makes : Array[(String, @plan.Cells)],
) -> Unit raise @eval.Short {
  guard self.program().entity(entity) is Some(plan) else { return }
  let cells : @plan.Cells = Map([])
  for name, value in given {
    if !(value is Text("") && self.leads_to(entity, name) is Some(_)) {
      cells[name] = value
    }
  }
  makes.push((entity, cells))
  each_as_far(plan.columns, column => {
    if column.ty.points_to() is Some(to) &&
      cells.get(column.name) is Some(Text(id)) {
      ignore(self.store.get({ entity: to, id, }))
    }
  })
  self.goes_up({ entity, id: "", }, None, Some(cells))
}

///|
/// The row is removed, and with it those that go when it does.
fn Work::goes_along(
  self : Work,
  key : @plan.RowKey,
  been : Map[@plan.RowKey, Unit],
) -> Unit raise @eval.Short {
  guard !been.contains(key) && self.store.get(key) is Some(row) else { return }
  been[key] = ()
  each_as_far([true, false], below => {
    guard below else { return self.goes_up(key, Some(row.cells), None) }
    each_as_far(self.facts().pointing_at(key.entity), one => {
      let (entity, column, too) = one
      if too {
        each_as_far(self.store.children({ entity, column, of: key.id, }), id => {
          self.goes_along({ entity, id, }, been)
        })
      }
    })
  })
}
