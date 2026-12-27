///|
/// A row has changed, or come, or gone: the columns computed from it follow at once, so that no rule
/// ever sees one that is out of date, and what is landed is what they saw.
async fn Work::spread(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
  by : Array[@land.Origin],
) -> Unit {
  self.comes_among(key, was, now)
  guard self.run.engine.index.facts.sources.get(key.entity) is Some(all) else {
    return
  }
  let view = (cells : @plan.Cells?) => {
    match cells {
      Some(cells) => {
        let eyes : &@eval.View = self.eyes(line=Kept(key, cells))
        Some(eyes)
      }
      None => None
    }
  }
  for derived in all {
    if stays(derived, was, now) {
      continue
    }
    guard self.program().entities
      .iter()
      .find_first(e => e.name == derived.entity)
      .bind(e => e.column(derived.column))
      is Some({ ty, .. }) else {
      raise @run.Stop::Broken("there is no \{derived.entity}.\{derived.column}")
    }
    match derived.formula {
      Count | Sum(_) => {
        let touches = self.ask(() => {
          self.quietly(() => {
            @derive.touched(derived, ty~, key, was=view(was), now=view(now), _ => {
              None
            })
          })
        })
        for touch in touches {
          guard touch.becomes is Add(Int(by_how_much)) &&
            self.ask(() => self.store.get(touch.host)) is Some(host) else {
            continue
          }
          guard host.cells.get(touch.column) is Some(Int(n)) else {
            raise @run.Stop::Broken(
              "\{derived.entity}.\{derived.column} is not a number",
            )
          }
          let sum = n + by_how_much
          if (n >= 0L) == (by_how_much >= 0L) && (sum >= 0L) != (n >= 0L) {
            raise @run.Stop::Broken(
              "\{derived.entity}.\{derived.column} has grown too large",
            )
          }
          self.comes_to(host, touch.column, Int(sum), by)
        }
      }
      Latest(..) | Earliest(..) => {
        // It is not looked for where the row is in no line, or stands in it as before.
        let hosts = self.ask(() => {
          self.quietly(() => {
            @derive.lines_moved(derived, ty~, was=view(was), now=view(now))
          })
        })
        for id in hosts {
          let at = Place::Cell({ entity: derived.entity, id, }, derived.column)
          if !self.ledger.lines.contains((at, key)) {
            self.ledger.lines[(at, key)] = match was {
              Some(cells) if cells.get(derived.by) == Some(Text(id)) =>
                self.unnoted(() => self.place_in_line(derived, Kept(key, cells)))
              _ => None
            }
          }
          // All rows it could be taken from are read: which one is the last now cannot be told
          // from the change alone. They are held by the lock of the host.
          let value = self.ask(() => {
            self.quietly(() => self.taken_from_line(derived, ty~, id))
          })
          if self.ask(() => self.store.get({ entity: derived.entity, id, }))
            is Some(host) {
            self.comes_to(host, derived.column, value, by)
          }
        }
      }
      Lookup(_) => ()
    }
  }
}

///|
/// What the column of this host is, as its line stands now.
fn Work::taken_from_line(
  self : Work,
  derived : @plan.DerivedPlan,
  ty~ : @plan.TypePlan,
  host : String,
) -> @plan.Value raise @eval.Short {
  let rows : Array[(String, &@eval.View)] = []
  for source in self.first_in_line(derived, host) {
    let line = At::Row({ entity: derived.source, id: source, })
    rows.push((source, self.eyes(line~)))
  }
  match @derive.pick(derived, ty~, rows) {
    Some((value, _)) => value
    None => Null
  }
}

///|
/// All of these rows are about to be written, and it is no rule whose turn it is that writes them: so nobody has
/// foreseen it. What is told anew from them is read for all of them at once. It is told on a side where they are all
/// written already, and nothing of it counts: each is told in its turn when it is written.
async fn Work::spread_ahead(
  self : Work,
  all : Array[(@plan.RowKey, @plan.Stored, @plan.Cells)],
) -> Unit {
  guard all.length() > 1 else { return }
  let then = self.fork(self.store.now.copy())
  for one in all {
    let (key, row, cells) = one
    then.puts(key, Some({ ..row, cells, }))
  }
  then.read_ahead(all, one => {
    then.goes_up(one.0, Some(one.1.cells), Some(one.2))
  })
}

///|
/// Goes over whatever is told anew where this row was that and is this. What another may still change is left
/// alone: a total and what stands in a line are read once their host is held.
fn Work::goes_up(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Unit raise @eval.Short {
  guard self.run.engine.index.facts.sources.get(key.entity) is Some(all) else {
    return
  }
  let view = (cells : @plan.Cells?) => {
    match cells {
      Some(cells) => {
        let eyes : &@eval.View = self.eyes(line=Kept(key, cells))
        Some(eyes)
      }
      None => None
    }
  }
  let is_held = (host : @plan.RowKey) => {
    self.dry is Some(_) ||
    (self.run.held.row(host) is Some(has) && has.at_least(Change))
  }
  each_as_far(all, derived => {
    guard !stays(derived, was, now) &&
      self.program().entity(derived.entity) is Some(plan) &&
      plan.column(derived.column) is Some({ ty, .. }) else {
      return
    }
    match derived.formula {
      Count | Sum(_) =>
        each_as_far(
          @derive.touched(derived, ty~, key, was=view(was), now=view(now), _ => {
            None
          }),
          touch => if is_held(touch.host) { ignore(self.store.get(touch.host)) },
        )
      Latest(..) | Earliest(..) =>
        each_as_far(
          @derive.lines_moved(derived, ty~, was=view(was), now=view(now)),
          id => {
            let host = @plan.RowKey::{ entity: derived.entity, id, }
            if is_held(host) {
              each_as_far([true, false], line => {
                if line {
                  ignore(self.taken_from_line(derived, ty~, id))
                } else {
                  ignore(self.store.get(host))
                }
              })
            }
          },
        )
      Lookup(_) => ()
    }
  })
}

///|
/// Nothing of the row has changed that the column goes by, so it is what it was.
fn stays(
  derived : @plan.DerivedPlan,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Bool {
  was is Some(was) &&
  now is Some(now) &&
  derived.own_columns().iter().all(c => was.get(c) == now.get(c))
}

///|
async fn Work::comes_to(
  self : Work,
  host : @plan.Stored,
  column : String,
  value : @plan.Value,
  by : Array[@land.Origin],
) -> Unit {
  guard host.cells.get(column) is Some(before) && before != value else {
    return
  }
  let at = Place::Cell(host.key, column)
  if !self.ledger.totals.contains(at) {
    self.ledger.totals[at] = before
  }
  if self.root.root is Seed {
    let wanted = @hold.Wanted::new()
    self.want(wanted, host.key, Change, Row(Seed, 0))
    self.hold(wanted)
  }
  let cells = host.cells.copy()
  cells[column] = value
  self.write(host.key, host, cells, by)
}

///|
/// A turn is over, or the erasing: the totals that are other than before were written by it.
async fn Work::account(self : Work) -> Unit {
  let ledger = self.ledger
  let totals = ledger.totals.to_array()
  let lines = ledger.lines.to_array()
  ledger.totals.clear()
  ledger.lines.clear()
  for one in totals {
    guard one.0 is Cell(row, column) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) is Some(value) &&
      value != one.1 else {
      continue
    }
    ledger.put(
      one.0,
      if self.derived_at(one.0) is Some({ formula: Count | Sum(_), .. }) {
        Adds
      } else {
        Worked(value, false)
      },
      grows=true,
    )
  }
  guard ledger.turn is Some(turn) else { return }
  for one in lines {
    let ((at, source), before) = one
    guard self.derived_at(at) is Some(derived) else { continue }
    let now = match self.ask(() => self.store.get(source)) {
      Some(_) => self.unnoted(() => self.place_in_line(derived, Row(source)))
      None => None
    }
    guard now != before else { continue }
    if !turn.wrote.contains(at) {
      turn.wrote[at] = Adds
    }
    turn.still.remove(at)
  }
}
