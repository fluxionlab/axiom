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
  guard self.run.engine.index.sources.get(key.entity) is Some(all) else {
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
        // Where nothing of the row has changed that it goes by, it is what it was.
        if was is Some(was) &&
          now is Some(now) &&
          derived.own_columns().iter().all(c => was.get(c) == now.get(c)) {
          continue
        }
        // Nor where it counts as before, though the state is another by which it does.
        if view(was) is Some(was) &&
          view(now) is Some(now) &&
          self.ask(() => {
            self.quietly(() => @derive.stands_same(derived, ty~, was~, now~))
          }) {
          continue
        }
        let hosts = []
        for cells in [was, now] {
          if cells is Some(cells) &&
            cells.get(derived.by) is Some(Text(host)) &&
            !hosts.contains(host) {
            hosts.push(host)
          }
        }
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
            self.quietly(() => {
              let rows : Array[(String, &@eval.View)] = []
              for source in self.first_in_line(derived, id) {
                let line = At::Row({ entity: derived.source, id: source, })
                rows.push((source, self.eyes(line~)))
              }
              match @derive.pick(derived, ty~, rows) {
                Some((value, _)) => value
                None => Null
              }
            })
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
/// A turn is over: the totals that are other than before were written by it.
async fn Work::account(self : Work) -> Unit {
  let ledger = self.ledger
  let totals = ledger.totals.to_array()
  let lines = ledger.lines.to_array()
  ledger.totals.clear()
  ledger.lines.clear()
  guard ledger.turn is Some(turn) else { return }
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
